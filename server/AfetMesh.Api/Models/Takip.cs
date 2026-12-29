namespace AfetMesh.Api.Models;

/// <summary>
/// "İlgileniyorum": bir operatör bir kişiyi (gonderenId) üstlendi.
/// Kişi başına en fazla bir takip olur (GonderenId birincil anahtar).
/// Takip edilen kişi panelde "İletişimdeki telefonlar" bölümünde görünür
/// ve hiçbir zaman otomatik gizlenmez.
/// </summary>
public class Takip
{
    public string GonderenId { get; set; } = "";
    public int PanelKullaniciId { get; set; }
    public PanelKullanicisi? PanelKullanicisi { get; set; }
    public DateTimeOffset Baslangic { get; set; }
}
