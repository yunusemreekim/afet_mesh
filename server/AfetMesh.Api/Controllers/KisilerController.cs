using AfetMesh.Api.Data;
using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Controllers;

/// <summary>
/// Kişi kartı (gonderenId bazında), "İlgileniyorum / Bırak" ve "Banla / Banı kaldır".
/// Hepsi panel girişi ister; ban sadece admin.
/// </summary>
[ApiController]
[Route("api/kisiler")]
public class KisilerController(AfetMeshDbContext db, KisiServisi kisiler) : ControllerBase
{
    /// <summary>Kişi kartı: son konum, pil, son görülme, mesaj geçmişi, ilgilenen operatör, ban bilgisi.</summary>
    [HttpGet("{gonderenId}")]
    public async Task<ActionResult<KisiKarti>> Kart(string gonderenId)
    {
        var kart = await kisiler.KartiGetirAsync(gonderenId);
        return kart == null ? NotFound() : kart;
    }

    // -------------------------------------------------------------------------
    // Takip ("İlgileniyorum"): kişi başına tek operatör
    // -------------------------------------------------------------------------

    /// <summary>İlgileniyorum: kişiyi oturumdaki operatör üstlenir.</summary>
    [HttpPost("{gonderenId}/takip")]
    public async Task<IActionResult> Ilgileniyorum(string gonderenId)
    {
        if (!await kisiler.KisiVarMiAsync(gonderenId)) return NotFound();
        var ben = User.PanelKullaniciId()!.Value;

        var mevcut = await db.Takipler.Include(t => t.PanelKullanicisi)
            .FirstOrDefaultAsync(t => t.GonderenId == gonderenId);
        if (mevcut != null)
        {
            return mevcut.PanelKullaniciId == ben
                ? NoContent() // zaten benim
                : Conflict($"Bu kişiyle zaten {mevcut.PanelKullanicisi?.KullaniciAdi} ilgileniyor");
        }

        db.Takipler.Add(new Takip { GonderenId = gonderenId, PanelKullaniciId = ben, Baslangic = DateTimeOffset.UtcNow });
        try
        {
            await db.SaveChangesAsync();
        }
        catch (DbUpdateException ex) when (MesajKayitServisi.BirincilAnahtarCakismasiMi(ex))
        {
            // İki operatör aynı anda bastı; ilk kaydeden kazandı
            return Conflict("Bu kişiyi az önce başka bir operatör üstlendi");
        }
        return NoContent();
    }

    /// <summary>Bırak: takibi sadece üstlenen operatör ya da bir admin kaldırabilir.</summary>
    [HttpDelete("{gonderenId}/takip")]
    public async Task<IActionResult> Birak(string gonderenId)
    {
        var mevcut = await db.Takipler.FindAsync(gonderenId);
        if (mevcut == null) return NoContent(); // zaten kimse ilgilenmiyor

        if (mevcut.PanelKullaniciId != User.PanelKullaniciId() && !User.IsInRole(PanelRolleri.Admin))
            return StatusCode(StatusCodes.Status403Forbidden, "Bu kişiyle başka bir operatör ilgileniyor");

        db.Takipler.Remove(mevcut);
        await db.SaveChangesAsync();
        return NoContent();
    }

    // -------------------------------------------------------------------------
    // Ban (sadece admin)
    // -------------------------------------------------------------------------

    /// <summary>
    /// Banla: sunucu bu kişinin normal mesajlarını (SOS ve GUVENDEYIM hariç) artık kaydetmez;
    /// telefonlar GET /api/banlilar ile listeyi alıp mesh'te de iletmez.
    /// Kişinin Kullanicilar satırı yoksa (hiç internete çıkmamış) burada oluşturulur.
    /// </summary>
    [Authorize(Roles = PanelRolleri.Admin)]
    [HttpPost("{gonderenId}/ban")]
    public async Task<IActionResult> Banla(string gonderenId, BanIstegi istek)
    {
        if (gonderenId.Length > 64) return BadRequest("gonderenId çok uzun");
        var simdi = DateTimeOffset.UtcNow;
        var neden = string.IsNullOrWhiteSpace(istek.Neden) ? null : istek.Neden.Trim();

        // İki deneme: telefon tam bu sırada POST /api/kullanicilar ile kayıt
        // olursa ilk denemede birincil anahtar çakışır; ikincide satır vardır.
        for (var deneme = 1; ; deneme++)
        {
            var kullanici = await db.Kullanicilar.FindAsync(gonderenId);
            if (kullanici == null)
            {
                // Satır yok: adı ve zamanı kişinin en son mesajından al
                var son = await db.Mesajlar.AsNoTracking()
                    .Where(m => m.GonderenId == gonderenId)
                    .OrderByDescending(m => m.Zaman)
                    .FirstOrDefaultAsync();
                if (son == null) return NotFound("Bu kimlikle ne mesaj ne telefon kaydı var");
                kullanici = new Kullanici { Id = gonderenId, Ad = son.GonderenAd, IlkKayit = son.Zaman, SonGorulme = son.Zaman };
                db.Kullanicilar.Add(kullanici);
            }

            kullanici.Banli = true;
            kullanici.BanZamani = simdi;
            kullanici.BanNedeni = neden;
            kullanici.BanlayanId = User.PanelKullaniciId();
            try
            {
                await db.SaveChangesAsync();
                return NoContent();
            }
            catch (DbUpdateException ex) when (deneme == 1 && MesajKayitServisi.BirincilAnahtarCakismasiMi(ex))
            {
                db.ChangeTracker.Clear();
            }
        }
    }

    /// <summary>Banı kaldır: kişinin bundan sonraki mesajları yine kaydedilir.</summary>
    [Authorize(Roles = PanelRolleri.Admin)]
    [HttpDelete("{gonderenId}/ban")]
    public async Task<IActionResult> BaniKaldir(string gonderenId)
    {
        var kullanici = await db.Kullanicilar.FindAsync(gonderenId);
        if (kullanici == null) return NotFound();

        kullanici.Banli = false;
        kullanici.BanZamani = null;
        kullanici.BanNedeni = null;
        kullanici.BanlayanId = null;
        await db.SaveChangesAsync();
        return NoContent();
    }
}
