using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using AgroSmart.Api.Dominio;
using Npgsql;
using NpgsqlTypes;

namespace AgroSmart.Api.Infraestructura;

public sealed class RepositorioRecursos(NpgsqlDataSource fuente)
{
    internal static readonly JsonSerializerOptions OpcionesJson = new(JsonSerializerDefaults.Web);

    public async Task<IReadOnlyList<RecursoDto>> ListarAsync(Guid organizacionId, string entidad,
        Guid? despuesDe, int limite, CancellationToken ct)
    {
        var definicion = Obtener(entidad);
        limite = Math.Clamp(limite, 1, 100);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        var consulta = $"SELECT {Columnas(definicion)} FROM {definicion.Tabla} WHERE organizacion_id=$1 AND NOT eliminado AND ($2::uuid IS NULL OR id>$2) ORDER BY id LIMIT $3";
        await using var comando = new NpgsqlCommand(consulta, conexion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.Add(new NpgsqlParameter { NpgsqlDbType = NpgsqlDbType.Uuid, Value = (object?)despuesDe ?? DBNull.Value });
        comando.Parameters.AddWithValue(limite);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        var resultado = new List<RecursoDto>();
        while (await lector.ReadAsync(ct)) resultado.Add(LeerDto(lector, definicion));
        return resultado;
    }

    public async Task<RecursoDto> ObtenerAsync(Guid organizacionId, string entidad, Guid id, CancellationToken ct)
    {
        var definicion = Obtener(entidad);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var comando = new NpgsqlCommand(
            $"SELECT {Columnas(definicion)} FROM {definicion.Tabla} WHERE organizacion_id=$1 AND id=$2 AND NOT eliminado",
            conexion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(id);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        if (!await lector.ReadAsync(ct)) throw new ErrorApi("no_encontrado", "El recurso no existe.");
        return LeerDto(lector, definicion);
    }

    public async Task<RecursoDto> CrearAsync(Guid organizacionId, string entidad, Guid id,
        JsonElement datos, Guid usuarioId, CancellationToken ct)
    {
        if (id == Guid.Empty) throw new ErrorApi("uuid_invalido", "id debe ser un UUID no vacío.");
        var definicion = Obtener(entidad);
        var valores = AnalizarDatos(definicion, datos);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        var columnas = string.Join(",", definicion.Campos.Select(c => c.Columna));
        var parametros = string.Join(",", definicion.Campos.Select((_, i) => $"${i + 3}"));
        var sql = $"INSERT INTO {definicion.Tabla}(organizacion_id,id,{columnas},estado_sincronizacion,fecha_actualizacion,version,eliminado) VALUES($1,$2,{parametros},'pendiente',now(),1,false)";
        await using (var comando = new NpgsqlCommand(sql, conexion, transaccion))
        {
            comando.Parameters.AddWithValue(organizacionId);
            comando.Parameters.AddWithValue(id);
            AgregarValores(comando, definicion, valores);
            await comando.ExecuteNonQueryAsync(ct);
        }
        var creado = await LeerPorIdAsync(conexion, transaccion, organizacionId, entidad, id, ct);
        await RegistrarCambioAsync(conexion, transaccion, organizacionId, usuarioId, null, entidad, id,
            "crear", creado, ct);
        await RegistrarAuditoriaAsync(conexion, transaccion, organizacionId, usuarioId,
            "recurso.creado", entidad, id, new { version = creado.Version }, ct);
        await transaccion.CommitAsync(ct);
        return creado;
    }

    public async Task<RecursoDto> ActualizarAsync(Guid organizacionId, string entidad, Guid id,
        EdicionRecursoDto solicitud, Guid usuarioId, CancellationToken ct)
    {
        var definicion = Obtener(entidad);
        if (solicitud.VersionBase < 1) throw new ErrorApi("version_base_invalida", "versionBase debe ser positiva.");
        var valores = AnalizarDatos(definicion, solicitud.Datos);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        var actual = await LeerPorIdAsync(conexion, transaccion, organizacionId, entidad, id, ct);
        if (actual.Eliminado || actual.Version != solicitud.VersionBase)
            throw new ConflictoVersionException(actual.Version, JsonSerializer.SerializeToElement(actual));
        var sets = string.Join(",", definicion.Campos.Select((campo, i) => $"{campo.Columna}=${i + 3}"));
        var versionParametro = definicion.Campos.Count + 3;
        var sql = $"UPDATE {definicion.Tabla} SET {sets},estado_sincronizacion='pendiente',fecha_actualizacion=now(),version=version+1 WHERE organizacion_id=$1 AND id=$2 AND version=${versionParametro} AND NOT eliminado";
        await using (var comando = new NpgsqlCommand(sql, conexion, transaccion))
        {
            comando.Parameters.AddWithValue(organizacionId);
            comando.Parameters.AddWithValue(id);
            AgregarValores(comando, definicion, valores);
            comando.Parameters.AddWithValue(solicitud.VersionBase);
            if (await comando.ExecuteNonQueryAsync(ct) != 1)
                throw new ConflictoVersionException(actual.Version, JsonSerializer.SerializeToElement(actual));
        }
        var actualizado = await LeerPorIdAsync(conexion, transaccion, organizacionId, entidad, id, ct);
        await RegistrarCambioAsync(conexion, transaccion, organizacionId, usuarioId, null, entidad, id,
            "actualizar", actualizado, ct);
        await RegistrarAuditoriaAsync(conexion, transaccion, organizacionId, usuarioId,
            "recurso.actualizado", entidad, id, new { version = actualizado.Version }, ct);
        await transaccion.CommitAsync(ct);
        return actualizado;
    }

    public async Task EliminarAsync(Guid organizacionId, string entidad, Guid id,
        long versionBase, Guid usuarioId, CancellationToken ct)
    {
        var definicion = Obtener(entidad);
        if (versionBase < 1) throw new ErrorApi("version_base_invalida", "versionBase debe ser positiva.");
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await BloquearOrganizacionAsync(conexion, transaccion, organizacionId, ct);
        var actual = await LeerPorIdAsync(conexion, transaccion, organizacionId, entidad, id, ct);
        if (actual.Version != versionBase || actual.Eliminado)
            throw new ConflictoVersionException(actual.Version, JsonSerializer.SerializeToElement(actual));
        if (definicion.ConsultaHijosActivos is not null)
        {
            await using var hijos = new NpgsqlCommand(definicion.ConsultaHijosActivos, conexion, transaccion);
            hijos.Parameters.AddWithValue(organizacionId);
            hijos.Parameters.AddWithValue(id);
            if (await hijos.ExecuteScalarAsync(ct) is true)
                throw new ErrorApi("recurso_en_uso", "No se puede eliminar un recurso con dependencias activas.");
        }
        await using (var comando = new NpgsqlCommand(
            $"UPDATE {definicion.Tabla} SET eliminado=true,estado_sincronizacion='pendiente',fecha_actualizacion=now(),version=version+1 WHERE organizacion_id=$1 AND id=$2 AND version=$3 AND NOT eliminado",
            conexion, transaccion))
        {
            comando.Parameters.AddWithValue(organizacionId);
            comando.Parameters.AddWithValue(id);
            comando.Parameters.AddWithValue(versionBase);
            if (await comando.ExecuteNonQueryAsync(ct) != 1)
                throw new ConflictoVersionException(actual.Version, JsonSerializer.SerializeToElement(actual));
        }
        var eliminado = await LeerPorIdAsync(conexion, transaccion, organizacionId, entidad, id, ct, incluirEliminado: true);
        await RegistrarCambioAsync(conexion, transaccion, organizacionId, usuarioId, null, entidad, id,
            "eliminar", eliminado, ct);
        await RegistrarAuditoriaAsync(conexion, transaccion, organizacionId, usuarioId,
            "recurso.eliminado", entidad, id, new { version = eliminado.Version }, ct);
        await transaccion.CommitAsync(ct);
    }

    internal static async Task BloquearOrganizacionAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, CancellationToken ct)
    {
        await using var comando = new NpgsqlCommand("SELECT id FROM organizaciones WHERE id=$1 FOR UPDATE", conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        if (await comando.ExecuteScalarAsync(ct) is not Guid)
            throw new ErrorApi("organizacion_no_encontrada", "La organización no existe.");
    }

    internal static async Task<long> SiguienteCursorAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, CancellationToken ct)
    {
        await using var comando = new NpgsqlCommand(
            "UPDATE organizaciones SET cursor_sincronizacion=cursor_sincronizacion+1 WHERE id=$1 RETURNING cursor_sincronizacion",
            conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        return (long)(await comando.ExecuteScalarAsync(ct) ?? throw new ErrorApi("organizacion_no_encontrada", "La organización no existe."));
    }

    internal static async Task RegistrarCambioAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, Guid usuarioId, Guid? clienteId, string entidad, Guid entidadId, string tipo,
        RecursoDto recurso, CancellationToken ct, Guid? idOperacion = null, byte[]? hashSolicitud = null)
    {
        var operation = idOperacion ?? Guid.NewGuid();
        var payload = JsonSerializer.SerializeToElement(recurso, OpcionesJson);
        var hash = hashSolicitud ?? SHA256.HashData(Encoding.UTF8.GetBytes(payload.GetRawText()));
        var cursor = await SiguienteCursorAsync(conexion, transaccion, organizacionId, ct);
        await using var comando = new NpgsqlCommand("""
            INSERT INTO cola_sincronizacion
                (organizacion_id,id_operacion,usuario_id,cliente_id,entidad,entidad_id,tipo_operacion,
                 payload_json,hash_solicitud,estado,intentos,cursor,version_resultado,resultado_json)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8::jsonb,$9,'aplicada',1,$10,$11,$8::jsonb)
            """, conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(operation);
        comando.Parameters.AddWithValue(usuarioId);
        comando.Parameters.Add(new NpgsqlParameter { NpgsqlDbType = NpgsqlDbType.Uuid, Value = (object?)clienteId ?? DBNull.Value });
        comando.Parameters.AddWithValue(entidad);
        comando.Parameters.AddWithValue(entidadId);
        comando.Parameters.AddWithValue(tipo);
        comando.Parameters.AddWithValue(NpgsqlDbType.Jsonb, payload.GetRawText());
        comando.Parameters.AddWithValue(hash);
        comando.Parameters.AddWithValue(cursor);
        comando.Parameters.AddWithValue(recurso.Version);
        await comando.ExecuteNonQueryAsync(ct);
    }

    internal static async Task RegistrarAuditoriaAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, Guid usuarioId, string tipoEvento, string entidad, Guid? entidadId, object detalles,
        CancellationToken ct)
    {
        var json = JsonSerializer.Serialize(detalles, OpcionesJson);
        await using var comando = new NpgsqlCommand("""
            INSERT INTO eventos_auditoria(organizacion_id,id,usuario_id,tipo_evento,entidad,entidad_id,detalles_json)
            VALUES($1,$2,$3,$4,$5,$6,$7::jsonb)
            """, conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(Guid.NewGuid());
        comando.Parameters.AddWithValue(usuarioId);
        comando.Parameters.AddWithValue(tipoEvento);
        comando.Parameters.AddWithValue(entidad);
        comando.Parameters.Add(new NpgsqlParameter { NpgsqlDbType = NpgsqlDbType.Uuid, Value = (object?)entidadId ?? DBNull.Value });
        comando.Parameters.AddWithValue(NpgsqlDbType.Jsonb, json);
        await comando.ExecuteNonQueryAsync(ct);
    }

    internal async Task<RecursoDto> LeerPorIdAsync(NpgsqlConnection conexion, NpgsqlTransaction transaccion,
        Guid organizacionId, string entidad, Guid id, CancellationToken ct, bool incluirEliminado = false)
    {
        var definicion = Obtener(entidad);
        var filtroEliminado = incluirEliminado ? string.Empty : " AND NOT eliminado";
        await using var comando = new NpgsqlCommand(
            $"SELECT {Columnas(definicion)} FROM {definicion.Tabla} WHERE organizacion_id=$1 AND id=$2{filtroEliminado} FOR UPDATE",
            conexion, transaccion);
        comando.Parameters.AddWithValue(organizacionId);
        comando.Parameters.AddWithValue(id);
        await using var lector = await comando.ExecuteReaderAsync(ct);
        if (!await lector.ReadAsync(ct)) throw new ErrorApi("no_encontrado", "El recurso no existe.");
        return LeerDto(lector, definicion);
    }

    internal static List<object?> AnalizarDatos(DefinicionRecurso definicion, JsonElement datos)
    {
        if (datos.ValueKind != JsonValueKind.Object)
            throw new ErrorApi("payload_invalido", "datos debe ser un objeto JSON.");
        var permitidos = definicion.Campos.Select(x => x.NombreJson).ToHashSet(StringComparer.Ordinal);
        var encontrados = new HashSet<string>(StringComparer.Ordinal);
        foreach (var propiedad in datos.EnumerateObject())
            if (!permitidos.Contains(propiedad.Name) || !encontrados.Add(propiedad.Name))
                throw new ErrorApi("campo_desconocido", $"El campo {propiedad.Name} no está permitido o está duplicado.");
        if (!permitidos.SetEquals(encontrados))
            throw new ErrorApi("campo_requerido", "Debe enviar todos los campos del recurso; los opcionales pueden ser null.");
        return definicion.Campos.Select(c => c.Analizar(datos.GetProperty(c.NombreJson))).ToList();
    }

    internal static void AgregarValores(NpgsqlCommand comando, DefinicionRecurso definicion, IReadOnlyList<object?> valores)
    {
        for (var i = 0; i < definicion.Campos.Count; i++)
            comando.Parameters.Add(new NpgsqlParameter
            {
                NpgsqlDbType = definicion.Campos[i].Tipo,
                Value = valores[i] ?? DBNull.Value
            });
    }

    internal static DefinicionRecurso Obtener(string entidad) =>
        CatalogoRecursos.TryObtener(entidad, out var definicion)
            ? definicion
            : throw new ErrorApi("entidad_no_permitida", "La entidad no está habilitada.");

    internal static string Columnas(DefinicionRecurso definicion) =>
        "id," + string.Join(",", definicion.Campos.Select(c => c.Columna)) +
        ",estado_sincronizacion,fecha_actualizacion,version,eliminado";

    internal static RecursoDto LeerDto(NpgsqlDataReader lector, DefinicionRecurso definicion)
    {
        var id = lector.GetGuid(0);
        var datos = new Dictionary<string, object?>(StringComparer.Ordinal);
        for (var i = 0; i < definicion.Campos.Count; i++)
            datos[definicion.Campos[i].NombreJson] = lector.IsDBNull(i + 1) ? null : lector.GetValue(i + 1);
        var meta = definicion.Campos.Count + 1;
        var fecha = lector.GetFieldValue<DateTimeOffset>(meta + 1);
        return new RecursoDto(id, datos, lector.GetString(meta), fecha, lector.GetInt64(meta + 2), lector.GetBoolean(meta + 3));
    }
}
