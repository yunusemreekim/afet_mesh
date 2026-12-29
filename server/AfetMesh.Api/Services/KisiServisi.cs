using AfetMesh.Api.Data;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Services;

/// <summary>
/// Panelin "Mesajlar" sekmesi, kişi kartı ve "İletişimdeki telefonlar"
/// listesi için okuma sorguları. (Takip ve ban yazma işlemleri KisilerController'da.)
/// </summary>
public class KisiServisi(AfetMeshDbContext db, SosServisi sos)
{
    /// <summary>Mesajlar sekmesinde en fazla bu kadar satır gösterilir (en yeniler)</summary>
    public const int EnFazlaMesaj = 500;
    /// <summary>Kişi kartındaki mesaj geçmişi uzunluğu</summary>
    public const int KartMesajSayisi = 200;

    /// <summary>
    /// Panelin mesajlar sekmesi: MESAJ, SOS ve GUVENDEYIM, en yeni önce.
    /// Gizleme kuralları (gecmis=false iken):
    ///  - Normal mesaj ve GUVENDEYIM: sunucuya gelişinden 30 dk sonra kalkar.
    ///    (Yazıldığı an değil: mesh'te saatlerce dolaşıp yeni gelen mesaj
    ///    panele hiç düşmeden kaybolmasın.)
    ///  - SOS: ait olduğu olay kapanıp (ulaşıldı/güvende) 30 dk geçince kalkar.
    ///  - Bir operatörün ilgilendiği kişinin mesajları hiç kalkmaz.
    /// </summary>
    public async Task<List<PanelMesaji>> MesajlariGetirAsync(string? tip, string? gonderenId, bool gecmis, DateTimeOffset simdi)
    {
        var takipler = await OperatorAdlariAsync();
        var banlilar = await BanlilarAsync();

        var sorgu = db.Mesajlar.AsNoTracking();
        if (!string.IsNullOrEmpty(tip)) sorgu = sorgu.Where(m => m.Tip == tip);
        if (!string.IsNullOrEmpty(gonderenId)) sorgu = sorgu.Where(m => m.GonderenId == gonderenId);

        HashSet<string> gizliOlaylar = [];
        if (!gecmis)
        {
            // SOS dışındakileri veritabanında ele (takip edilenler hariç)
            var sinir = simdi - sos.GizlemeSuresi;
            var takipEdilenler = takipler.Keys.ToList();
            sorgu = sorgu.Where(m => m.Tip == MesajTipleri.Sos || m.SunucuyaGelis >= sinir
                                     || takipEdilenler.Contains(m.GonderenId));

            // SOS'lar için olay bazında karar: SosServisi'nin kuralının aynısı
            gizliOlaylar = (await sos.OlaylariGetirAsync(null, simdi, gecmis: true))
                .Where(o => sos.GizlenirMi(o, simdi))
                .Select(o => o.OlayId)
                .ToHashSet();
        }

        var mesajlar = await sorgu
            .OrderByDescending(m => m.Zaman)
            .Take(EnFazlaMesaj)
            .ToListAsync();

        return mesajlar
            .Where(m => m.Tip != MesajTipleri.Sos || !gizliOlaylar.Contains(m.OlayId ?? m.Id))
            .Select(m => PanelMesajinaCevir(m, takipler, banlilar))
            .ToList();
    }

    /// <summary>Kişi kartı; bu kimlikle ne mesaj ne kayıt varsa null.</summary>
    public async Task<KisiKarti?> KartiGetirAsync(string gonderenId)
    {
        var kullanici = await db.Kullanicilar.AsNoTracking().FirstOrDefaultAsync(k => k.Id == gonderenId);
        var mesajlar = await db.Mesajlar.AsNoTracking()
            .Where(m => m.GonderenId == gonderenId)
            .OrderByDescending(m => m.Zaman)
            .Take(KartMesajSayisi)
            .ToListAsync();
        if (kullanici == null && mesajlar.Count == 0) return null;

        var takip = await db.Takipler.AsNoTracking()
            .Include(t => t.PanelKullanicisi)
            .FirstOrDefaultAsync(t => t.GonderenId == gonderenId);
        string? banlayan = null;
        if (kullanici?.BanlayanId != null)
            banlayan = await db.PanelKullanicilari
                .Where(p => p.Id == kullanici.BanlayanId)
                .Select(p => p.KullaniciAdi)
                .FirstOrDefaultAsync();

        // Mesajlar en yeni önce sıralı: ilk konumlu / ilk pilli olan en güncel bilgi
        var konumlu = mesajlar.FirstOrDefault(m => m.Enlem != null && m.Boylam != null);
        var pilli = mesajlar.FirstOrDefault(m => m.Pil != null);
        // Son görülme: son mesajının yazıldığı an ya da telefonun sunucuya son bağlandığı an (hangisi yeniyse)
        DateTimeOffset? sonGorulme = mesajlar.FirstOrDefault()?.Zaman;
        if (kullanici != null && (sonGorulme == null || kullanici.SonGorulme > sonGorulme))
            sonGorulme = kullanici.SonGorulme;

        var operatorAdi = takip?.PanelKullanicisi?.KullaniciAdi;
        var takipler = operatorAdi == null ? new Dictionary<string, string>() : new() { [gonderenId] = operatorAdi };
        var banlilar = kullanici?.Banli == true ? new HashSet<string> { gonderenId } : [];

        return new KisiKarti(
            GonderenId: gonderenId,
            Ad: !string.IsNullOrEmpty(kullanici?.Ad) ? kullanici.Ad : mesajlar[0].GonderenAd,
            Enlem: konumlu?.Enlem,
            Boylam: konumlu?.Boylam,
            SonKonumZamani: konumlu?.Zaman,
            Pil: pilli?.Pil,
            SonGorulme: sonGorulme,
            IlgilenenOperator: operatorAdi,
            IlgilenenOperatorId: takip?.PanelKullaniciId,
            TakipBaslangic: takip?.Baslangic,
            Banli: kullanici?.Banli == true,
            BanZamani: kullanici?.BanZamani,
            BanNedeni: kullanici?.BanNedeni,
            Banlayan: banlayan,
            Mesajlar: mesajlar.Select(m => PanelMesajinaCevir(m, takipler, banlilar)).ToList());
    }

