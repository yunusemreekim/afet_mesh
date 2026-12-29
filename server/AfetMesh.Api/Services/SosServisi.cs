using AfetMesh.Api.Data;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Services;

/// <summary>
/// SOS mesajlarını OLAY bazında birleştirir. Bir kişi SOS'a bastığında
/// telefonu 60 sn'de bir yeni bir mesaj (yeni id, AYNI olayId) gönderir.
/// Panelde bu kişi tek satır/tek işaret olmalı ve en güncel konum görünmeli.
/// </summary>
public class SosServisi(AfetMeshDbContext db, IConfiguration ayarlar)
{
    /// <summary>Bu kadar süredir yeni SOS gelmeyen aktif olay "sinyal kesildi" sayılır</summary>
    public static readonly TimeSpan SinyalKesilmeSuresi = TimeSpan.FromMinutes(5);

    /// <summary>
    /// Kapanmış (ulaşılmış / güvende) olaylar ve normal mesajlar bu süre sonra
    /// panelden kalkar. Ayar: Panel:GizlemeDakika (varsayılan 30). Hiçbir şey silinmez.
    /// </summary>
    public TimeSpan GizlemeSuresi => TimeSpan.FromMinutes(ayarlar.GetValue("Panel:GizlemeDakika", 30));

    /// <param name="durum">null: hepsi · "Bekliyor": yardım bekleyenler · "Ulasildi": ulaşılanlar</param>
    /// <param name="gecmis">true: süresi dolup gizlenen kapanmış olaylar da gelsin ("Geçmişi göster")</param>
    public async Task<List<SosOlayi>> OlaylariGetirAsync(string? durum, DateTimeOffset simdi, bool gecmis = false)
    {
        var mesajlar = await db.Mesajlar.AsNoTracking()
            .Where(m => m.Tip == MesajTipleri.Sos || m.Tip == MesajTipleri.Guvendeyim)
            .ToListAsync();

        // Kim kiminle ilgileniyor (gonderenId → operatör adı) ve kim banlı
        var takipler = await db.Takipler.AsNoTracking()
            .Select(t => new { t.GonderenId, t.PanelKullanicisi!.KullaniciAdi })
            .ToDictionaryAsync(t => t.GonderenId, t => t.KullaniciAdi);
        var banlilar = (await db.Kullanicilar.AsNoTracking()
            .Where(k => k.Banli).Select(k => k.Id).ToListAsync()).ToHashSet();

        var olaylar = mesajlar
            .GroupBy(m => m.OlayId ?? m.Id) // olayId yoksa (eski sürüm) mesajın kendisi bir olaydır
            .Select(g => Ozetle(g.Key, g.ToList(), simdi))
            .Where(o => o != null)
            .Select(o => o! with
            {
                IlgilenenOperator = takipler.GetValueOrDefault(o.GonderenId),
                Banli = banlilar.Contains(o.GonderenId),
            });

        // Otomatik kaybolma: kapanalı 30 dk'yı geçen olaylar (geçmiş istenmediyse)
        if (!gecmis) olaylar = olaylar.Where(o => !GizlenirMi(o, simdi));

        // "Bekliyor" listesi kurtarma ekibi için: güvende olduğunu bildireni gösterme
        if (durum == SosDurumlari.Bekliyor) olaylar = olaylar.Where(o => o.Durum == SosDurumlari.Bekliyor && !o.Guvende);
        if (durum == SosDurumlari.Ulasildi) olaylar = olaylar.Where(o => o.Durum == SosDurumlari.Ulasildi);

        // Sıra: yardım bekleyenler üstte (sinyali kesilenler onların altında), sonra diğerleri; en yeni önce
        return olaylar
            .OrderBy(o => o.Durum == SosDurumlari.Bekliyor && !o.Guvende ? (o.SinyalKesildi ? 1 : 0) : 2)
            .ThenByDescending(o => o.SonZaman)
            .ToList();
    }

    /// <summary>
    /// Olay panelden kalkmalı mı? Sadece KAPANMIŞ olaylar (ulaşıldı ya da
    /// güvende) kapandıktan GizlemeSuresi sonra kalkar. Bir operatörün
    /// ilgilendiği kişi hiçbir zaman gizlenmez.
    /// </summary>
    public bool GizlenirMi(SosOlayi o, DateTimeOffset simdi) =>
        o.IlgilenenOperator == null
        && o.DurumZamani != null
        && simdi - o.DurumZamani.Value > GizlemeSuresi;

