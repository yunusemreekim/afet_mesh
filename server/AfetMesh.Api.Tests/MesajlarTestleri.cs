using System.Net;
using System.Net.Http.Json;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using AfetMesh.Api.Services;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;

namespace AfetMesh.Api.Tests;

public class MesajlarTestleri(ApiFabrikasi fabrika) : IClassFixture<ApiFabrikasi>
{
    private readonly HttpClient _istemci = fabrika.CreateClient();

    /// <summary>Telefonun göndereceği gibi bir mesaj JSON'u</summary>
    public static MesajDto OrnekMesaj(string? id = null, string tip = "MESAJ", string? olayId = null,
        DateTimeOffset? zaman = null, double? enlem = null, double? boylam = null, int? pil = null, int ttl = 8) =>
        new(id ?? Guid.NewGuid().ToString(), olayId, tip, "cihaz-ayse", "Ayşe", "Merhaba",
            enlem, boylam, pil, zaman ?? DateTimeOffset.UtcNow, ttl, null);

    private async Task<TopluYuklemeSonucu> Yukle(string ileten, IEnumerable<MesajDto> mesajlar)
    {
        var cevap = await _istemci.PostAsJsonAsync("/api/mesajlar/toplu",
            new TopluYuklemeIstegi(ileten, mesajlar.ToList()));
        Assert.Equal(HttpStatusCode.OK, cevap.StatusCode);
        return (await cevap.Content.ReadFromJsonAsync<TopluYuklemeSonucu>())!;
    }

    [Fact]
    public async Task Ayni_paket_iki_kez_gelirse_ikincide_0_yeni()
    {
        var paket = Enumerable.Range(0, 5).Select(_ => OrnekMesaj()).ToList();

        var ilk = await Yukle("telefon-1", paket);
        var ikinci = await Yukle("telefon-2", paket);

        Assert.Equal(new TopluYuklemeSonucu(5, 0, 0), ilk);
        Assert.Equal(new TopluYuklemeSonucu(0, 5, 0), ikinci);
    }

    [Fact]
    public async Task Adim_ttlden_hesaplanir_ve_ilk_yukleyen_saklanir()
    {
        var m = OrnekMesaj(ttl: 7); // 10 - 7 + 1 = 4. adım
        await Yukle("telefon-A", [m]);
        await Yukle("telefon-B", [m]);

        await using var db = fabrika.YeniBaglam();
        var kayit = await db.Mesajlar.SingleAsync(x => x.Id == m.Id);
        Assert.Equal(4, kayit.Adim);
        Assert.Equal("telefon-A", kayit.IletenCihazId); // ikinci yükleme üzerine yazmaz
    }

    [Fact]
    public async Task Bozuk_mesaj_paketin_geri_kalanini_engellemez()
    {
        var bozuk = OrnekMesaj() with { Tip = "BILINMEYEN" };
        var idsiz = OrnekMesaj() with { Id = "" };
        var sonuc = await Yukle("telefon-1", [OrnekMesaj(), bozuk, idsiz]);
        Assert.Equal(new TopluYuklemeSonucu(1, 0, 2), sonuc);
    }

    [Fact]
    public async Task Ayni_anda_gelen_istekler_hata_vermez_her_mesaj_bir_kez_kaydedilir()
    {
        // 8 telefon AYNI 30 mesajı AYNI ANDA yüklüyor (mesh'te herkes aynı SOS'ları taşıyor)
        var paket = Enumerable.Range(0, 30).Select(_ => OrnekMesaj()).ToList();
        var istekler = Enumerable.Range(0, 8).Select(i => Yukle($"telefon-{i}", paket));

        var sonuclar = await Task.WhenAll(istekler); // Yukle() her cevabın 200 olduğunu kontrol eder

        Assert.Equal(30, sonuclar.Sum(s => s.Yeni));
        Assert.Equal(8 * 30 - 30, sonuclar.Sum(s => s.Tekrar));
        await using var db = fabrika.YeniBaglam();
        var idler = paket.Select(p => p.Id).ToList();
        Assert.Equal(30, await db.Mesajlar.CountAsync(m => idler.Contains(m.Id)));
    }

    [Fact]
    public async Task Kontrolden_sonra_baskasi_eklerse_cakisma_yakalanir_ve_tekrar_sayilir()
    {
        // Yarışı kesin olarak üretmek için: servis "var mı?" kontrolünü yaptıktan
        // SONRA, kaydetmeden hemen önce başka bir bağlantı mesajlardan birini ekliyor.
        var paket = Enumerable.Range(0, 3).Select(_ => OrnekMesaj()).ToList();
        var araya = new ArayaGiren(fabrika, paket[1]);
        await using var db = fabrika.YeniBaglam(araya);

        var sonuc = await new MesajKayitServisi(db).TopluKaydetAsync(
            new TopluYuklemeIstegi("telefon-1", paket), DateTimeOffset.UtcNow);

        Assert.True(araya.Calisti);
        Assert.Equal(new TopluYuklemeSonucu(2, 1, 0), sonuc);
    }

    /// <summary>İlk SaveChanges'ten hemen önce aynı mesajı başka bir bağlantıdan ekler.</summary>
    private class ArayaGiren(ApiFabrikasi fabrika, MesajDto mesaj) : SaveChangesInterceptor
    {
        public bool Calisti { get; private set; }

        public override async ValueTask<InterceptionResult<int>> SavingChangesAsync(
            DbContextEventData eventData, InterceptionResult<int> result, CancellationToken ct = default)
        {
            if (!Calisti)
            {
                Calisti = true;
                await using var baska = fabrika.YeniBaglam();
                baska.Mesajlar.Add(new Mesaj
                {
                    Id = mesaj.Id!, Tip = mesaj.Tip!, GonderenId = mesaj.GonderenId!, GonderenAd = "Ayşe",
                    Icerik = "", Zaman = mesaj.Zaman!.Value, Ttl = 8, Adim = 3,
                    SunucuyaGelis = DateTimeOffset.UtcNow, IletenCihazId = "baska-telefon",
                });
                await baska.SaveChangesAsync(ct);
            }
            return result;
        }
    }

    [Fact]
    public async Task Toplanma_alanlari_5_ornek_doner()
    {
        var alanlar = await _istemci.GetFromJsonAsync<List<ToplanmaAlani>>("/api/toplanma-alanlari");
        Assert.Equal(5, alanlar!.Count);
        Assert.All(alanlar, a => Assert.Contains("(örnek)", a.Ad));
    }

    [Fact]
    public async Task Kullanici_kaydi_varsa_guncellenir()
    {
        var id = Guid.NewGuid().ToString();
        await _istemci.PostAsJsonAsync("/api/kullanicilar", new KullaniciKayitIstegi(id, "Ali"));
        var cevap = await _istemci.PostAsJsonAsync("/api/kullanicilar", new KullaniciKayitIstegi(id, "Ali Veli"));
        Assert.Equal(HttpStatusCode.OK, cevap.StatusCode);

        await using var db = fabrika.YeniBaglam();
        var k = await db.Kullanicilar.SingleAsync(x => x.Id == id);
        Assert.Equal("Ali Veli", k.Ad);
    }
}
