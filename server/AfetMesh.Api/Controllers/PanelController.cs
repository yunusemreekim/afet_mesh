using AfetMesh.Api.Data;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Controllers;

/// <summary>Panel girişi/çıkışı ve panel hesaplarının yönetimi (hesaplar: sadece admin).</summary>
[ApiController]
[Route("api/panel")]
public class PanelController(AfetMeshDbContext db, PanelHesapServisi hesaplar) : ControllerBase
{
    /// <summary>Giriş: doğruysa oturum çerezi verilir.</summary>
    [AllowAnonymous]
    [HttpPost("giris")]
    public async Task<ActionResult<PanelHesabi>> Giris(GirisIstegi istek)
    {
        var hesap = await hesaplar.GirisDogrulaAsync(istek.KullaniciAdi.Trim(), istek.Sifre);
        if (hesap == null) return Unauthorized("Kullanıcı adı ya da şifre yanlış");

        await HttpContext.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme,
            PanelOturumu.KimlikOlustur(hesap));
        return Hesap(hesap);
    }

    /// <summary>Çıkış: oturum çerezi silinir.</summary>
    [AllowAnonymous]
    [HttpPost("cikis")]
    public async Task<IActionResult> Cikis()
    {
        await HttpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        return NoContent();
    }

    /// <summary>Oturumdaki kullanıcı. Panel açılışta buna sorar; 401 ise giris.html'e gider.</summary>
    [HttpGet("ben")]
    public async Task<ActionResult<PanelHesabi>> Ben()
    {
        var id = User.PanelKullaniciId();
        var hesap = id == null ? null : await db.PanelKullanicilari.FindAsync(id.Value);
        if (hesap == null) return Unauthorized();
        return Hesap(hesap);
    }

    // -------------------------------------------------------------------------
    // Hesap yönetimi (sadece admin)
    // -------------------------------------------------------------------------

    [Authorize(Roles = PanelRolleri.Admin)]
    [HttpGet("hesaplar")]
    public async Task<List<PanelHesabi>> Hesaplar() =>
        await db.PanelKullanicilari.AsNoTracking()
            .OrderBy(p => p.KullaniciAdi)
            .Select(p => new PanelHesabi(p.Id, p.KullaniciAdi, p.Rol, p.Olusturma))
            .ToListAsync();

    [Authorize(Roles = PanelRolleri.Admin)]
    [HttpPost("hesaplar")]
    public async Task<ActionResult<PanelHesabi>> HesapEkle(HesapEklemeIstegi istek)
    {
        if (!PanelRolleri.GecerliMi(istek.Rol))
            return BadRequest("rol 'Admin' ya da 'Operator' olmalı");
        var ad = istek.KullaniciAdi.Trim();
        if (ad.Length < 3) return BadRequest("Kullanıcı adı en az 3 karakter olmalı");
        if (await db.PanelKullanicilari.AnyAsync(p => p.KullaniciAdi == ad))
            return Conflict("Bu kullanıcı adı zaten var");

        try
        {
            var hesap = await hesaplar.HesapEkleAsync(ad, istek.Sifre, istek.Rol, DateTimeOffset.UtcNow);
            return Created($"/api/panel/hesaplar/{hesap.Id}", Hesap(hesap));
        }
        catch (DbUpdateException ex) when (MesajKayitServisi.BirincilAnahtarCakismasiMi(ex))
        {
            // Aynı adla iki istek aynı anda geldi
            return Conflict("Bu kullanıcı adı zaten var");
        }
    }

    /// <summary>Hesap siler. Son kalan admin ve kişinin kendi hesabı silinemez.</summary>
    [Authorize(Roles = PanelRolleri.Admin)]
    [HttpDelete("hesaplar/{id:int}")]
    public async Task<IActionResult> HesapSil(int id)
    {
        var hedef = await db.PanelKullanicilari.FindAsync(id);
        if (hedef == null) return NotFound();

        if (hedef.Rol == PanelRolleri.Admin
            && await db.PanelKullanicilari.CountAsync(p => p.Rol == PanelRolleri.Admin) <= 1)
            return BadRequest("Son kalan admin silinemez");
        if (hedef.Id == User.PanelKullaniciId())
            return BadRequest("Kendi hesabınızı silemezsiniz");

        // Bu hesabın takipleri (cascade) silinir, banladığı kişilerin "banlayan"ı boşalır (set null)
        db.PanelKullanicilari.Remove(hedef);
        await db.SaveChangesAsync();
        return NoContent();
    }

    private static PanelHesabi Hesap(PanelKullanicisi p) =>
        new PanelHesabi(p.Id, p.KullaniciAdi, p.Rol, p.Olusturma);
}
