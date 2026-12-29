using System.ComponentModel.DataAnnotations;

namespace AfetMesh.Api.Dtos;

/// <summary>POST /api/kullanicilar gövdesi</summary>
public record KullaniciKayitIstegi(
    [Required, MaxLength(64)] string CihazId,
    [Required, MaxLength(50)] string Ad);

/// <summary>
/// Telefondaki mesaj JSON'u (alan adları birebir aynı). Alanlar bilerek
/// nullable: paketteki tek bir bozuk mesaj tüm yüklemeyi reddettirmesin,
/// servis onu "geçersiz" sayıp atlasın.
/// </summary>
public record MesajDto(
    string? Id,
    string? OlayId,
    string? Tip,
    string? GonderenId,
    string? GonderenAd,
    string? Icerik,
    double? Enlem,
    double? Boylam,
    int? Pil,
    DateTimeOffset? Zaman,
    int? Ttl,
    int? Adim);

/// <summary>POST /api/mesajlar/toplu gövdesi</summary>
public record TopluYuklemeIstegi(
    [MaxLength(64)] string? IletenCihazId,
    [Required, MaxLength(1000)] List<MesajDto> Mesajlar);

/// <summary>
/// Toplu yükleme cevabı: kaç mesaj yeni eklendi, kaçı zaten vardı, kaçı bozuktu,
/// kaçı banlı gönderenden geldiği için kaydedilmedi. Cevap 2xx olduğu için
/// telefon engellenenleri de "gönderildi" işaretler (tekrar denemez).
/// </summary>
public record TopluYuklemeSonucu(int Yeni, int Tekrar, int Gecersiz, int Engellendi = 0);

/// <summary>
/// GET /api/sos cevabındaki tek satır: bir SOS olayının özeti.
/// DurumZamani: olayın KAPANDIĞI an (Ulaşıldı denildiği an ya da GUVENDEYIM
/// mesajının zamanı); açık olaylarda null. IlgilenenOperator: olayın sahibiyle
/// ilgilenen operatörün kullanıcı adı (yoksa null).
/// </summary>
public record SosOlayi(
    string OlayId,
    string GonderenId,
    string GonderenAd,
    double? Enlem,
    double? Boylam,
    int? Pil,
    DateTimeOffset IlkZaman,
    DateTimeOffset SonZaman,
    DateTimeOffset? SonKonumZamani,
    int TekrarSayisi,
    int Adim,
    int IletenCihazSayisi,
    string Durum,
    bool Guvende,
    bool SinyalKesildi,
    DateTimeOffset? DurumZamani = null,
    string? IlgilenenOperator = null,
    bool Banli = false);

/// <summary>PUT /api/sos/{olayId}/durum gövdesi</summary>
public record DurumIstegi([Required] string Durum);

// ---------------------------------------------------------------------------
// Panel girişi ve hesaplar
// ---------------------------------------------------------------------------

/// <summary>POST /api/panel/giris gövdesi</summary>
public record GirisIstegi(
    [Required, MaxLength(50)] string KullaniciAdi,
    [Required, MaxLength(100)] string Sifre);

/// <summary>Panel hesabı (şifre hash'i asla dışarı verilmez)</summary>
public record PanelHesabi(int Id, string KullaniciAdi, string Rol, DateTimeOffset Olusturma);

/// <summary>POST /api/panel/hesaplar gövdesi (sadece admin)</summary>
public record HesapEklemeIstegi(
    [Required, MinLength(3), MaxLength(50)] string KullaniciAdi,
    [Required, MinLength(6), MaxLength(100)] string Sifre,
    [Required] string Rol);

// ---------------------------------------------------------------------------
// Mesajlar sekmesi, kişi kartı, takip, ban
// ---------------------------------------------------------------------------

/// <summary>GET /api/mesajlar cevabındaki tek satır (panelin mesajlar sekmesi)</summary>
public record PanelMesaji(
    string Id,
    string? OlayId,
    string Tip,
    string GonderenId,
    string GonderenAd,
    string Icerik,
    double? Enlem,
    double? Boylam,
    int? Pil,
    DateTimeOffset Zaman,
    DateTimeOffset SunucuyaGelis,
    int Adim,
    string? Durum,
    string? IlgilenenOperator,
    bool Banli);

/// <summary>GET /api/kisiler/{gonderenId}: panelde gönderenin adına tıklayınca açılan kart</summary>
public record KisiKarti(
    string GonderenId,
    string Ad,
    double? Enlem,
    double? Boylam,
    DateTimeOffset? SonKonumZamani,
    int? Pil,
    DateTimeOffset? SonGorulme,
    string? IlgilenenOperator,
    int? IlgilenenOperatorId,
    DateTimeOffset? TakipBaslangic,
    bool Banli,
    DateTimeOffset? BanZamani,
    string? BanNedeni,
    string? Banlayan,
    List<PanelMesaji> Mesajlar);

/// <summary>GET /api/takipler: "İletişimdeki telefonlar" bölümündeki bir kişi</summary>
public record TakipOzeti(
    string GonderenId,
    string Ad,
    string OperatorAdi,
    int OperatorId,
    DateTimeOffset Baslangic,
    double? Enlem,
    double? Boylam,
    int? Pil,
    DateTimeOffset? SonZaman,
    bool Banli);

/// <summary>POST /api/kisiler/{gonderenId}/ban gövdesi (sadece admin)</summary>
public record BanIstegi([MaxLength(250)] string? Neden);
