using System.Security.Claims;
using System.Text;
using System.Threading.RateLimiting;
using AgroSmart.Api.Dominio;
using AgroSmart.Api.Infraestructura;
using AgroSmart.Api.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi;
using Npgsql;

var builder = WebApplication.CreateBuilder(args);
var cadena = builder.Configuration.GetConnectionString("AgroSmart")
    ?? throw new InvalidOperationException("Falta ConnectionStrings__AgroSmart");
if (args.Contains("--migrar"))
{
    await AplicadorMigraciones.AplicarAsync(cadena, Path.Combine(AppContext.BaseDirectory, "migrations"));
    return;
}
var fuente = NpgsqlDataSource.Create(cadena);
if (args.Contains("--crear-admin"))
{
    await Acceso.CrearAdministradorAsync(fuente);
    return;
}
var secreto = builder.Configuration["Jwt:Clave"];
if (secreto is null || secreto.Length < 32) throw new InvalidOperationException("Configure Jwt__Clave de al menos 32 caracteres.");
var clave = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(secreto));
var servicios = builder.Services;
servicios.AddSingleton(_ => fuente);
servicios.AddSingleton(clave);
servicios.AddSingleton<RepositorioRecursos>();
servicios.AddSingleton<ServicioOrganizacion>();
servicios.AddSingleton<ServicioSincronizacion>();
servicios.AddSingleton<CargaInicial>();
servicios.AddSingleton<Inventario>();
servicios.AddSingleton<RepositorioFichas>();
servicios.AddHttpClient<AsistenteIa>(http => http.Timeout = TimeSpan.FromSeconds(60))
    .ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
servicios.AddHttpContextAccessor();
servicios.AddSingleton<IAuthorizationHandler, ManejadorPermiso>();
servicios.AddAuthentication("Bearer").AddJwtBearer(o =>
{
    o.MapInboundClaims = false;
    o.TokenValidationParameters = new()
    {
        ValidIssuer = "AgroSmart", ValidAudience = "AgroSmart.App",
        IssuerSigningKey = clave, ValidateIssuerSigningKey = true,
        ValidateLifetime = true, ClockSkew = TimeSpan.FromSeconds(15),
        ValidAlgorithms = [SecurityAlgorithms.HmacSha256]
    };
});
servicios.AddAuthorization(o =>
{
    foreach (var permiso in CatalogoRecursos.Entidades.SelectMany(e =>
        new[] { "leer", "crear", "editar", "eliminar" }.Select(a => $"{RepositorioRecursos.Obtener(e).Tabla}.{a}"))
        .Concat(["roles.gestionar","auditoria.leer","inventario.leer","inventario.escribir","sincronizacion.usar","diagnosticos.simular"]))
        o.AddPolicy(permiso, p => p.RequireAuthenticatedUser().AddRequirements(new RequisitoPermiso(permiso)));
});
servicios.AddRateLimiter(o =>
{
    o.RejectionStatusCode = 429;
    o.AddPolicy("ia", ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.User.FindFirstValue("sub") ?? "anonimo",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 8, Window = TimeSpan.FromMinutes(1) }));
    o.AddPolicy("acceso", ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.Connection.RemoteIpAddress?.ToString() ?? "local",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 10, Window = TimeSpan.FromMinutes(1) }));
});
servicios.AddOpenApi(opciones =>
{
    opciones.AddDocumentTransformer((documento, _, _) =>
    {
        documento.Components ??= new OpenApiComponents();
        documento.Components.SecuritySchemes ??= new Dictionary<string, IOpenApiSecurityScheme>();
        documento.Components.SecuritySchemes["Bearer"] =
            new OpenApiSecurityScheme { Type = SecuritySchemeType.Http, Scheme = "bearer", BearerFormat = "JWT" };
        return Task.CompletedTask;
    });
    opciones.AddOperationTransformer((operacion, contexto, _) =>
    {
        if (contexto.Description.ActionDescriptor.EndpointMetadata.OfType<IAuthorizeData>().Any())
            operacion.Security = [new OpenApiSecurityRequirement
            {
                [new OpenApiSecuritySchemeReference("Bearer", contexto.Document)] = []
            }];
        return Task.CompletedTask;
    });
});
var app = builder.Build();
if (!app.Environment.IsDevelopment())
{
    app.UseHsts();
}
app.Use(async (ctx, siguiente) =>
{
    var headers = ctx.Response.Headers;
    headers["X-Content-Type-Options"] = "nosniff";
    headers["X-Frame-Options"] = "DENY";
    headers["Referrer-Policy"] = "no-referrer";
    headers["Permissions-Policy"] = "camera=(), microphone=(), geolocation=()";
    headers["Cache-Control"] = "no-store";
    if (!ctx.Request.Path.StartsWithSegments("/swagger"))
        headers["Content-Security-Policy"] = "default-src 'none'; frame-ancestors 'none'";
    try { await siguiente(); }
    catch (ErrorApi e)
    {
        ctx.Response.StatusCode = e.Codigo switch {
            "no_encontrado" or "organizacion_no_encontrada" => 404,
            "recurso_en_uso" or "id_operacion_reutilizado" or "saldo_insuficiente" => 409, _ => 400 };
        await ctx.Response.WriteAsJsonAsync(new { e.Codigo, mensaje = e.Message });
    }
    catch (ConflictoVersionException e)
    {
        ctx.Response.StatusCode = 409;
        await ctx.Response.WriteAsJsonAsync(new { e.VersionServidor, e.PayloadServidor });
    }
    catch (PostgresException e) when (e.SqlState.StartsWith("23") || e.SqlState.StartsWith("22"))
    {
        ctx.Response.StatusCode = 409;
        await ctx.Response.WriteAsJsonAsync(new { codigo = "restriccion_de_datos" });
    }
    catch (Exception) when (!ctx.Response.HasStarted)
    {
        ctx.Response.StatusCode = 500;
        await ctx.Response.WriteAsJsonAsync(new { codigo = "error_interno", mensaje = "No se pudo procesar la solicitud." });
    }
});
app.UseAuthentication();
app.UseRateLimiter();
app.UseAuthorization();
app.MapOpenApi();
if (app.Configuration.GetValue<bool>("Laboratorio:Swagger"))
    app.UseSwaggerUI(opciones => opciones.SwaggerEndpoint("/openapi/v1.json", "AgroSmart API"));
