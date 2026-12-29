using AfetMesh.Api.Data;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Controllers;

[ApiController]
[Route("api/kullanicilar")]
public class KullanicilarController(AfetMeshDbContext db) : ControllerBase
{
    /// <summary>Cihaz kaydı: yoksa ekler, varsa adını ve son görülme zamanını günceller.</summary>
    /// <remarks>AÇIK uç: telefonlar panele giriş yapmaz.</remarks>
    [AllowAnonymous]
    [HttpPost]
    public async Task<ActionResult<Kullanici>> KaydetVeyaGuncelle(KullaniciKayitIstegi istek)
    {
        var simdi = DateTimeOffset.UtcNow;
        var kullanici = await db.Kullanicilar.FindAsync(istek.CihazId);
        if (kullanici == null)
        {
            kullanici = new Kullanici { Id = istek.CihazId, Ad = istek.Ad, IlkKayit = simdi, SonGorulme = simdi };
            db.Kullanicilar.Add(kullanici);
        }
        else
        {
            kullanici.Ad = istek.Ad;
            kullanici.SonGorulme = simdi;
        }

        try
        {
            await db.SaveChangesAsync();
        }
        catch (DbUpdateException ex) when (MesajKayitServisi.BirincilAnahtarCakismasiMi(ex))
        {
            // Aynı telefon iki isteği aynı anda attı ve ikisi de "yok" gördü.
            // Kayıt zaten oluşmuş; sorun değil.
        }
        return Ok(kullanici);
    }
}
