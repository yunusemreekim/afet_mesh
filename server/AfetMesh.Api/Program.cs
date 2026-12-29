using AfetMesh.Api.Data;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.EntityFrameworkCore;

var builder = WebApplication.CreateBuilder(args);

// Veritabanı: bağlantı dizesi appsettings.Development.json'da ("AfetMesh")
builder.Services.AddDbContext<AfetMeshDbContext>(o =>
    o.UseSqlServer(builder.Configuration.GetConnectionString("AfetMesh")
        ?? throw new InvalidOperationException("ConnectionStrings:AfetMesh tanımlı değil (appsettings.Development.json)")));

builder.Services.AddScoped<MesajKayitServisi>();
builder.Services.AddScoped<SosServisi>();
builder.Services.AddScoped<KisiServisi>();
builder.Services.AddScoped<PanelHesapServisi>();
builder.Services.AddControllers();

// Panel girişi: çerez (cookie) tabanlı oturum. ASP.NET Identity yok.
builder.Services.AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
    .AddCookie(o =>
    {
        o.Cookie.Name = "AfetMeshPanel";
        o.Cookie.HttpOnly = true;                 // JavaScript çereze erişemez
        o.Cookie.SameSite = SameSiteMode.Strict;  // başka siteden gelen isteğe çerez eklenmez (CSRF önlemi)
        o.ExpireTimeSpan = TimeSpan.FromHours(12);
        o.SlidingExpiration = true;
        o.LoginPath = "/giris.html";

        // /api/... isteklerinde giriş sayfasına YÖNLENDİRME yapma: oturum yoksa
        // 401, yetki yoksa 403 dön (panel JavaScript'i buna göre davranır).
        o.Events.OnRedirectToLogin = ctx => ApiIseDurumKodu(ctx, StatusCodes.Status401Unauthorized);
        o.Events.OnRedirectToAccessDenied = ctx => ApiIseDurumKodu(ctx, StatusCodes.Status403Forbidden);

        // Silinen ya da rolü değişen hesabın oturumu hemen düşsün
        o.Events.OnValidatePrincipal = PanelHesapServisi.OturumuDogrulaAsync;
    });

builder.Services.AddAuthorization(o =>
{
    // Varsayılan kural: HER uç nokta giriş ister. Telefonların kullandığı açık
    // uçlar (kullanıcı kaydı, toplu yükleme, toplanma alanları, banlılar)
    // [AllowAnonymous] ile işaretli. Yeni bir uç yanlışlıkla açık kalmasın diye.
    o.FallbackPolicy = new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build();
});

// Swagger: http://localhost:5080/swagger
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();

var app = builder.Build();

// Açılışta bekleyen migration'ları uygula: "dotnet run" tek başına yetsin,
// veritabanı ve örnek toplanma alanları yoksa oluşsun. Hiç admin yoksa
// "admin" hesabı açılır (şifre: Panel:IlkAdminSifresi).
using (var kapsam = app.Services.CreateScope())
{
    kapsam.ServiceProvider.GetRequiredService<AfetMeshDbContext>().Database.Migrate();
    await kapsam.ServiceProvider.GetRequiredService<PanelHesapServisi>()
        .IlkAdminiOlusturAsync(app.Configuration["Panel:IlkAdminSifresi"], app.Logger);
}

// Ders projesi: Swagger her ortamda açık.
app.UseSwagger();
app.UseSwaggerUI();

// Web paneli: wwwroot/index.html → http://localhost:5080/
// Statik dosyalar girişten ÖNCE: giris.html ve index.html herkese açık;
// veriler /api/... üzerinden geldiği için korunan kısım API'dir.
app.UseDefaultFiles();
app.UseStaticFiles();

app.UseAuthentication();
app.UseAuthorization();

// Not: HTTPS yönlendirmesi yok. Telefonlar yerel ağda düz HTTP ile bağlanıyor.
app.MapControllers();

app.Run();

// /api/... ise durum kodu döner, değilse normal yönlendirme (ör. giris.html'e)
static Task ApiIseDurumKodu(Microsoft.AspNetCore.Authentication.RedirectContext<CookieAuthenticationOptions> ctx, int kod)
{
    if (ctx.Request.Path.StartsWithSegments("/api"))
        ctx.Response.StatusCode = kod;
    else
        ctx.Response.Redirect(ctx.RedirectUri);
    return Task.CompletedTask;
}

// Testlerdeki WebApplicationFactory<Program> için
public partial class Program;
