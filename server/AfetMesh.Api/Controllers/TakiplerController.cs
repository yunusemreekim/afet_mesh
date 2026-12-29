using AfetMesh.Api.Dtos;
using AfetMesh.Api.Services;
using Microsoft.AspNetCore.Mvc;

namespace AfetMesh.Api.Controllers;

[ApiController]
[Route("api/takipler")]
public class TakiplerController(KisiServisi kisiler) : ControllerBase
{
    /// <summary>"İletişimdeki telefonlar": operatörlerin üstlendiği kişiler (panel girişi ister).</summary>
    [HttpGet]
    public async Task<List<TakipOzeti>> Listele() => await kisiler.TakipleriGetirAsync();
}
