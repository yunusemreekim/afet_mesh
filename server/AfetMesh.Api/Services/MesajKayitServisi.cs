using AfetMesh.Api.Data;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Services;

/// <summary>
/// Telefonlardan gelen toplu mesaj yüklemesini kaydeder.
///
/// IDEMPOTENT: Aynı paket kaç kez gelirse gelsin her mesaj veritabanında
/// bir kez bulunur. Mesh ağında aynı SOS'u 10 telefon taşıyor olabilir;
/// hepsi internet bulunca aynı mesajı yükler. İlki kaydedilir, diğerleri
/// "tekrar" sayılır ve hata DÖNMEZ (telefon da mesajı senkronize sayar).
///
/// BAN: banlı gönderenin normal MESAJ'ları (SOS ve GUVENDEYIM hariç) kaydedilmez, "engellendi"
/// sayılır; cevap yine 200 olduğu için telefon onları da senkronize sayar.
/// </summary>
public class MesajKayitServisi(AfetMeshDbContext db)
{
    /// <summary>Telefondaki başlangıç TTL'i (adım hesabı için)</summary>
    public const int BaslangicTtl = 10;

    public async Task<TopluYuklemeSonucu> TopluKaydetAsync(TopluYuklemeIstegi istek, DateTimeOffset simdi)
    {
        // 1) Geçersizleri ayıkla; aynı paket içinde iki kez gelen id'yi bir kez say.
        var adaylar = new Dictionary<string, Mesaj>();
        int gecersiz = 0, tekrar = 0;
        foreach (var dto in istek.Mesajlar)
        {
            var mesaj = Donustur(dto, istek.IletenCihazId, simdi);
            if (mesaj == null) gecersiz++;
            else if (!adaylar.TryAdd(mesaj.Id, mesaj)) tekrar++;
        }

        // 2) BAN: banlı gönderenlerin normal MESAJ'ları kaydedilmez,
        //    "engellendi" sayılır. Banlı kişinin SOS'u ve GUVENDEYIM'i her zaman kaydedilir
        //    (hayati olabilir; panelde görünmeli).
        var gonderenler = adaylar.Values
            .Where(m => !BandanMuaf(m))
            .Select(m => m.GonderenId)
            .Distinct()
            .ToList();
        int engellendi = 0;
        if (gonderenler.Count > 0)
        {
            var banlilar = (await db.Kullanicilar
                .Where(k => k.Banli && gonderenler.Contains(k.Id))
                .Select(k => k.Id)
                .ToListAsync()).ToHashSet();
            foreach (var m in adaylar.Values.ToList())
            {
                if (!BandanMuaf(m) && banlilar.Contains(m.GonderenId))
                {
                    adaylar.Remove(m.Id);
                    engellendi++;
                }
            }
        }

        // 3) Veritabanında zaten olanları çıkar (sık görülen durum: başka bir
        //    telefon bu mesajları daha önce yüklemiş).
        var idler = adaylar.Keys.ToList();
        var mevcutlar = await db.Mesajlar
            .Where(m => idler.Contains(m.Id))
            .Select(m => m.Id)
            .ToListAsync();
        foreach (var id in mevcutlar)
        {
            adaylar.Remove(id);
            tekrar++;
        }

        var yeniler = adaylar.Values.ToList();
        if (yeniler.Count == 0) return new TopluYuklemeSonucu(0, tekrar, gecersiz, engellendi);

        // 4) Yenileri tek seferde eklemeyi dene (hızlı yol).
        db.Mesajlar.AddRange(yeniler);
        try
        {
            await db.SaveChangesAsync();
            return new TopluYuklemeSonucu(yeniler.Count, tekrar, gecersiz, engellendi);
        }
        catch (DbUpdateException ex) when (BirincilAnahtarCakismasiMi(ex))
        {
            // 5) YARIŞ DURUMU: 3. adımla 4. adım arasında başka bir istek
            //    (başka bir telefon) aynı mesajlardan birini eklemiş. Toplu
            //    ekleme bir bütün olarak geri alındı; şimdi tek tek ekleyip
            //    çakışanları "tekrar" sayıyoruz.
            db.ChangeTracker.Clear();
        }

        int yeni = 0;
        foreach (var mesaj in yeniler)
        {
            db.Mesajlar.Add(mesaj);
            try
            {
                await db.SaveChangesAsync();
                yeni++;
            }
            catch (DbUpdateException ex) when (BirincilAnahtarCakismasiMi(ex))
            {
                tekrar++;
            }
            finally
            {
                db.ChangeTracker.Clear();
            }
        }
        return new TopluYuklemeSonucu(yeni, tekrar, gecersiz, engellendi);
    }

    /// <summary>
    /// SQL Server hata kodları: 2627 = PRIMARY KEY / UNIQUE kısıtı ihlali,
    /// 2601 = benzersiz indekse tekrar eden satır.
    /// </summary>
    public static bool BirincilAnahtarCakismasiMi(DbUpdateException ex) =>
        ex.InnerException is SqlException { Number: 2627 or 2601 };

    /// <summary>Telefondan gelen JSON'u doğrulayıp tabloya uygun nesneye çevirir; geçersizse null.</summary>
    private static Mesaj? Donustur(MesajDto d, string? iletenCihazId, DateTimeOffset simdi)
    {
        if (string.IsNullOrWhiteSpace(d.Id) || d.Id.Length > 64) return null;
        if (!MesajTipleri.GecerliMi(d.Tip)) return null;
        if (string.IsNullOrWhiteSpace(d.GonderenId) || d.Zaman == null || d.Ttl is null or < 0) return null;
        if (d.OlayId?.Length > 64 || d.GonderenId.Length > 64) return null;

        var ttl = Math.Min(d.Ttl.Value, BaslangicTtl);
        return new Mesaj
        {
            Id = d.Id,
            OlayId = d.OlayId,
            Tip = d.Tip!,
            GonderenId = d.GonderenId,
            GonderenAd = Kirp(d.GonderenAd ?? "", 50),
            Icerik = Kirp(d.Icerik ?? "", 1000),
            Enlem = d.Enlem,
            Boylam = d.Boylam,
            Pil = d.Pil,
            Zaman = d.Zaman.Value,
            Ttl = ttl,
            // Telefon adımı gönderdiyse onu (0 = yükleyen telefon mesajı kendisi
            // yazmış), göndermediyse TTL'den hesapla (adım = 10 - ttl + 1)
            Adim = d.Adim is >= 0 ? d.Adim.Value : BaslangicTtl - ttl + 1,
            SunucuyaGelis = simdi,
            IletenCihazId = iletenCihazId,
            Durum = d.Tip == MesajTipleri.Sos ? SosDurumlari.Bekliyor : null,
        };
    }

    /// <summary>
    /// Ban bu mesajları ENGELLEMEZ: SOS (hayat kurtarabilir) ve onu kapatan
    /// GUVENDEYIM (kurtulduğunu bildiremeyen kişiyi ekip boşuna arar).
    /// </summary>
    private static bool BandanMuaf(Mesaj m) =>
        m.Tip == MesajTipleri.Sos || m.Tip == MesajTipleri.Guvendeyim;

    private static string Kirp(string s, int uzunluk) => s.Length <= uzunluk ? s : s[..uzunluk];
}
