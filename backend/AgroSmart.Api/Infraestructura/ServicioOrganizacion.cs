using System.Text.Json;
using AgroSmart.Api.Dominio;
using Npgsql;

namespace AgroSmart.Api.Infraestructura;

public sealed class ServicioOrganizacion(NpgsqlDataSource fuente)
{
    public async Task<IReadOnlyList<RolDto>> ListarRolesAsync(Guid organizacionId, CancellationToken ct)
    {
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var comando = new NpgsqlCommand(
            "SELECT id,codigo,nombre,descripcion FROM roles WHERE organizacion_id=$1 ORDER BY nombre LIMIT 100",
            conexion);
        comando.Parameters.AddWithValue(organizacionId);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        var filas = new List<RolDto>();
        while (await lector.ReadAsync(ct))
            filas.Add(new RolDto(lector.GetGuid(0), lector.GetString(1), lector.GetString(2),
                lector.IsDBNull(3) ? null : lector.GetString(3)));
        return filas;
    }

    public async Task<IReadOnlyList<PermisoDto>> ListarPermisosAsync(Guid organizacionId, CancellationToken ct)
    {
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var comando = new NpgsqlCommand(
            "SELECT id,codigo,nombre FROM permisos WHERE organizacion_id=$1 ORDER BY codigo LIMIT 200",
            conexion);
        comando.Parameters.AddWithValue(organizacionId);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        var filas = new List<PermisoDto>();
        while (await lector.ReadAsync(ct))
            filas.Add(new PermisoDto(lector.GetGuid(0), lector.GetString(1), lector.GetString(2)));
        return filas;
    }

    public async Task<IReadOnlyList<UnidadMedidaDto>> ListarUnidadesAsync(CancellationToken ct)
    {
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var comando = new NpgsqlCommand(
            "SELECT id,nombre,abreviatura FROM unidades_medida ORDER BY nombre LIMIT 100", conexion);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        var filas = new List<UnidadMedidaDto>();
        while (await lector.ReadAsync(ct))
            filas.Add(new UnidadMedidaDto(lector.GetGuid(0), lector.GetString(1), lector.GetString(2)));
        return filas;
    }

