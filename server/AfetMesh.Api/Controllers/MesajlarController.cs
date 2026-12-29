using AfetMesh.Api.Dtos;
using AfetMesh.Api.Models;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace AfetMesh.Api.Controllers;

[ApiController]
[Route("api/mesajlar")]
public class MesajlarController(MesajKayitServisi servis, KisiServisi kisiler) : ControllerBase
{
    /// <summary>
    /// Telefonun senkronize edilmemiş tüm mesajlarını (kendi yazdıkları ve
    /// mesh'ten aldıkları) toplu kaydeder. Idempotent: var olan id atlanır.
    /// AÇIK uç: telefonlar giriş yapmaz.
    /// </summary>
    /// <returns>Kaç yeni, kaç tekrar, kaç geçersiz, kaç engellenmiş (banlı) mesaj olduğu</returns>
    [AllowAnonymous]
    [HttpPost("toplu")]
    public async Task<TopluYuklemeSonucu> TopluYukle(TopluYuklemeIstegi istek) =>
        await servis.TopluKaydetAsync(istek, DateTimeOffset.UtcNow);

    /// <summary>Panelin mesajlar sekmesi (giriş ister).</summary>
    /// <param name="tip">Boş: hepsi · MESAJ · SOS · GUVENDEYIM</param>
    /// <param name="gonderenId">Sadece bu kişinin mesajları</param>
    /// <param name="gecmis">true: 30 dk'yı geçip gizlenenler de gelsin</param>
    [HttpGet]
    public async Task<ActionResult<List<PanelMesaji>>> Listele(
        [FromQuery] string? tip, [FromQuery] string? gonderenId, [FromQuery] bool gecmis = false)
    {
        if (!string.IsNullOrEmpty(tip) && !MesajTipleri.GecerliMi(tip))
            return BadRequest("tip 'MESAJ', 'SOS' ya da 'GUVENDEYIM' olmalı");
        return await kisiler.MesajlariGetirAsync(tip, gonderenId, gecmis, DateTimeOffset.UtcNow);
    }
}