    /// <summary>"İletişimdeki telefonlar": bir operatörün üstlendiği kişiler, son bilgileriyle.</summary>
    public async Task<List<TakipOzeti>> TakipleriGetirAsync()
    {
        var takipler = await db.Takipler.AsNoTracking()
            .Include(t => t.PanelKullanicisi)
            .OrderBy(t => t.Baslangic)
            .ToListAsync();
        var idler = takipler.Select(t => t.GonderenId).ToList();
        var mesajlar = (await db.Mesajlar.AsNoTracking()
                .Where(m => idler.Contains(m.GonderenId))
                .ToListAsync())
            .GroupBy(m => m.GonderenId)
            .ToDictionary(g => g.Key, g => g.OrderByDescending(m => m.Zaman).ToList());
        var kullanicilar = await db.Kullanicilar.AsNoTracking()
            .Where(k => idler.Contains(k.Id))
            .ToDictionaryAsync(k => k.Id);

        return takipler.Select(t =>
        {
            var liste = mesajlar.GetValueOrDefault(t.GonderenId) ?? [];
            var kullanici = kullanicilar.GetValueOrDefault(t.GonderenId);
            var konumlu = liste.FirstOrDefault(m => m.Enlem != null && m.Boylam != null);
            return new TakipOzeti(
                GonderenId: t.GonderenId,
                Ad: !string.IsNullOrEmpty(kullanici?.Ad) ? kullanici.Ad : liste.FirstOrDefault()?.GonderenAd ?? "?",
                OperatorAdi: t.PanelKullanicisi?.KullaniciAdi ?? "?",
                OperatorId: t.PanelKullaniciId,
                Baslangic: t.Baslangic,
                Enlem: konumlu?.Enlem,
                Boylam: konumlu?.Boylam,
                Pil: liste.FirstOrDefault(m => m.Pil != null)?.Pil,
                SonZaman: liste.FirstOrDefault()?.Zaman,
                Banli: kullanici?.Banli == true);
        }).ToList();
    }

    /// <summary>Bu kimlikle bir mesaj ya da telefon kaydı var mı? (takip/ban için)</summary>
    public async Task<bool> KisiVarMiAsync(string gonderenId) =>
        await db.Mesajlar.AnyAsync(m => m.GonderenId == gonderenId)
        || await db.Kullanicilar.AnyAsync(k => k.Id == gonderenId);

    /// <summary>gonderenId → ilgilenen operatörün kullanıcı adı</summary>
    private Task<Dictionary<string, string>> OperatorAdlariAsync() =>
        db.Takipler.AsNoTracking()
            .Select(t => new { t.GonderenId, t.PanelKullanicisi!.KullaniciAdi })
            .ToDictionaryAsync(t => t.GonderenId, t => t.KullaniciAdi);

    private async Task<HashSet<string>> BanlilarAsync() =>
        (await db.Kullanicilar.AsNoTracking().Where(k => k.Banli).Select(k => k.Id).ToListAsync()).ToHashSet();

    private static PanelMesaji PanelMesajinaCevir(Mesaj m, Dictionary<string, string> takipler, HashSet<string> banlilar) =>
        new(m.Id, m.OlayId, m.Tip, m.GonderenId, m.GonderenAd, m.Icerik, m.Enlem, m.Boylam, m.Pil,
            m.Zaman, m.SunucuyaGelis, m.Adim, m.Durum,
            takipler.GetValueOrDefault(m.GonderenId), banlilar.Contains(m.GonderenId));
}
