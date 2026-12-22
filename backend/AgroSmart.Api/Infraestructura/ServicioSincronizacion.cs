using System.Security.Cryptography;
using System.Text.Json;
using AgroSmart.Api.Dominio;
using Npgsql;
using NpgsqlTypes;

namespace AgroSmart.Api.Infraestructura;

public sealed record ResultadoEmpuje(ReciboSincronizacionDto Recibo, bool ConflictoNuevo, bool Repetida);

public sealed class ServicioSincronizacion(NpgsqlDataSource fuente, RepositorioRecursos recursos)
{
    public async Task<ResultadoEmpuje> AplicarAsync(Guid organizacionId, Guid usuarioId, Guid clienteId,
        OperacionSincronizacionDto operacion, CancellationToken ct)
    {
        ValidadorOperacion.Validar(organizacionId, operacion);
        var esMovimiento = operacion.Entidad == "movimientosInventario";
        if (clienteId == Guid.Empty || (esMovimiento && operacion.TipoOperacion != "crear"))
            throw new ErrorApi("solicitud_invalida", "clienteId o entidad no válidos.");
        if (operacion.TipoOperacion is "crear" && operacion.VersionBase != 0 ||
            operacion.TipoOperacion is not "crear" && operacion.VersionBase < 1)
            throw new ErrorApi("version_base_invalida", "versionBase no corresponde a la operación.");


        var huella = ValidadorOperacion.CalcularHuella(organizacionId, operacion);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);

        var anterior = await BuscarOperacionAsync(conexion, transaccion, organizacionId, operacion.IdOperacion, ct);
        if (anterior is not null)
        {
            if (!CryptographicOperations.FixedTimeEquals(anterior.Huella, huella))
                throw new ErrorApi("id_operacion_reutilizado", "idOperacion ya existe con contenido diferente.");
            await transaccion.CommitAsync(ct);
            return new(anterior.Recibo, false, true);
        }

        if (esMovimiento)
        {
            MovimientoPendienteDto? entrada;
            try { entrada = operacion.Payload.Deserialize<MovimientoPendienteDto>(RepositorioRecursos.OpcionesJson); }
            catch (JsonException) { throw new ErrorApi("payload_invalido", "Movimiento no válido."); }
            if (entrada is null || (entrada.TipoMovimiento == "reversion") != entrada.MovimientoRevertidoId.HasValue)
                throw new ErrorApi("payload_invalido", "Revise la referencia de reversión.");
            await Inventario.AplicarAsync(conexion, transaccion, organizacionId, usuarioId,
                new(entrada.InsumoId, entrada.TipoMovimiento, entrada.Cantidad, entrada.Motivo),
                entrada.MovimientoRevertidoId, entrada.Motivo, operacion.EntidadId, ct,
                clienteId, operacion.IdOperacion, huella);
            var aplicado = await BuscarOperacionAsync(conexion, transaccion, organizacionId, operacion.IdOperacion, ct);
            await transaccion.CommitAsync(ct);
            return new(aplicado!.Recibo, false, false);
        }
        var definicion = RepositorioRecursos.Obtener(operacion.Entidad);
        var valores = operacion.TipoOperacion == "eliminar" ? new List<object?>() :
            RepositorioRecursos.AnalizarDatos(definicion, operacion.Payload);
        RecursoDto? servidor = null;
        try
        {
            servidor = await recursos.LeerPorIdAsync(conexion, transaccion, organizacionId,
                operacion.Entidad, operacion.EntidadId, ct, incluirEliminado: true);
        }
        catch (ErrorApi error) when (error.Codigo == "no_encontrado")
        {
            // Una creación nueva es válida; para otras operaciones se registra un conflicto.
        }

