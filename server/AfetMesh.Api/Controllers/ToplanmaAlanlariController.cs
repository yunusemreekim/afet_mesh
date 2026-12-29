using AfetMesh.Api.Data;
using AfetMesh.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace AfetMesh.Api.Controllers;

[ApiController]
[Route("api/toplanma-alanlari")]
public class ToplanmaAlanlariController(AfetMeshDbContext db) : ControllerBase
{
    /// <summary>Tüm toplanma alanları. Telefon bunu indirip internetsizken de kullanır.</summary>
    /// <remarks>AÇIK uç: telefonlar panele giriş yapmaz.</remarks>
    [AllowAnonymous]
    [HttpGet]
    public async Task<List<ToplanmaAlani>> Listele() =>
        await db.ToplanmaAlanlari.AsNoTracking().OrderBy(t => t.Id).ToListAsync();
}
