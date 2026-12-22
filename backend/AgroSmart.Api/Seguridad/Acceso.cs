using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using Microsoft.IdentityModel.Tokens;
using Npgsql;

namespace AgroSmart.Api.Seguridad;

public record AccesoDto(string Correo, string Contrasena);
public sealed record UsuarioSesionDto(Guid Id, string NombreCompleto, string Correo);
public sealed record OrganizacionSesionDto(Guid Id, string Nombre, string[] Roles);
public sealed record SesionDto(string Token, DateTime Expira, UsuarioSesionDto Usuario,
    IReadOnlyList<OrganizacionSesionDto> Organizaciones);

public static class Acceso
{
    static byte[] Derivar(string texto, byte[] sal) =>
        Rfc2898DeriveBytes.Pbkdf2(texto, sal, 600000, HashAlgorithmName.SHA256, 32);

    public static async Task CrearAdministradorAsync(NpgsqlDataSource fuente)
    {
        var correo = Environment.GetEnvironmentVariable("ADMIN_CORREO")?.Trim().ToLowerInvariant();
        var clave = Environment.GetEnvironmentVariable("ADMIN_CLAVE");
        if (string.IsNullOrEmpty(correo) || clave is not { Length: >= 12 and <= 256 })
            throw new InvalidOperationException("Se requiere ADMIN_CORREO y ADMIN_CLAVE (12-256 caracteres).");
        var sal = RandomNumberGenerator.GetBytes(16);
        await using var cmd = fuente.CreateCommand("""
            WITH usuario AS (
                INSERT INTO usuarios(id,nombre_completo,correo) VALUES ($1,'Administrador',$2) RETURNING id
            ), credencial AS (
                INSERT INTO credenciales_locales(usuario_id,hash_contrasena,sal,parametros_kdf)
                SELECT id,$3,$4,'{"algoritmo":"PBKDF2-SHA256","iteraciones":600000}' FROM usuario
            ), miembro AS (
                INSERT INTO miembros_organizacion(organizacion_id,id,usuario_id)
                SELECT '00000000-0000-4000-8000-000000000001',$5,id FROM usuario RETURNING organizacion_id,id
            )
            INSERT INTO miembros_roles(organizacion_id,miembro_id,rol_id)
            SELECT organizacion_id,id,'00000000-0000-4000-8000-000000000201' FROM miembro
            """);
        cmd.Parameters.AddWithValue(Guid.NewGuid());
        cmd.Parameters.AddWithValue(correo);
        cmd.Parameters.AddWithValue(Derivar(clave, sal));
        cmd.Parameters.AddWithValue(sal);
        cmd.Parameters.AddWithValue(Guid.NewGuid());
        await cmd.ExecuteNonQueryAsync();
    }

    public static async Task<IResult> IniciarAsync(AccesoDto dto, NpgsqlDataSource fuente,
        SymmetricSecurityKey clave, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(dto.Correo) || dto.Correo.Trim().Length > 254 ||
            dto.Contrasena is not { Length: > 0 and <= 256 })
            return Results.Unauthorized();
        await using var cmd = fuente.CreateCommand("""
            SELECT u.id,c.hash_contrasena,c.sal,u.nombre_completo,u.correo
            FROM usuarios u JOIN credenciales_locales c ON c.usuario_id=u.id
            WHERE u.activo AND u.correo=$1
            """);
        cmd.Parameters.AddWithValue(dto.Correo.Trim().ToLowerInvariant());
        await using var lector = await cmd.ExecuteReaderAsync(ct);
        var existe = await lector.ReadAsync(ct);
        var hash = Derivar(dto.Contrasena, existe ? (byte[])lector[2] : new byte[16]);
        if (!existe || !CryptographicOperations.FixedTimeEquals(hash, (byte[])lector[1])) return Results.Unauthorized();
        var usuario = new UsuarioSesionDto(lector.GetGuid(0), lector.GetString(3), lector.GetString(4));
        await lector.CloseAsync();
        await using var membresias = fuente.CreateCommand("""
            SELECT o.id,o.nombre,COALESCE(array_agg(r.nombre ORDER BY r.nombre)
                FILTER (WHERE r.id IS NOT NULL),ARRAY[]::text[])
            FROM miembros_organizacion m
            JOIN organizaciones o ON o.id=m.organizacion_id
            LEFT JOIN miembros_roles mr ON mr.organizacion_id=m.organizacion_id AND mr.miembro_id=m.id
            LEFT JOIN roles r ON r.organizacion_id=mr.organizacion_id AND r.id=mr.rol_id
            WHERE m.usuario_id=$1 AND m.estado='activo'
            GROUP BY o.id,o.nombre
            ORDER BY o.nombre,o.id
            """);
        membresias.Parameters.AddWithValue(usuario.Id);
        await using var filas = await membresias.ExecuteReaderAsync(ct);
        var organizaciones = new List<OrganizacionSesionDto>();
        while (await filas.ReadAsync(ct))
            organizaciones.Add(new(filas.GetGuid(0), filas.GetString(1), filas.GetFieldValue<string[]>(2)));
        var expira = DateTime.UtcNow.AddMinutes(30);
        var jwt = new JwtSecurityToken("AgroSmart", "AgroSmart.App", [new Claim("sub", usuario.Id.ToString())],
            expires: expira, signingCredentials: new SigningCredentials(clave, SecurityAlgorithms.HmacSha256));
        return Results.Ok(new SesionDto(new JwtSecurityTokenHandler().WriteToken(jwt), expira, usuario, organizaciones));
    }
}
