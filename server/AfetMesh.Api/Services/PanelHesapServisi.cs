using System.Security.Claims;
using AfetMesh.Api.Data;
using AfetMesh.Api.Models;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Services;

/// <summary>
/// Panel hesapları: şifre doğrulama, hesap ekleme, ilk admin.
/// ASP.NET Identity KULLANILMIYOR; sadece onun PasswordHasher sınıfı
/// (paylaşılan çerçevede hazır gelir, ek paket gerekmez). Şifre tuzlu ve
/// PBKDF2 ile çok turlu hash'lenir; düz metin hiçbir yerde saklanmaz.
/// </summary>
public class PanelHesapServisi(AfetMeshDbContext db)
{
    private static readonly PasswordHasher<PanelKullanicisi> Hasher = new();

    /// <summary>Kullanıcı adı ve şifre doğruysa hesabı, değilse null döner.</summary>
    public async Task<PanelKullanicisi?> GirisDogrulaAsync(string kullaniciAdi, string sifre)
    {
        var hesap = await db.PanelKullanicilari.FirstOrDefaultAsync(p => p.KullaniciAdi == kullaniciAdi);
        if (hesap == null) return null;

        var sonuc = Hasher.VerifyHashedPassword(hesap, hesap.SifreHash, sifre);
        if (sonuc == PasswordVerificationResult.Failed) return null;
        if (sonuc == PasswordVerificationResult.SuccessRehashNeeded)
        {
            // Hash eski bir formatta: doğru şifreyle güncel formata çevir
            hesap.SifreHash = Hasher.HashPassword(hesap, sifre);
            await db.SaveChangesAsync();
        }
        return hesap;
    }

    /// <summary>Yeni panel hesabı ekler. Kullanıcı adı doluysa DbUpdateException (benzersiz indeks).</summary>
    public async Task<PanelKullanicisi> HesapEkleAsync(string kullaniciAdi, string sifre, string rol, DateTimeOffset simdi)
    {
        var hesap = new PanelKullanicisi { KullaniciAdi = kullaniciAdi, Rol = rol, Olusturma = simdi };
        hesap.SifreHash = Hasher.HashPassword(hesap, sifre);
        db.PanelKullanicilari.Add(hesap);
        await db.SaveChangesAsync();
        return hesap;
    }

    /// <summary>
    /// Açılışta çağrılır: hiç Admin yoksa "admin" hesabını oluşturur.
    /// Şifre appsettings.Development.json → Panel:IlkAdminSifresi.
    /// </summary>
    public async Task IlkAdminiOlusturAsync(string? sifre, ILogger log)
    {
        if (await db.PanelKullanicilari.AnyAsync(p => p.Rol == PanelRolleri.Admin)) return;
        if (string.IsNullOrWhiteSpace(sifre))
        {
            log.LogWarning("Panelde hiç admin yok ve Panel:IlkAdminSifresi ayarlanmamış; panele giriş yapılamaz.");
            return;
        }

        // "admin" adı başka rolle alınmışsa (admin silinip operatör "admin" adını almışsa) ona dokunma
        if (await db.PanelKullanicilari.AnyAsync(p => p.KullaniciAdi == "admin"))
        {
            log.LogWarning("Panelde hiç admin yok ama 'admin' kullanıcı adı başka bir hesapta; ilk admin oluşturulmadı.");
            return;
        }

        try
        {
            await HesapEkleAsync("admin", sifre, PanelRolleri.Admin, DateTimeOffset.UtcNow);
            log.LogInformation("İlk panel hesabı oluşturuldu: admin (şifre: Panel:IlkAdminSifresi)");
        }
        catch (DbUpdateException ex) when (MesajKayitServisi.BirincilAnahtarCakismasiMi(ex))
        {
            // Aynı anda açılan başka bir örnek oluşturmuş; sorun değil.
        }
    }

    /// <summary>
    /// Her istekte çerezi doğrular: hesap silinmişse ya da rolü değişmişse
    /// oturum hemen düşer (çerezin süresinin dolmasını beklemeden).
    /// Program.cs'te cookie Events.OnValidatePrincipal'a bağlı.
    /// </summary>
    public static async Task OturumuDogrulaAsync(CookieValidatePrincipalContext ctx)
    {
        var id = ctx.Principal?.PanelKullaniciId();
        var rol = ctx.Principal?.FindFirstValue(ClaimTypes.Role);
        var db = ctx.HttpContext.RequestServices.GetRequiredService<AfetMeshDbContext>();

        var gecerli = id != null && await db.PanelKullanicilari.AnyAsync(p => p.Id == id && p.Rol == rol);
        if (!gecerli)
        {
            ctx.RejectPrincipal();
            await ctx.HttpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        }
    }
}

/// <summary>Oturumdaki kullanıcının bilgilerini çerezdeki claim'lerden okur.</summary>
public static class PanelOturumu
{
    /// <summary>Giriş yapmış panel kullanıcısının Id'si (çerezde yoksa null)</summary>
    public static int? PanelKullaniciId(this ClaimsPrincipal kullanici) =>
        int.TryParse(kullanici.FindFirstValue(ClaimTypes.NameIdentifier), out var id) ? id : null;

    /// <summary>Giriş sırasında çereze yazılacak kimlik</summary>
    public static ClaimsPrincipal KimlikOlustur(PanelKullanicisi hesap) =>
        new(new ClaimsIdentity(
            [
                new Claim(ClaimTypes.NameIdentifier, hesap.Id.ToString()),
                new Claim(ClaimTypes.Name, hesap.KullaniciAdi),
                new Claim(ClaimTypes.Role, hesap.Rol),
            ],
            CookieAuthenticationDefaults.AuthenticationScheme));
}