        var versionCoincide = operacion.TipoOperacion switch
        {
            "crear" => servidor is null && operacion.VersionBase == 0,
            _ => servidor is not null && !servidor.Eliminado && servidor.Version == operacion.VersionBase
        };
        if (!versionCoincide)
        {
            var versionServidor = servidor?.Version ?? 0;
            var payloadServidor = servidor is null
                ? JsonSerializer.SerializeToElement(new { id = operacion.EntidadId, version = 0 }, RepositorioRecursos.OpcionesJson)
                : JsonSerializer.SerializeToElement(servidor, RepositorioRecursos.OpcionesJson);
            var detalle = JsonSerializer.SerializeToElement(new
            {
                payloadLocal = operacion.Payload,
                payloadServidor
            }, RepositorioRecursos.OpcionesJson);
            var cursorConflicto = await InsertarColaAsync(conexion, transaccion, organizacionId, usuarioId,
                clienteId, operacion, huella, "conflicto", versionServidor, detalle, ct);
            await using (var conflicto = new NpgsqlCommand("""
                INSERT INTO conflictos_sincronizacion
                    (organizacion_id,id_operacion,entidad,entidad_id,version_local,version_servidor,
                     estado_resolucion,payload_local_json,payload_servidor_json)
                VALUES ($1,$2,$3,$4,$5,$6,'pendiente',$7::jsonb,$8::jsonb)
                """, conexion, transaccion))
            {
                conflicto.Parameters.AddWithValue(organizacionId);
                conflicto.Parameters.AddWithValue(operacion.IdOperacion);
                conflicto.Parameters.AddWithValue(operacion.Entidad);
                conflicto.Parameters.AddWithValue(operacion.EntidadId);
                conflicto.Parameters.AddWithValue(operacion.VersionBase + 1);
                conflicto.Parameters.AddWithValue(versionServidor);
                conflicto.Parameters.AddWithValue(NpgsqlDbType.Jsonb, operacion.Payload.GetRawText());
                conflicto.Parameters.AddWithValue(NpgsqlDbType.Jsonb, JsonSerializer.Serialize(payloadServidor, RepositorioRecursos.OpcionesJson));
                await conflicto.ExecuteNonQueryAsync(ct);
            }
            await RepositorioRecursos.RegistrarAuditoriaAsync(conexion, transaccion, organizacionId,
                usuarioId, "sincronizacion.conflicto", operacion.Entidad, operacion.EntidadId,
                new { operacion.IdOperacion, versionLocal = operacion.VersionBase + 1, versionServidor }, ct);
            var reciboConflicto = new ReciboSincronizacionDto(operacion.IdOperacion, operacion.EntidadId,
                "conflicto", versionServidor, cursorConflicto, detalle);
            await transaccion.CommitAsync(ct);
            return new(reciboConflicto, true, false);
        }

