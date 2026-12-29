using AfetMesh.Api.Data;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Controllers;

[ApiController]
[Route("api/banlilar")]
public class BanlilarController(AfetMeshDbContext db) : ControllerBase
{
    /// <summary>
    /// Banlı gonderenId listesi, ör. ["uuid-1","uuid-2"]. AÇIK uç: telefonlar
    /// giriş yapmaz; her senkronda bunu indirip internetsizken de kullanır
    /// (banlının normal mesajlarını mesh'te iletmez; SOS ve GUVENDEYIM geçer).
    /// Sadece kimlikler döner; ad ve ban nedeni panel dışına verilmez.
    /// </summary>
    [AllowAnonymous]
    [HttpGet]
    public async Task<List<string>> Listele() =>
        await db.Kullanicilar.AsNoTracking()
            .Where(k => k.Banli)
            .OrderBy(k => k.Id)
            .Select(k => k.Id)
            .ToListAsync();
}