app.MapPost("/api/acceso", Acceso.IniciarAsync)
    .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(4096))
    .RequireRateLimiting("acceso");
var api = app.MapGroup("/api/organizaciones/{organizacionId:guid}").RequireAuthorization();
var fichas = api.MapGroup("/fichas-productor")
    .RequireAuthorization("sincronizacion.usar", "productores.leer");
fichas.MapGet("/pull", async Task<IResult> (Guid organizacionId, long? cursor,
    RepositorioFichas repositorio, CancellationToken ct) =>
    cursor is < 0 ? Results.BadRequest() :
        Results.Ok(await repositorio.DescargarAsync(organizacionId, cursor ?? 0, ct)));
fichas.MapPost("/push", async Task<IResult> (Guid organizacionId, FichasEmpujeDto dto,
    RepositorioFichas repositorio, CancellationToken ct) =>
{
    var maximoMs = DateTimeOffset.UtcNow.AddMinutes(5).ToUnixTimeMilliseconds();
    if (dto.Fichas is not { Count: > 0 and <= 100 } ||
        dto.Fichas.Any(f => f is null || f.Id == Guid.Empty || f.ActualizadoMs <= 0 ||
          f.ActualizadoMs > maximoMs || f.Nombre?.Trim().Length is not (>= 1 and <= 120) ||
          f.Comunidad?.Trim().Length is not (>= 1 and <= 120)) ||
        dto.Fichas.Select(f => f.Id).Distinct().Count() != dto.Fichas.Count)
        return Results.BadRequest(new { mensaje = "Lote de fichas inválido." });
    return Results.Ok(await repositorio.AplicarAsync(organizacionId, dto.Fichas, ct));
}).RequireAuthorization("productores.crear", "productores.editar", "productores.eliminar");
static Guid Usuario(ClaimsPrincipal u) => Guid.Parse(u.FindFirstValue("sub")!);
foreach (var entidad in CatalogoRecursos.Entidades)
{
    var tabla = RepositorioRecursos.Obtener(entidad).Tabla;
    var ruta = api.MapGroup("/" + tabla).WithTags(tabla);
    ruta.MapGet("", (Guid organizacionId, Guid? despuesDe, int? limite, RepositorioRecursos r, CancellationToken ct) =>
        r.ListarAsync(organizacionId, entidad, despuesDe, limite ?? 50, ct)).RequireAuthorization(tabla + ".leer");
    ruta.MapGet("/{id:guid}", (Guid organizacionId, Guid id, RepositorioRecursos r, CancellationToken ct) =>
        r.ObtenerAsync(organizacionId, entidad, id, ct)).RequireAuthorization(tabla + ".leer");
    ruta.MapPost("", (Guid organizacionId, CrearRecursoDto dto, ClaimsPrincipal u, RepositorioRecursos r, CancellationToken ct) =>
        r.CrearAsync(organizacionId, entidad, dto.Id, dto.Datos, Usuario(u), ct)).RequireAuthorization(tabla + ".crear");
    ruta.MapPut("/{id:guid}", (Guid organizacionId, Guid id, EdicionRecursoDto dto, ClaimsPrincipal u, RepositorioRecursos r, CancellationToken ct) =>
        r.ActualizarAsync(organizacionId, entidad, id, dto, Usuario(u), ct)).RequireAuthorization(tabla + ".editar");
    ruta.MapDelete("/{id:guid}", (Guid organizacionId, Guid id, long versionBase, ClaimsPrincipal u, RepositorioRecursos r, CancellationToken ct) =>
        r.EliminarAsync(organizacionId, entidad, id, versionBase, Usuario(u), ct)).RequireAuthorization(tabla + ".eliminar");
}
var gestion = api.MapGroup("").RequireAuthorization("roles.gestionar");
gestion.MapGet("/roles", (Guid organizacionId, ServicioOrganizacion s, CancellationToken ct) => s.ListarRolesAsync(organizacionId, ct));
gestion.MapGet("/permisos", (Guid organizacionId, ServicioOrganizacion s, CancellationToken ct) => s.ListarPermisosAsync(organizacionId, ct));
gestion.MapPost("/roles", (Guid organizacionId, CrearRolDto dto, ClaimsPrincipal u, ServicioOrganizacion s, CancellationToken ct) =>
    s.CrearRolAsync(organizacionId, dto, Usuario(u), ct));
