using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace AfetMesh.Api.Controllers;

/// <summary>SOS olayları. Panel girişi ister (Program.cs'teki varsayılan kural).</summary>
[ApiController]
[Route("api/sos")]
public class SosController(SosServisi servis) : ControllerBase
{
    /// <summary>SOS olayları (her olay tek satır, en güncel konumla).</summary>
    /// <param name="durum">Boş: hepsi · Bekliyor · Ulasildi</param>
    /// <param name="gecmis">true: kapanalı 30 dk'yı geçip gizlenen olaylar da gelsin</param>
    [HttpGet]
    public async Task<ActionResult<List<SosOlayi>>> Listele([FromQuery] string? durum, [FromQuery] bool gecmis = false)
    {
        if (durum != null && !SosDurumlari.GecerliMi(durum))
            return BadRequest($"durum 'Bekliyor' ya da 'Ulasildi' olmalı (gelen: {durum})");
        return await servis.OlaylariGetirAsync(durum, DateTimeOffset.UtcNow, gecmis);
    }

    /// <summary>Kurtarma ekibi kişiye ulaştı (ya da geri al: Bekliyor).</summary>
    [HttpPut("{olayId}/durum")]
    public async Task<IActionResult> DurumGuncelle(string olayId, DurumIstegi istek)
    {
        if (!SosDurumlari.GecerliMi(istek.Durum))
            return BadRequest("durum 'Bekliyor' ya da 'Ulasildi' olmalı");
        return await servis.DurumGuncelleAsync(olayId, istek.Durum, DateTimeOffset.UtcNow) ? NoContent() : NotFound();
    }
}
