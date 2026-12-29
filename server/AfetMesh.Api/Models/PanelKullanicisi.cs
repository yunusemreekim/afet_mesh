namespace AfetMesh.Api.Models;

/// <summary>Panel rolleri. [Authorize(Roles = ...)] içinde de bu sabitler kullanılır.</summary>
public static class PanelRolleri
{
    /// <summary>Operatörün yaptıklarına ek olarak hesap ekler/siler, telefon kullanıcısı banlar.</summary>
    public const string Admin = "Admin";
    /// <summary>Haritayı ve mesajları görür, "Ulaşıldı" ve "İlgileniyorum" der.</summary>
    public const string Operator = "Operator";

    public static bool GecerliMi(string? rol) => rol is Admin or Operator;
}

/// <summary>
/// Web paneline giriş yapan kurtarma ekibi üyesi (telefon kullanıcısı DEĞİL).
/// Şifre düz metin saklanmaz: PasswordHasher ile tuzlu hash'i saklanır.
/// </summary>
public class PanelKullanicisi
{
    public int Id { get; set; }
    public string KullaniciAdi { get; set; } = "";
    public string SifreHash { get; set; } = "";
    public string Rol { get; set; } = PanelRolleri.Operator;
    public DateTimeOffset Olusturma { get; set; }
}