gestion.MapPut("/roles/{id:guid}/permisos", (Guid organizacionId, Guid id, ReemplazarPermisosRolDto dto, ClaimsPrincipal u, ServicioOrganizacion s, CancellationToken ct) =>
    s.ReemplazarPermisosAsync(organizacionId, id, dto.PermisoIds, Usuario(u), ct));
gestion.MapPut("/miembros/{id:guid}/roles", (Guid organizacionId, Guid id, AsignarRolesMiembroDto dto, ClaimsPrincipal u, ServicioOrganizacion s, CancellationToken ct) =>
    s.AsignarRolesAsync(organizacionId, id, dto.RolIds, Usuario(u), ct));
api.MapGet("/unidades_medida", (ServicioOrganizacion s, CancellationToken ct) => s.ListarUnidadesAsync(ct)).RequireAuthorization("inventario.leer");
api.MapGet("/eventos_auditoria", (Guid organizacionId, Guid? antesDeId, int? limite, ServicioOrganizacion s, CancellationToken ct) =>
    s.ListarAuditoriaAsync(organizacionId, antesDeId, limite ?? 50, ct)).RequireAuthorization("auditoria.leer");
var sync = api.MapGroup("/sincronizacion").RequireAuthorization("sincronizacion.usar");
sync.MapPost("/push", async Task<IResult> (Guid organizacionId, SolicitudEmpujeDto dto, ClaimsPrincipal u,
    IAuthorizationService permisos, ServicioSincronizacion s, CancellationToken ct) =>
{
    if (dto.Operaciones is not { Count: > 0 and <= ValidadorOperacion.MaximoOperaciones }) return Results.BadRequest();
    foreach (var op in dto.Operaciones)
    {
        if (op?.Entidad is null) return Results.BadRequest();
        ValidadorOperacion.Validar(organizacionId, op);
        if (op.Entidad == "movimientosInventario")
        {
            if (!(await permisos.AuthorizeAsync(u, "inventario.escribir")).Succeeded ||
                !(await permisos.AuthorizeAsync(u, "inventario.leer")).Succeeded) return Results.Forbid();
            continue;
        }
        var tabla = RepositorioRecursos.Obtener(op.Entidad).Tabla;
        var accion = op.TipoOperacion == "actualizar" ? "editar" : op.TipoOperacion;
        if (!(await permisos.AuthorizeAsync(u, tabla + "." + accion)).Succeeded ||
            !(await permisos.AuthorizeAsync(u, tabla + ".leer")).Succeeded) return Results.Forbid();
    }
    var resultados = new List<ResultadoEmpuje>();
    foreach (var op in dto.Operaciones)
        resultados.Add(await s.AplicarAsync(organizacionId, Usuario(u), dto.ClienteId, op, ct));
    return Results.Ok(resultados);
});
var pull = sync.MapGet("/pull", (Guid organizacionId, Guid clienteId, long? cursor, int? limite, ServicioSincronizacion s, CancellationToken ct) =>
    s.DescargarAsync(organizacionId, clienteId, cursor ?? 0, limite ?? 50, ct));
