using System.Net;
using System.Net.Http.Json;
using AfetMesh.Api.Dtos;
using Microsoft.AspNetCore.Mvc.Testing;
using static AfetMesh.Api.Tests.MesajlarTestleri;

namespace AfetMesh.Api.Tests;

public class SosTestleri(ApiFabrikasi fabrika) : IClassFixture<ApiFabrikasi>, IAsyncLifetime
{
    private readonly HttpClient _panel = fabrika.CreateClient();
    private readonly HttpClient _telefon = fabrika.CreateClient(new WebApplicationFactoryClientOptions
    {
        HandleCookies = false,
    });

    public async Task InitializeAsync()
    {
        using var cevap = await _panel.PostAsJsonAsync("/api/panel/giris",
            new GirisIstegi("admin", ApiFabrikasi.TestPanelSifresi));
        Assert.Equal(HttpStatusCode.OK, cevap.StatusCode);
    }

    public Task DisposeAsync()
    {
        _panel.Dispose();
        _telefon.Dispose();
        return Task.CompletedTask;
    }

    private async Task Yukle(string ileten, params MesajDto[] mesajlar)
    {
        using var cevap = await _telefon.PostAsJsonAsync("/api/mesajlar/toplu", new TopluYuklemeIstegi(ileten, [.. mesajlar]));
        cevap.EnsureSuccessStatusCode();
    }

    private async Task<SosOlayi?> OlayiBul(string olayId, string? durum = null)
    {
        var liste = await _panel.GetFromJsonAsync<List<SosOlayi>>("/api/sos" + (durum == null ? "" : "?durum=" + durum));
        return liste!.SingleOrDefault(o => o.OlayId == olayId);
    }

    [Fact]
    public async Task Ayni_olayin_SOSlari_tek_satirda_en_guncel_konumla_birlesir()
    {
        var olay = Guid.NewGuid().ToString();
        var t0 = DateTimeOffset.UtcNow.AddMinutes(-2);
        var sos1 = OrnekMesaj(tip: "SOS", olayId: olay, zaman: t0, enlem: 41.00, boylam: 29.00, pil: 60, ttl: 9);
        var sos2 = OrnekMesaj(tip: "SOS", olayId: olay, zaman: t0.AddMinutes(1), enlem: 41.01, boylam: 29.01, pil: 58, ttl: 8);
        var sos3 = OrnekMesaj(tip: "SOS", olayId: olay, zaman: t0.AddMinutes(2), pil: 55, ttl: 7); // GPS alınamadı

        // En yeni SOS önce yükleniyor; geliş sırası karışık olsa da sonuç aynı olmalı
        await Yukle("telefon-1", sos3, sos1);
        await Yukle("telefon-2", sos2, sos1);
        await Yukle("telefon-1", OrnekMesaj()); // olayla ilgisiz normal mesaj

        var o = await OlayiBul(olay, "Bekliyor");
        Assert.NotNull(o);
        Assert.Equal(3, o.TekrarSayisi);
        Assert.Equal(41.01, o.Enlem);                    // son KONUMLU SOS'un konumu
        Assert.Equal(55, o.Pil);                          // en yeni SOS'un pili
        Assert.Equal(4, o.Adim);                          // en yeni SOS: ttl 7 → 4. adım
        Assert.Equal(2, o.IletenCihazSayisi);
        Assert.Equal("Bekliyor", o.Durum);
        Assert.False(o.SinyalKesildi);
    }

    [Fact]
    public async Task Ulasildi_olarak_isaretlenen_olay_bekleyenlerden_cikar()
    {
        var olay = Guid.NewGuid().ToString();
        await Yukle("t", OrnekMesaj(tip: "SOS", olayId: olay, enlem: 41, boylam: 29));

        var cevap = await _panel.PutAsJsonAsync($"/api/sos/{olay}/durum", new DurumIstegi("Ulasildi"));
        Assert.Equal(HttpStatusCode.NoContent, cevap.StatusCode);

        Assert.Null(await OlayiBul(olay, "Bekliyor"));
        Assert.Equal("Ulasildi", (await OlayiBul(olay, "Ulasildi"))!.Durum);

        // Sonradan gelen eski bir tekrar olayı geri "Bekliyor" yapmaz
        await Yukle("t", OrnekMesaj(tip: "SOS", olayId: olay));
        Assert.Null(await OlayiBul(olay, "Bekliyor"));
    }

    [Fact]
    public async Task Guvendeyim_gelen_olay_bekleyenlerde_gorunmez()
    {
        var olay = Guid.NewGuid().ToString();
        await Yukle("t", OrnekMesaj(tip: "SOS", olayId: olay), OrnekMesaj(tip: "GUVENDEYIM", olayId: olay));

        Assert.Null(await OlayiBul(olay, "Bekliyor"));
        Assert.True((await OlayiBul(olay))!.Guvende);
    }

    [Fact]
    public async Task Bes_dakikadir_SOS_gelmeyen_olay_sinyal_kesildi_olur()
    {
        var olay = Guid.NewGuid().ToString();
        await Yukle("t", OrnekMesaj(tip: "SOS", olayId: olay, zaman: DateTimeOffset.UtcNow.AddMinutes(-7)));

        var o = await OlayiBul(olay, "Bekliyor");
        Assert.True(o!.SinyalKesildi); // silinmez, hâlâ bekleyenlerde
    }

    [Fact]
    public async Task Bilinmeyen_olay_ve_gecersiz_durum_reddedilir()
    {
        var yok = await _panel.PutAsJsonAsync("/api/sos/olmayan-olay/durum", new DurumIstegi("Ulasildi"));
        Assert.Equal(HttpStatusCode.NotFound, yok.StatusCode);

        var gecersiz = await _panel.GetAsync("/api/sos?durum=Kayip");
        Assert.Equal(HttpStatusCode.BadRequest, gecersiz.StatusCode);
    }
}
