namespace AfetMesh.Api.Models;

/// <summary>Afet sonrası toplanma alanı. Telefonlar listeyi indirip saklar.</summary>
public class ToplanmaAlani
{
    public int Id { get; set; }
    public string Ad { get; set; } = "";
    public double Enlem { get; set; }
    public double Boylam { get; set; }
    public string? Aciklama { get; set; }
}
