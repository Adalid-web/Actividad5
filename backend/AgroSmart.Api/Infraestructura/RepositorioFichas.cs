using Npgsql;

namespace AgroSmart.Api.Infraestructura;

public sealed record FichaProductorDto(Guid Id, string Nombre, string Comunidad, long ActualizadoMs, bool Eliminado);
public sealed record FichaCambioDto(long Cursor, FichaProductorDto Ficha);
public sealed record FichasEmpujeDto(IReadOnlyList<FichaProductorDto> Fichas);
public sealed record FichaReciboDto(FichaProductorDto Ficha, bool Aplicada);

public sealed class RepositorioFichas(NpgsqlDataSource fuente)
{
    public async Task<List<FichaReciboDto>> AplicarAsync(Guid org, IReadOnlyList<FichaProductorDto> fichas,
        CancellationToken ct)
    {
        await using var db = await fuente.OpenConnectionAsync(ct);
        await using var tx = await db.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(db, tx, org, ct);
        var recibos = new List<FichaReciboDto>(fichas.Count);
        foreach (var ficha in fichas)
        {
            await using var cmd = new NpgsqlCommand("""
                INSERT INTO fichas_productor(organizacion_id,id,nombre,comunidad,actualizado_ms,eliminado)
                VALUES ($1,$2,$3,$4,$5,$6)
                ON CONFLICT(organizacion_id,id) DO UPDATE SET
                    nombre=EXCLUDED.nombre, comunidad=EXCLUDED.comunidad,
                    actualizado_ms=EXCLUDED.actualizado_ms, eliminado=EXCLUDED.eliminado, cursor=DEFAULT
                WHERE EXCLUDED.actualizado_ms > fichas_productor.actualizado_ms
                RETURNING id,nombre,comunidad,actualizado_ms,eliminado
                """, db, tx);
            cmd.Parameters.AddWithValue(org);
            cmd.Parameters.AddWithValue(ficha.Id);
            cmd.Parameters.AddWithValue(ficha.Nombre.Trim());
            cmd.Parameters.AddWithValue(ficha.Comunidad.Trim());
            cmd.Parameters.AddWithValue(ficha.ActualizadoMs);
            cmd.Parameters.AddWithValue(ficha.Eliminado);
            await using (var reader = await cmd.ExecuteReaderAsync(ct))
            {
                if (await reader.ReadAsync(ct))
                {
                    recibos.Add(new(Leer(reader), true));
                    continue;
                }
            }
            await using var vigente = new NpgsqlCommand("""
                SELECT id,nombre,comunidad,actualizado_ms,eliminado FROM fichas_productor
                WHERE organizacion_id=$1 AND id=$2
                """, db, tx);
            vigente.Parameters.AddWithValue(org);
            vigente.Parameters.AddWithValue(ficha.Id);
            await using var fila = await vigente.ExecuteReaderAsync(ct);
            if (!await fila.ReadAsync(ct)) throw new InvalidOperationException("Falta la ficha vigente.");
            recibos.Add(new(Leer(fila), false));
        }
        await tx.CommitAsync(ct);
        return recibos;
    }

    public async Task<List<FichaCambioDto>> DescargarAsync(Guid org, long cursor, CancellationToken ct)
    {
        await using var db = await fuente.OpenConnectionAsync(ct);
        await using var cmd = new NpgsqlCommand("""
            SELECT id,nombre,comunidad,actualizado_ms,eliminado,cursor FROM fichas_productor
            WHERE organizacion_id=$1 AND cursor>$2 ORDER BY cursor LIMIT 100
            """, db);
        cmd.Parameters.AddWithValue(org);
        cmd.Parameters.AddWithValue(cursor);
        await using var filas = await cmd.ExecuteReaderAsync(ct);
        var cambios = new List<FichaCambioDto>();
        while (await filas.ReadAsync(ct)) cambios.Add(new(filas.GetInt64(5), Leer(filas)));
        return cambios;
    }

    static FichaProductorDto Leer(NpgsqlDataReader fila) =>
        new(fila.GetGuid(0), fila.GetString(1), fila.GetString(2), fila.GetInt64(3), fila.GetBoolean(4));
}
