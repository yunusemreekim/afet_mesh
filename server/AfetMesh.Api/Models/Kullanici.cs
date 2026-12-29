namespace AfetMesh.Api.Models;

/// <summary>
/// Uygulamanın kurulu olduğu bir telefon. Telefon ilk internet bulduğunda
/// POST /api/kullanicilar ile kendini kaydeder (varsa adı güncellenir).
///
/// Ban bilgisi de burada tutulur. Banlanan kişi hiç internete çıkmamış
/// olabilir; o durumda satır banlanırken oluşturulur (ad son mesajından).
/// </summary>
public class Kullanici
{
    /// <summary>Telefonun kalıcı kimliği (uygulamadaki cihaz_id, UUID) = mesajlardaki gonderenId</summary>
    public string Id { get; set; } = "";
    public string Ad { get; set; } = "";
    public DateTimeOffset IlkKayit { get; set; }
    public DateTimeOffset SonGorulme { get; set; }

    // --- Ban (sadece admin) ---

    /// <summary>Banlıysa sunucu bu kişinin normal MESAJ'larını (SOS ve GUVENDEYIM hariç) kaydetmez</summary>
    public bool Banli { get; set; }
    public DateTimeOffset? BanZamani { get; set; }
    public string? BanNedeni { get; set; }
    /// <summary>Banlayan panel hesabı (hesap silinirse null olur)</summary>
    public int? BanlayanId { get; set; }
}