        var recurso = await AplicarRecursoAsync(conexion, transaccion, organizacionId, definicion,
            operacion, valores, ct);
        var cursor = await InsertarColaAsync(conexion, transaccion, organizacionId, usuarioId,
            clienteId, operacion, huella, "aplicada", recurso.Version,
            JsonSerializer.SerializeToElement(recurso, RepositorioRecursos.OpcionesJson), ct, recurso);
        await RepositorioRecursos.RegistrarAuditoriaAsync(conexion, transaccion, organizacionId,
            usuarioId, "sincronizacion.aplicada", operacion.Entidad, operacion.EntidadId,
            new { operacion.IdOperacion, recurso.Version, cursor }, ct);
        await transaccion.CommitAsync(ct);
        return new(new ReciboSincronizacionDto(operacion.IdOperacion, operacion.EntidadId,
            "aplicada", recurso.Version, cursor), false, false);
    }

    public async Task<IReadOnlyList<CambioSincronizacionDto>> DescargarAsync(Guid organizacionId,
        Guid clienteId, long cursorSolicitado, int limite, CancellationToken ct)
    {
        if (clienteId == Guid.Empty || cursorSolicitado < 0)
            throw new ErrorApi("cursor_invalido", "clienteId y cursor deben ser válidos.");
        limite = Math.Clamp(limite, 1, 100);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await RepositorioRecursos.BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        long cursorActual;
        await using (var comando = new NpgsqlCommand(
            "SELECT cursor_sincronizacion FROM organizaciones WHERE id=$1", conexion, transaccion))
        {
            comando.Parameters.AddWithValue(organizacionId);
            cursorActual = (long)(await comando.ExecuteScalarAsync(ct) ?? 0L);
        }
        if (cursorSolicitado > cursorActual)
            throw new ErrorApi("cursor_futuro", "El cursor solicitado supera el cursor de la organización.");

        var cambios = new List<CambioSincronizacionDto>();
        await using (var comando = new NpgsqlCommand("""
            SELECT cursor,id_operacion,entidad,entidad_id,tipo_operacion,resultado_json::text,estado
            FROM cola_sincronizacion
            WHERE organizacion_id=$1 AND cursor>$2
            ORDER BY cursor
            LIMIT $3
            """, conexion, transaccion))
        {
            comando.Parameters.AddWithValue(organizacionId);
            comando.Parameters.AddWithValue(cursorSolicitado);
            comando.Parameters.AddWithValue(limite);
            await using var lector = await comando.ExecuteReaderAsync(ct);
            while (await lector.ReadAsync(ct))
            {
                using var documento = JsonDocument.Parse(lector.GetString(5));
                cambios.Add(new CambioSincronizacionDto(lector.GetInt64(0), lector.GetGuid(1),
                    lector.GetString(2), lector.GetGuid(3), lector.GetString(4),
                    documento.RootElement.Clone(), lector.GetString(6)));
            }
        }
        if (cambios.Count > 0)
        {
            var cursorEntregado = cambios[^1].Cursor;
            await using var actualizar = new NpgsqlCommand("""
                INSERT INTO puntos_control_sincronizacion(organizacion_id,cliente_id,cursor)
                VALUES($1,$2,$3)
                ON CONFLICT(organizacion_id,cliente_id) DO UPDATE
                SET cursor=GREATEST(puntos_control_sincronizacion.cursor,EXCLUDED.cursor),
                    fecha_actualizacion=now()
                """, conexion, transaccion);
            actualizar.Parameters.AddWithValue(organizacionId);
            actualizar.Parameters.AddWithValue(clienteId);
            actualizar.Parameters.AddWithValue(cursorEntregado);
            await actualizar.ExecuteNonQueryAsync(ct);
        }
        await transaccion.CommitAsync(ct);
        return cambios;
    }

    private async Task<RecursoDto> AplicarRecursoAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, DefinicionRecurso definicion, OperacionSincronizacionDto operacion,
        IReadOnlyList<object?> valores, CancellationToken ct)
    {
        if (operacion.TipoOperacion == "crear")
        {
            var columnas = string.Join(",", definicion.Campos.Select(c => c.Columna));
            var parametros = string.Join(",", definicion.Campos.Select((_, i) => $"${i + 3}"));
            await using var insertar = new NpgsqlCommand(
                $"INSERT INTO {definicion.Tabla}(organizacion_id,id,{columnas},estado_sincronizacion,fecha_actualizacion,version,eliminado) VALUES($1,$2,{parametros},'sincronizado',now(),1,false)",
                conexion, transaccion);
            insertar.Parameters.AddWithValue(organizacionId);
            insertar.Parameters.AddWithValue(operacion.EntidadId);
            RepositorioRecursos.AgregarValores(insertar, definicion, valores);
            await insertar.ExecuteNonQueryAsync(ct);
        }
        else if (operacion.TipoOperacion == "actualizar")
        {
            var sets = string.Join(",", definicion.Campos.Select((c, i) => $"{c.Columna}=${i + 3}"));
            var versionParametro = definicion.Campos.Count + 3;
            await using var actualizar = new NpgsqlCommand(
                $"UPDATE {definicion.Tabla} SET {sets},estado_sincronizacion='sincronizado',fecha_actualizacion=now(),version=version+1 WHERE organizacion_id=$1 AND id=$2 AND version=${versionParametro} AND NOT eliminado",
                conexion, transaccion);
            actualizar.Parameters.AddWithValue(organizacionId);
            actualizar.Parameters.AddWithValue(operacion.EntidadId);
            RepositorioRecursos.AgregarValores(actualizar, definicion, valores);
            actualizar.Parameters.AddWithValue(operacion.VersionBase);
            if (await actualizar.ExecuteNonQueryAsync(ct) != 1)
                throw new ErrorApi("conflicto_concurrente", "El recurso cambió durante la operación.");
        }
        else
        {
            if (definicion.ConsultaHijosActivos is string consulta)
            {
                await using var hijos = new NpgsqlCommand(consulta, conexion, transaccion);
                hijos.Parameters.AddWithValue(organizacionId);
                hijos.Parameters.AddWithValue(operacion.EntidadId);
                if (await hijos.ExecuteScalarAsync(ct) is true)
                    throw new ErrorApi("recurso_en_uso", "Existen dependencias activas.");
            }
            await using var eliminar = new NpgsqlCommand(
                $"UPDATE {definicion.Tabla} SET eliminado=true,estado_sincronizacion='sincronizado',fecha_actualizacion=now(),version=version+1 WHERE organizacion_id=$1 AND id=$2 AND version=$3 AND NOT eliminado",
                conexion, transaccion);
            eliminar.Parameters.AddWithValue(organizacionId);
            eliminar.Parameters.AddWithValue(operacion.EntidadId);
            eliminar.Parameters.AddWithValue(operacion.VersionBase);
            if (await eliminar.ExecuteNonQueryAsync(ct) != 1)
                throw new ErrorApi("conflicto_concurrente", "El recurso cambió durante la operación.");
        }
        return await recursos.LeerPorIdAsync(conexion, transaccion, organizacionId,
            operacion.Entidad, operacion.EntidadId, ct, incluirEliminado: true);
    }

    private static async Task<long> InsertarColaAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, Guid usuarioId, Guid clienteId, OperacionSincronizacionDto operacion,
        byte[] huella, string estado, long? version, JsonElement resultado, CancellationToken ct,
        RecursoDto? recurso = null)
    {
        var cursor = await RepositorioRecursos.SiguienteCursorAsync(conexion, transaccion, organizacionId, ct);
        await using var comando = new NpgsqlCommand("""
            INSERT INTO cola_sincronizacion
                (organizacion_id,id_operacion,usuario_id,cliente_id,entidad,entidad_id,tipo_operacion,
                 payload_json,hash_solicitud,estado,intentos,cursor,version_resultado,resultado_json)
            VALUES($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9,$10,1,$11,$12,$13::jsonb)
            """, conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(operacion.IdOperacion);
        comando.Parameters.AddWithValue(usuarioId);
        comando.Parameters.AddWithValue(clienteId);
        comando.Parameters.AddWithValue(operacion.Entidad);
        comando.Parameters.AddWithValue(operacion.EntidadId);
        comando.Parameters.AddWithValue(operacion.TipoOperacion);
        comando.Parameters.AddWithValue(NpgsqlDbType.Jsonb, operacion.Payload.GetRawText());
        comando.Parameters.AddWithValue(huella);
        comando.Parameters.AddWithValue(estado);
        comando.Parameters.AddWithValue(cursor);
        comando.Parameters.Add(new NpgsqlParameter
        {
            NpgsqlDbType = NpgsqlDbType.Bigint,
            Value = version.HasValue ? version.Value : DBNull.Value
        });
        comando.Parameters.AddWithValue(NpgsqlDbType.Jsonb, resultado.GetRawText());
        await comando.ExecuteNonQueryAsync(ct);
        return cursor;
    }

    private static async Task<OperacionAnterior?> BuscarOperacionAsync(NpgsqlConnection conexion,
        NpgsqlTransaction transaccion, Guid organizacionId, Guid idOperacion, CancellationToken ct)
    {
        await using var comando = new NpgsqlCommand("""
            SELECT hash_solicitud,estado,cursor,version_resultado,resultado_json::text,entidad_id
            FROM cola_sincronizacion WHERE organizacion_id=$1 AND id_operacion=$2
            """, conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(idOperacion);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        if (!await lector.ReadAsync(ct)) return null;
        using var resultado = JsonDocument.Parse(lector.GetString(4));
        JsonElement? conflicto = lector.GetString(1) == "conflicto" ? resultado.RootElement.Clone() : null;
        var recibo = new ReciboSincronizacionDto(idOperacion, lector.GetGuid(5), lector.GetString(1),
            lector.IsDBNull(3) ? null : lector.GetInt64(3), lector.GetInt64(2), conflicto);
        return new OperacionAnterior(lector.GetFieldValue<byte[]>(0), recibo);
    }

    private sealed record OperacionAnterior(byte[] Huella, ReciboSincronizacionDto Recibo);
}
