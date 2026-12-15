using System.Data;
using AgroSmart.Api.Dominio;
using Npgsql;

namespace AgroSmart.Api.Infraestructura;

public sealed record UsuarioOrganizacionDto(Guid Id, string NombreCompleto, string Correo, bool Activo);

public sealed record CargaInicialDto(long Cursor, IReadOnlyList<UnidadMedidaDto> Unidades,
    IReadOnlyList<UsuarioOrganizacionDto> Usuarios,
    IReadOnlyDictionary<string, IReadOnlyList<RecursoDto>> Recursos, IReadOnlyList<MovimientoDto> Movimientos);

public sealed class CargaInicial(NpgsqlDataSource fuente)
{
    public async Task<CargaInicialDto> LeerAsync(Guid organizacionId, CancellationToken ct)
    {
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(IsolationLevel.RepeatableRead, ct);
        await using var consultaCursor = new NpgsqlCommand(
            "SELECT cursor_sincronizacion FROM organizaciones WHERE id=$1", conexion, transaccion);
        consultaCursor.Parameters.AddWithValue(organizacionId);
        if (await consultaCursor.ExecuteScalarAsync(ct) is not long cursor)
            throw new ErrorApi("organizacion_no_encontrada", "La organización no existe.");

        async Task<IReadOnlyList<T>> LeerFilasAsync<T>(
            string sql, Func<NpgsqlDataReader,T> leer, bool filtrarOrganizacion = true)
        {
            await using var comando = new NpgsqlCommand(sql, conexion, transaccion);
            if (filtrarOrganizacion) comando.Parameters.AddWithValue(organizacionId);
            await using var filas = await comando.ExecuteReaderAsync(ct);
            var resultados = new List<T>();
            while (await filas.ReadAsync(ct)) resultados.Add(leer(filas));
            return resultados;
        }

        var unidades = await LeerFilasAsync(
            "SELECT id,nombre,abreviatura FROM unidades_medida ORDER BY id",
            f => new UnidadMedidaDto(f.GetGuid(0),f.GetString(1),f.GetString(2)), false);
        var usuarios = await LeerFilasAsync("""
            SELECT u.id,u.nombre_completo,u.correo,u.activo AND m.estado='activo'
            FROM miembros_organizacion m JOIN usuarios u ON u.id=m.usuario_id
            WHERE m.organizacion_id=$1
            ORDER BY u.id
            """, f => new UsuarioOrganizacionDto(f.GetGuid(0),f.GetString(1),f.GetString(2),f.GetBoolean(3)));
        var recursos = new Dictionary<string, IReadOnlyList<RecursoDto>>(StringComparer.Ordinal);
        foreach (var entidad in CatalogoRecursos.Entidades)
        {
            var definicion = RepositorioRecursos.Obtener(entidad);
            recursos[entidad] = await LeerFilasAsync(
                $"SELECT {RepositorioRecursos.Columnas(definicion)} FROM {definicion.Tabla} WHERE organizacion_id=$1 ORDER BY id",
                f => RepositorioRecursos.LeerDto(f, definicion));
        }
        var movimientos = await LeerFilasAsync("""
            SELECT id,insumo_id,tipo_movimiento,cantidad,movimiento_revertido_id,usuario_id,motivo,fecha_evento
            FROM movimientos_inventario WHERE organizacion_id=$1
            ORDER BY movimiento_revertido_id IS NOT NULL,fecha_evento,id
            """, f => new MovimientoDto(f.GetGuid(0),f.GetGuid(1),f.GetString(2),f.GetDecimal(3),
                f.IsDBNull(4) ? null : f.GetGuid(4),f.GetGuid(5),f.IsDBNull(6) ? null : f.GetString(6),
                f.GetFieldValue<DateTimeOffset>(7)));
        await transaccion.CommitAsync(ct);
        return new(cursor, unidades, usuarios, recursos, movimientos);
    }
}
