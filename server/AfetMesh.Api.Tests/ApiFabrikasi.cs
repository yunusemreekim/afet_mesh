using AfetMesh.Api.Data;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Tests;

/// <summary>
/// Testler için API'yi bellekte çalıştırır. Her test sınıfı GERÇEK SQL
/// Server'da kendine ait geçici bir veritabanı kullanır (yarış durumu ve
/// birincil anahtar çakışması gerçek veritabanında denensin diye).
///
/// SQL Server adresi: AFETMESH_TEST_SQL ortam değişkeni, yoksa .\SQLEXPRESS
/// </summary>
public class ApiFabrikasi : WebApplicationFactory<Program>, IAsyncLifetime
{
    public const string TestPanelSifresi = "AfetMesh-Test-Panel!";

    public string BaglantiDizesi { get; } =
        $"Server={Environment.GetEnvironmentVariable("AFETMESH_TEST_SQL") ?? @".\SQLEXPRESS"};" +
        $"Database=AfetMeshTest_{Guid.NewGuid():N};Trusted_Connection=True;TrustServerCertificate=True";

    protected override void ConfigureWebHost(IWebHostBuilder builder)
    {
        // Program.cs açılışta Migrate() çağırdığı için veritabanı kendiliğinden oluşur
        builder.UseSetting("ConnectionStrings:AfetMesh", BaglantiDizesi);
        builder.UseSetting("Panel:IlkAdminSifresi", TestPanelSifresi);
    }

    /// <summary>API'yi aradan çıkarıp veritabanına doğrudan bağlanan bir bağlam</summary>
    public AfetMeshDbContext YeniBaglam(params Microsoft.EntityFrameworkCore.Diagnostics.IInterceptor[] araKatmanlar) =>
        new(new DbContextOptionsBuilder<AfetMeshDbContext>()
            .UseSqlServer(BaglantiDizesi)
            .AddInterceptors(araKatmanlar)
            .Options);

    public Task InitializeAsync()
    {
        _ = Server; // sunucuyu başlat → migration uygulanır
        return Task.CompletedTask;
    }

    async Task IAsyncLifetime.DisposeAsync()
    {
        await using (var db = YeniBaglam()) await db.Database.EnsureDeletedAsync();
        await base.DisposeAsync();
    }
}
