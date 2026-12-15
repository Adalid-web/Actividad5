using System.Net.Http.Headers;
using System.Text.Json;

namespace AgroSmart.Api.Infraestructura;

public sealed class AsistenteIa(HttpClient http, IConfiguration config)
{
    public const int LimiteImagen = 5 * 1024 * 1024;

    public async Task<IResult> AnalizarAsync(string consulta, IFormFile? imagen, CancellationToken ct)
    {
        if (consulta.Trim().Length is < 3 or > 2000)
            return Results.BadRequest(new { mensaje = "La consulta debe tener entre 3 y 2000 caracteres." });
        var clave = config["Ia:Clave"];
        var modelo = config["Ia:Modelo"];
        if (string.IsNullOrWhiteSpace(clave) || string.IsNullOrWhiteSpace(modelo))
            return Results.Problem("La inferencia requiere configuración del servidor.", statusCode: 503);
        var partes = new List<object> { new { type = "input_text", text = consulta } };
        if (imagen is not null)
        {
            if (imagen.Length is <= 0 or > LimiteImagen)
                return Results.BadRequest(new { mensaje = "La imagen debe pesar hasta 5 MiB." });
            using var bytes = new MemoryStream();
            await imagen.CopyToAsync(bytes, ct);
            var contenido = bytes.ToArray();
            string? mime = contenido switch
            {
                [255, 216, 255, ..] => "image/jpeg",
                [137, 80, 78, 71, 13, 10, 26, 10, ..] => "image/png",
                _ => null
            };
            if (mime is null) return Results.BadRequest(new { mensaje = "Adjunta una imagen JPEG o PNG." });
            partes.Add(new { type = "input_image", image_url = $"data:{mime};base64,{Convert.ToBase64String(contenido)}" });
        }
        using var solicitud = new HttpRequestMessage(HttpMethod.Post, config["Ia:Url"] ?? "https://api.openai.com/v1/responses")
        {
            Content = JsonContent.Create(new
            {
                model = modelo,
                store = false,
                max_output_tokens = 1200,
                instructions = "Eres un asistente agrícola. Responde en español. Si hay una foto, describe lo visible, ofrece hipótesis y qué observaciones permitirían diferenciarlas. Evita afirmar un diagnóstico definitivo con evidencia insuficiente. Limita la respuesta a temas agrícolas.",
                input = new[] { new { role = "user", content = partes } }
            })
        };
        solicitud.Headers.Authorization = new AuthenticationHeaderValue("Bearer", clave);
        try
        {
            await solicitud.Content!.LoadIntoBufferAsync(ct);
            using var respuesta = await http.SendAsync(solicitud, ct);
            if (!respuesta.IsSuccessStatusCode) return NoDisponible();
            using var documento = JsonDocument.Parse(await respuesta.Content.ReadAsStringAsync(ct));
            var texto = string.Join("\n", documento.RootElement.GetProperty("output").EnumerateArray()
                .Where(x => x.TryGetProperty("content", out _)).SelectMany(x => x.GetProperty("content").EnumerateArray())
                .Where(x => x.GetProperty("type").GetString() == "output_text")
                .Select(x => x.GetProperty("text").GetString()));
            return string.IsNullOrWhiteSpace(texto) ? NoDisponible() : Results.Ok(new { respuesta = texto, modelo });
        }
        catch (Exception e) when (e is HttpRequestException or JsonException or KeyNotFoundException or InvalidOperationException ||
                                  e is OperationCanceledException && !ct.IsCancellationRequested)
        {
            return NoDisponible();
        }
    }

    static IResult NoDisponible() => Results.Problem("El proveedor de IA no devolvió una respuesta disponible.", statusCode: 502);
}
