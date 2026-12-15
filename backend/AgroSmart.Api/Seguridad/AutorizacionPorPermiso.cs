using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Npgsql;

namespace AgroSmart.Api.Seguridad;

public sealed record RequisitoPermiso(string Codigo) : IAuthorizationRequirement;

public sealed class ManejadorPermiso(IHttpContextAccessor contextoHttp, NpgsqlDataSource fuente)
    : AuthorizationHandler<RequisitoPermiso>
{
    protected override async Task HandleRequirementAsync(AuthorizationHandlerContext contexto,
        RequisitoPermiso requisito)
    {
        var http = contextoHttp.HttpContext;
        if (http is null) return;
        var valorOrganizacion = http.Request.RouteValues["organizacionId"]?.ToString();
        var valorUsuario = contexto.User.FindFirstValue("sub") ??
                           contexto.User.FindFirstValue(ClaimTypes.NameIdentifier);
        if (!Guid.TryParse(valorOrganizacion, out var organizacionId) ||
            !Guid.TryParse(valorUsuario, out var usuarioId) ||
            organizacionId == Guid.Empty || usuarioId == Guid.Empty) return;

        await using var conexion = await fuente.OpenConnectionAsync(http.RequestAborted);
        await using var comando = new NpgsqlCommand("""
            SELECT EXISTS (
                SELECT 1
                FROM miembros_organizacion mo
                JOIN usuarios u ON u.id=mo.usuario_id
                JOIN miembros_roles mr
                  ON mr.organizacion_id=mo.organizacion_id AND mr.miembro_id=mo.id
                JOIN roles_permisos rp
                  ON rp.organizacion_id=mr.organizacion_id AND rp.rol_id=mr.rol_id
                JOIN permisos p
                  ON p.organizacion_id=rp.organizacion_id AND p.id=rp.permiso_id
                WHERE mo.organizacion_id=$1 AND mo.usuario_id=$2
                  AND mo.estado='activo' AND u.activo AND p.codigo=$3
            )
            """, conexion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(usuarioId);
        comando.Parameters.AddWithValue(requisito.Codigo);
        if (await comando.ExecuteScalarAsync(http.RequestAborted) is true)
            contexto.Succeed(requisito);
    }
}
