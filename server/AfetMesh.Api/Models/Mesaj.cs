namespace AfetMesh.Api.Models;

/// <summary>Mesaj tipleri: telefondaki JSON'la birebir aynı metinler.</summary>
public static class MesajTipleri
{
    public const string Sos = "SOS";
    public const string Mesaj = "MESAJ";
    public const string Guvendeyim = "GUVENDEYIM";

    public static bool GecerliMi(string? tip) => tip is Sos or Mesaj or Guvendeyim;
}

/// <summary>SOS'un kurtarma durumu (sadece SOS satırlarında dolu).</summary>
public static class SosDurumlari
{
    public const string Bekliyor = "Bekliyor";
    public const string Ulasildi = "Ulasildi";

    public static bool GecerliMi(string? durum) => durum is Bekliyor or Ulasildi;
}

/// <summary>
/// Mesh ağından gelip bir telefon tarafından sunucuya yüklenen mesaj.
/// İlk 11 alan telefondaki JSON'un aynısı; son beşi sunucuda eklenir.
/// </summary>
public class Mesaj
{
    /// <summary>Mesajın UUID'si. Birincil anahtar: aynı mesaj iki kez kaydedilemez.</summary>
    public string Id { get; set; } = "";
    /// <summary>Aynı SOS olayının tüm tekrarlarında (ve GUVENDEYIM'inde) aynı</summary>
    public string? OlayId { get; set; }
    public string Tip { get; set; } = "";
    public string GonderenId { get; set; } = "";
    public string GonderenAd { get; set; } = "";
    public string Icerik { get; set; } = "";
    public double? Enlem { get; set; }
    public double? Boylam { get; set; }
    public int? Pil { get; set; }
    /// <summary>Mesajın telefonda YAZILDIĞI an</summary>
    public DateTimeOffset Zaman { get; set; }
    public int Ttl { get; set; }

    // --- Sunucu tarafı alanlar ---

    /// <summary>Yükleyen telefona kaç adımda (kaç telefon üzerinden) ulaşmıştı</summary>
    public int Adim { get; set; }
    /// <summary>Sunucuya ilk geldiği an</summary>
    public DateTimeOffset SunucuyaGelis { get; set; }
    /// <summary>Mesajı sunucuya İLK yükleyen telefon (yazan kişi olmayabilir!)</summary>
    public string? IletenCihazId { get; set; }
    /// <summary>Bekliyor / Ulasildi. Sadece SOS'ta dolu, diğerlerinde null.</summary>
    public string? Durum { get; set; }
    /// <summary>
    /// Durumun panelden en son değiştirildiği an (ör. "Ulaşıldı" denildiği an).
    /// Ulaşılan olaylar bu andan 30 dk sonra panelden kalkar (silinmez).
    /// </summary>
    public DateTimeOffset? DurumZamani { get; set; }
}