var inicial = sync.MapGet("/inicial", (Guid organizacionId, CargaInicial carga, CancellationToken ct) =>
    carga.LeerAsync(organizacionId, ct));
foreach (var entidad in CatalogoRecursos.Entidades)
{
    pull.RequireAuthorization(RepositorioRecursos.Obtener(entidad).Tabla + ".leer");
    inicial.RequireAuthorization(RepositorioRecursos.Obtener(entidad).Tabla + ".leer");
}
pull.RequireAuthorization("inventario.leer");
inicial.RequireAuthorization("inventario.leer");
api.MapPost("/movimientos_inventario", (Guid organizacionId, MovimientoCrearDto dto, ClaimsPrincipal u, Inventario i, CancellationToken ct) =>
    i.RegistrarAsync(organizacionId, Usuario(u), dto, null, dto.Motivo, ct)).RequireAuthorization("inventario.escribir");
api.MapPost("/movimientos_inventario/{id:guid}/revertir", (Guid organizacionId, Guid id, ReversionMovimientoDto dto, ClaimsPrincipal u, Inventario i, CancellationToken ct) =>
    i.RegistrarAsync(organizacionId, Usuario(u), null, id, dto.Motivo, ct)).RequireAuthorization("inventario.escribir");
api.MapGet("/movimientos_inventario", (Guid organizacionId, Inventario i, CancellationToken ct) =>
    i.ListarAsync(organizacionId, false, ct)).RequireAuthorization("inventario.leer");
api.MapGet("/ia/alertas-inventario", (Guid organizacionId, Inventario i, CancellationToken ct) =>
    i.ListarAsync(organizacionId, true, ct)).RequireAuthorization("inventario.leer");
api.MapGet("/ia/recomendaciones", (string cultivo) => new { cultivo, simulado = true,
    recomendaciones = new[] { cultivo.Trim().ToLowerInvariant() switch {
        "maíz" => "Revisar la uniformidad de emergencia.", "vid" => "Inspeccionar la ventilación del follaje.",
        _ => "Registrar la fase de crecimiento." }, "Comprobar la humedad del suelo antes del riego." } })
    .RequireAuthorization("diagnosticos.simular");
api.MapPost("/ia/diagnostico-imagen", (DiagnosticoSimuladoDto dto) =>
    new DiagnosticoSimuladoRespuestaDto("simulado", $"Muestra de {dto.Cultivo}: {dto.CategoriaSintomas}. Revisar con un técnico.",
        "demostracion", false, Guid.NewGuid().ToString())).RequireAuthorization("diagnosticos.simular");
api.MapPost("/ia/analizar", ([Microsoft.AspNetCore.Mvc.FromForm] string consulta,
    [Microsoft.AspNetCore.Mvc.FromForm] IFormFile? imagen,
    [Microsoft.AspNetCore.Mvc.FromForm] string? analisisLocal,
    AsistenteIa asistente, CancellationToken ct) =>
    asistente.AnalizarAsync(consulta, imagen, ct, analisisLocal))
    .WithMetadata(new Microsoft.AspNetCore.Mvc.RequestSizeLimitAttribute(AsistenteIa.LimiteImagen + 65536))
    .DisableAntiforgery().RequireAuthorization("diagnosticos.simular").RequireRateLimiting("ia");
app.Run();
