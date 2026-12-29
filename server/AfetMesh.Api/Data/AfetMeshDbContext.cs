using AfetMesh.Api.Models;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Data;

public class AfetMeshDbContext(DbContextOptions<AfetMeshDbContext> options) : DbContext(options)
{
    public DbSet<Kullanici> Kullanicilar => Set<Kullanici>();
    public DbSet<Mesaj> Mesajlar => Set<Mesaj>();
    public DbSet<ToplanmaAlani> ToplanmaAlanlari => Set<ToplanmaAlani>();
    public DbSet<PanelKullanicisi> PanelKullanicilari => Set<PanelKullanicisi>();
    public DbSet<Takip> Takipler => Set<Takip>();

    protected override void OnModelCreating(ModelBuilder model)
    {
        model.Entity<Kullanici>(e =>
        {
            e.ToTable("Kullanicilar");
            e.Property(k => k.Id).HasMaxLength(64);
            e.Property(k => k.Ad).HasMaxLength(50);
            e.Property(k => k.BanNedeni).HasMaxLength(250);
            // Banlayan panel hesabı silinirse ban kalır, sadece "kim banladı" boşalır
            e.HasOne<PanelKullanicisi>().WithMany()
                .HasForeignKey(k => k.BanlayanId)
                .OnDelete(DeleteBehavior.SetNull);
        });

        model.Entity<PanelKullanicisi>(e =>
        {
            e.ToTable("PanelKullanicilari");
            e.Property(p => p.KullaniciAdi).HasMaxLength(50);
            e.Property(p => p.SifreHash).HasMaxLength(256);
            e.Property(p => p.Rol).HasMaxLength(16);
            // Aynı kullanıcı adıyla iki hesap olamaz
            e.HasIndex(p => p.KullaniciAdi).IsUnique();
        });

        model.Entity<Takip>(e =>
        {
            e.ToTable("Takipler");
            // Kişi başına tek takip: aynı kişiyi iki operatör aynı anda üstlenemez
            e.HasKey(t => t.GonderenId);
            e.Property(t => t.GonderenId).HasMaxLength(64);
            // Operatörün hesabı silinirse üstlendiği kişiler serbest kalır
            e.HasOne(t => t.PanelKullanicisi).WithMany()
                .HasForeignKey(t => t.PanelKullaniciId)
                .OnDelete(DeleteBehavior.Cascade);
            // Not: GonderenId'ye yabancı anahtar YOK (kişinin Kullanicilar satırı olmayabilir).
        });

        model.Entity<Mesaj>(e =>
        {
            e.ToTable("Mesajlar");
            // Id telefondan gelir (UUID); sunucu üretmez.
            e.Property(m => m.Id).HasMaxLength(64).ValueGeneratedNever();
            e.Property(m => m.OlayId).HasMaxLength(64);
            e.Property(m => m.Tip).HasMaxLength(16);
            e.Property(m => m.GonderenId).HasMaxLength(64);
            e.Property(m => m.GonderenAd).HasMaxLength(50);
            e.Property(m => m.Icerik).HasMaxLength(1000);
            e.Property(m => m.IletenCihazId).HasMaxLength(64);
            e.Property(m => m.Durum).HasMaxLength(16);
            // SOS listesi olay bazında ve tipe göre sorgulanıyor
            e.HasIndex(m => m.OlayId);
            e.HasIndex(m => m.Tip);
            // Kişi kartı ve kişiye göre filtre gönderene göre sorguluyor
            e.HasIndex(m => m.GonderenId);
            // Not: GonderenId'ye yabancı anahtar YOK. Mesajı yazan kişi hiç
            // internete çıkmamış (kayıt olmamış) olabilir; mesajını başkası taşır.
        });

        model.Entity<ToplanmaAlani>(e =>
        {
            e.ToTable("ToplanmaAlanlari");
            e.Property(t => t.Ad).HasMaxLength(100);
            e.Property(t => t.Aciklama).HasMaxLength(250);

            // Örnek veri: İstanbul'da 5 alan. Koordinatlar yaklaşık; gerçek
            // toplanma alanları için AFAD / e-Devlet listesine bakılmalı.
            e.HasData(
                new ToplanmaAlani { Id = 1, Ad = "Yenikapı Etkinlik Alanı (örnek)", Enlem = 41.0010, Boylam = 28.9560, Aciklama = "Fatih" },
                new ToplanmaAlani { Id = 2, Ad = "Maçka Demokrasi Parkı (örnek)", Enlem = 41.0440, Boylam = 28.9930, Aciklama = "Şişli / Beşiktaş" },
                new ToplanmaAlani { Id = 3, Ad = "Yoğurtçu Parkı (örnek)", Enlem = 40.9845, Boylam = 29.0330, Aciklama = "Kadıköy" },
                new ToplanmaAlani { Id = 4, Ad = "Fethi Paşa Korusu (örnek)", Enlem = 41.0340, Boylam = 29.0230, Aciklama = "Üsküdar" },
                new ToplanmaAlani { Id = 5, Ad = "Bakırköy Botanik Parkı (örnek)", Enlem = 40.9760, Boylam = 28.8590, Aciklama = "Bakırköy" }
            );
        });
    }
}
