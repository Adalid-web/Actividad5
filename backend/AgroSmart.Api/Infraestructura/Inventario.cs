using AgroSmart.Api.Dominio;
using Npgsql;
using NpgsqlTypes;

namespace AgroSmart.Api.Infraestructura;

public sealed class Inventario(NpgsqlDataSource fuente)
{
    public async Task<IReadOnlyList<string>> LeerJsonAsync(Guid org, bool alertas, CancellationToken ct)
    {
        await using var cmd = fuente.CreateCommand(alertas ? """
            SELECT row_to_json(a)::text FROM (
                SELECT i.id,i.nombre,i.stock_actual,i.stock_minimo,u.abreviatura
                FROM insumos_agricolas i JOIN unidades_medida u ON u.id=i.unidad_medida_id
                WHERE i.organizacion_id=$1 AND NOT i.eliminado AND i.stock_actual<=i.stock_minimo
                ORDER BY i.nombre
            ) a
            """ : """
            SELECT row_to_json(m)::text FROM movimientos_inventario m WHERE organizacion_id=$1
            ORDER BY fecha_evento DESC LIMIT 100
            """);
        cmd.Parameters.AddWithValue(org);
        await using var lector = await cmd.ExecuteReaderAsync(ct);
        var filas = new List<string>();
        while (await lector.ReadAsync(ct)) filas.Add(lector.GetString(0));
        return filas;
    }

    public async Task<IResult> ListarAsync(Guid org, bool alertas, CancellationToken ct) =>
        Results.Content("[" + string.Join(",", await LeerJsonAsync(org, alertas, ct)) + "]", "application/json");

    public async Task<MovimientoDto> RegistrarAsync(Guid org, Guid usuario, MovimientoCrearDto? dto,
        Guid? original, string? motivo, CancellationToken ct)
    {
        await using var db = await fuente.OpenConnectionAsync(ct);
        await using var tx = await db.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(db, tx, org, ct);
        var resultado = await AplicarAsync(db, tx, org, usuario, dto, original, motivo, Guid.NewGuid(), ct);
        await tx.CommitAsync(ct);
        return resultado.Movimiento;
    }

    internal static async Task<(MovimientoDto Movimiento, RecursoDto Recurso)> AplicarAsync(
        NpgsqlConnection db, NpgsqlTransaction tx, Guid org, Guid usuario, MovimientoCrearDto? dto,
        Guid? original, string? motivo, Guid id, CancellationToken ct, Guid? cliente = null,
        Guid? operacion = null, byte[]? huella = null)
    {
        if (original is Guid anterior)
        {
            await using var buscar = new NpgsqlCommand("""
                SELECT insumo_id,tipo_movimiento,cantidad FROM movimientos_inventario
                WHERE organizacion_id=$1 AND id=$2 AND movimiento_revertido_id IS NULL
                """, db, tx);
            buscar.Parameters.AddWithValue(org);
            buscar.Parameters.AddWithValue(anterior);
            await using var fila = await buscar.ExecuteReaderAsync(ct);
            if (!await fila.ReadAsync(ct)) throw new ErrorApi("no_encontrado","Movimiento original inexistente.");
            dto = new(fila.GetGuid(0), fila.GetString(1) is "entrada" or "ajuste_positivo" ?
                "reversion_entrada" : "reversion_salida", fila.GetDecimal(2), motivo);
        }
        if (dto is null || dto.Cantidad <= 0 || decimal.Round(dto.Cantidad,3) != dto.Cantidad ||
            (original is null && dto.TipoMovimiento is not ("entrada" or "salida" or "ajuste_positivo" or "ajuste_negativo")))
            throw new ErrorApi("movimiento_invalido","Revise el tipo y la cantidad.");
        var suma = dto.TipoMovimiento is "entrada" or "ajuste_positivo" or "reversion_salida";
        await using var actualizar = new NpgsqlCommand("""
            UPDATE insumos_agricolas SET stock_actual=stock_actual+$3,version=version+1,
                fecha_actualizacion=now(),estado_sincronizacion='sincronizado'
            WHERE organizacion_id=$1 AND id=$2 AND NOT eliminado AND stock_actual+$3>=0
            RETURNING stock_actual,version
            """, db, tx);
        actualizar.Parameters.AddWithValue(org);
        actualizar.Parameters.AddWithValue(dto.InsumoId);
        actualizar.Parameters.AddWithValue(suma ? dto.Cantidad : -dto.Cantidad);
        decimal saldo;
        long versionInsumo;
        await using (var fila = await actualizar.ExecuteReaderAsync(ct))
        {
            if (!await fila.ReadAsync(ct))
                throw new ErrorApi("saldo_insuficiente","Insumo inexistente o saldo insuficiente.");
            saldo = fila.GetDecimal(0);
            versionInsumo = fila.GetInt64(1);
        }

        await using var insertar = new NpgsqlCommand("""
            INSERT INTO movimientos_inventario(organizacion_id,id,insumo_id,tipo_movimiento,cantidad,
                movimiento_revertido_id,usuario_id,motivo)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8) RETURNING fecha_evento
            """, db, tx);
        insertar.Parameters.AddWithValue(org);
        insertar.Parameters.AddWithValue(id);
        insertar.Parameters.AddWithValue(dto.InsumoId);
        insertar.Parameters.AddWithValue(dto.TipoMovimiento);
        insertar.Parameters.AddWithValue(dto.Cantidad);
        insertar.Parameters.AddWithValue(NpgsqlDbType.Uuid, (object?)original ?? DBNull.Value);
        insertar.Parameters.AddWithValue(usuario);
        insertar.Parameters.AddWithValue(NpgsqlDbType.Text, (object?)motivo ?? DBNull.Value);
        var fecha = (DateTime)(await insertar.ExecuteScalarAsync(ct))!;
        var movimiento = new MovimientoDto(id,dto.InsumoId,dto.TipoMovimiento,dto.Cantidad,original,usuario,motivo,fecha);
        await RepositorioRecursos.RegistrarAuditoriaAsync(db,tx,org,usuario,"inventario."+dto.TipoMovimiento,
            "movimientos_inventario",id,movimiento,ct);
        var recurso = new RecursoDto(id,new Dictionary<string,object?> { ["movimiento"]=movimiento, ["saldo"]=saldo, ["versionInsumo"]=versionInsumo },
                "sincronizado",fecha,1,false);
        await RepositorioRecursos.RegistrarCambioAsync(db,tx,org,usuario,cliente,"movimientosInventario",id,
            "crear",recurso,ct,operacion,huella);
        return (movimiento, recurso);
    }
}