    public async Task<RolDto> CrearRolAsync(Guid organizacionId, CrearRolDto solicitud, Guid usuarioId,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(solicitud.Codigo) || solicitud.Codigo.Length > 64 ||
            string.IsNullOrWhiteSpace(solicitud.Nombre) || solicitud.Nombre.Length > 100 ||
            solicitud.Descripcion?.Length > 500)
            throw new ErrorApi("solicitud_invalida", "Los datos del rol no cumplen los límites.");
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        var rol = new RolDto(Guid.NewGuid(), solicitud.Codigo, solicitud.Nombre, solicitud.Descripcion);
        await using (var comando = new NpgsqlCommand(
            "INSERT INTO roles(organizacion_id,id,codigo,nombre,descripcion) VALUES($1,$2,$3,$4,$5)",
            conexion, transaccion))
        {
            comando.Parameters.AddWithValue(organizacionId);
            comando.Parameters.AddWithValue(rol.Id);
            comando.Parameters.AddWithValue(rol.Codigo);
            comando.Parameters.AddWithValue(rol.Nombre);
            comando.Parameters.AddWithValue((object?)rol.Descripcion ?? DBNull.Value);
            await comando.ExecuteNonQueryAsync(ct);
        }
        await RepositorioRecursos.RegistrarAuditoriaAsync(conexion, transaccion, organizacionId,
            usuarioId, "rol.creado", "roles", rol.Id, new { rol.Codigo }, ct);
        await transaccion.CommitAsync(ct);
        return rol;
    }

    public async Task ReemplazarPermisosAsync(Guid organizacionId, Guid rolId,
        IReadOnlyList<Guid> permisoIds, Guid usuarioId, CancellationToken ct)
    {
        if (permisoIds.Count > 200 || permisoIds.Any(x => x == Guid.Empty) ||
            permisoIds.Distinct().Count() != permisoIds.Count)
            throw new ErrorApi("solicitud_invalida", "La lista de permisos no es válida.");
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        await using (var borrar = new NpgsqlCommand(
            "DELETE FROM roles_permisos WHERE organizacion_id=$1 AND rol_id=$2", conexion, transaccion))
        {
            borrar.Parameters.AddWithValue(organizacionId);
            borrar.Parameters.AddWithValue(rolId);
            await borrar.ExecuteNonQueryAsync(ct);
        }
        foreach (var permisoId in permisoIds)
        {
            await using var insertar = new NpgsqlCommand(
                "INSERT INTO roles_permisos(organizacion_id,rol_id,permiso_id) VALUES($1,$2,$3)",
                conexion, transaccion);
            insertar.Parameters.AddWithValue(organizacionId);
            insertar.Parameters.AddWithValue(rolId);
            insertar.Parameters.AddWithValue(permisoId);
            await insertar.ExecuteNonQueryAsync(ct);
        }
        await RepositorioRecursos.RegistrarAuditoriaAsync(conexion, transaccion, organizacionId,
            usuarioId, "rol.permisos_reemplazados", "roles", rolId,
            new { cantidadPermisos = permisoIds.Count }, ct);
        await transaccion.CommitAsync(ct);
    }

    public async Task AsignarRolesAsync(Guid organizacionId, Guid miembroId,
        IReadOnlyList<Guid> rolIds, Guid usuarioId, CancellationToken ct)
    {
        if (rolIds.Count > 100 || rolIds.Any(x => x == Guid.Empty) || rolIds.Distinct().Count() != rolIds.Count)
            throw new ErrorApi("solicitud_invalida", "La lista de roles no es válida.");
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        await using (var borrar = new NpgsqlCommand(
            "DELETE FROM miembros_roles WHERE organizacion_id=$1 AND miembro_id=$2", conexion, transaccion))
        {
            borrar.Parameters.AddWithValue(organizacionId);
            borrar.Parameters.AddWithValue(miembroId);
            await borrar.ExecuteNonQueryAsync(ct);
        }
        foreach (var rolId in rolIds)
        {
            await using var insertar = new NpgsqlCommand(
                "INSERT INTO miembros_roles(organizacion_id,miembro_id,rol_id) VALUES($1,$2,$3)",
                conexion, transaccion);
            insertar.Parameters.AddWithValue(organizacionId);
            insertar.Parameters.AddWithValue(miembroId);
            insertar.Parameters.AddWithValue(rolId);
            await insertar.ExecuteNonQueryAsync(ct);
        }
        await RepositorioRecursos.RegistrarAuditoriaAsync(conexion, transaccion, organizacionId,
            usuarioId, "miembro.roles_reemplazados", "miembros_organizacion", miembroId,
            new { cantidadRoles = rolIds.Count }, ct);
        await transaccion.CommitAsync(ct);
    }

    public async Task<IReadOnlyList<EventoAuditoriaDto>> ListarAuditoriaAsync(Guid organizacionId,
        Guid? antesDeId, int limite, CancellationToken ct)
    {
        limite = Math.Clamp(limite, 1, 100);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var comando = new NpgsqlCommand("""
            SELECT e.id,e.usuario_id,e.tipo_evento,e.entidad,e.entidad_id,e.detalles_json::text,e.fecha_evento
            FROM eventos_auditoria e
            WHERE e.organizacion_id=$1
              AND ($2::uuid IS NULL OR (e.fecha_evento,e.id) <
                  (SELECT fecha_evento,id FROM eventos_auditoria WHERE organizacion_id=$1 AND id=$2))
            ORDER BY e.fecha_evento DESC,e.id DESC
            LIMIT $3
            """, conexion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.Add(new Npgsql.NpgsqlParameter
        {
            NpgsqlDbType = NpgsqlTypes.NpgsqlDbType.Uuid,
            Value = (object?)antesDeId ?? DBNull.Value
        });
        comando.Parameters.AddWithValue(limite);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        var filas = new List<EventoAuditoriaDto>();
        while (await lector.ReadAsync(ct))
        {
            using var json = JsonDocument.Parse(lector.GetString(5));
            filas.Add(new EventoAuditoriaDto(lector.GetGuid(0), lector.GetGuid(1), lector.GetString(2),
                lector.GetString(3), lector.IsDBNull(4) ? null : lector.GetGuid(4),
                json.RootElement.Clone(), lector.GetFieldValue<DateTimeOffset>(6)));
        }
        return filas;
    }
}