    /// <summary>Bir olaya ait tüm SOS/GUVENDEYIM mesajlarından tek özet çıkarır.</summary>
    private static SosOlayi? Ozetle(string olayId, List<Mesaj> grup, DateTimeOffset simdi)
    {
        var sosler = grup.Where(m => m.Tip == MesajTipleri.Sos).OrderBy(m => m.Zaman).ToList();
        if (sosler.Count == 0) return null; // sadece GUVENDEYIM gelmiş: gösterecek SOS yok

        // "En güncel" kararı mesajın YAZILDIĞI zamana göre (sunucuya geliş
        // sırası karışık olabilir: eski bir tekrarı daha geç yükleyen olabilir).
        var enYeni = sosler[^1];
        var konumlu = sosler.LastOrDefault(m => m.Enlem != null && m.Boylam != null);
        var pilli = sosler.LastOrDefault(m => m.Pil != null);
        var guvendeMesajlari = grup.Where(m => m.Tip == MesajTipleri.Guvendeyim).ToList();
        var guvende = guvendeMesajlari.Count > 0;
        // Bir satırı bile "Ulasildi" yapılmışsa olay ulaşılmış sayılır (sonradan
        // yüklenen eski tekrarlar onu geri "Bekliyor"a çevirmesin).
        var ulasilanlar = sosler.Where(m => m.Durum == SosDurumlari.Ulasildi).ToList();
        var durum = ulasilanlar.Count > 0 ? SosDurumlari.Ulasildi : SosDurumlari.Bekliyor;
        var sonZaman = grup.Max(m => m.Zaman);

        // Olayın KAPANDIĞI an (30 dk sayacı bundan başlar):
        //  - Ulaşıldı: panelde "Ulaşıldı" denildiği an (DurumZamani). Bu sütundan
        //    önceki eski kayıtlarda boş olabilir; o zaman son SOS zamanı alınır.
        //  - Güvende: GUVENDEYIM mesajının yazıldığı an (Zaman).
        //  İkisi de varsa hangisi önceyse o.
        DateTimeOffset? kapanis = null;
        if (ulasilanlar.Count > 0)
            kapanis = ulasilanlar.Max(m => m.DurumZamani) ?? sonZaman;
        if (guvende)
        {
            var guvendeZamani = guvendeMesajlari.Min(m => m.Zaman);
            kapanis = kapanis == null || guvendeZamani < kapanis ? guvendeZamani : kapanis;
        }

        return new SosOlayi(
            OlayId: olayId,
            GonderenId: enYeni.GonderenId,
            GonderenAd: enYeni.GonderenAd,
            Enlem: konumlu?.Enlem,
            Boylam: konumlu?.Boylam,
            Pil: pilli?.Pil,
            IlkZaman: sosler[0].Zaman,
            SonZaman: sonZaman,
            SonKonumZamani: konumlu?.Zaman,
            TekrarSayisi: sosler.Count,
            Adim: enYeni.Adim,
            IletenCihazSayisi: grup.Select(m => m.IletenCihazId).Distinct().Count(),
            Durum: durum,
            Guvende: guvende,
            SinyalKesildi: !guvende && durum == SosDurumlari.Bekliyor && simdi - sonZaman > SinyalKesilmeSuresi,
            DurumZamani: kapanis);
    }

    /// <summary>
    /// Olayın tüm SOS satırlarının durumunu günceller ve değişim anını
    /// (DurumZamani) yazar; olay yoksa false.
    /// </summary>
    public async Task<bool> DurumGuncelleAsync(string olayId, string durum, DateTimeOffset simdi)
    {
        var etkilenen = await db.Mesajlar
            .Where(m => m.Tip == MesajTipleri.Sos && (m.OlayId == olayId || (m.OlayId == null && m.Id == olayId)))
            .ExecuteUpdateAsync(s => s
                .SetProperty(m => m.Durum, durum)
                .SetProperty(m => m.DurumZamani, simdi));
        return etkilenen > 0;
    }
}
