using System.Text.Json;

namespace AgroSmart.Api.Dominio;

public sealed record ProductorDto(Guid Id, string NombreCompleto, string? Telefono, string? Comunidad);
public sealed record ParcelaDto(Guid Id, Guid ProductorId, string Nombre, decimal SuperficieHa, string? Ubicacion);
public sealed record LoteCultivoDto(Guid Id, Guid ParcelaId, string Cultivo, string? Variedad,
    DateOnly FechaSiembra, DateOnly? FechaCosecha, string EstadoCultivo);
public sealed record InsumoAgricolaDto(Guid Id, string Nombre, string Categoria, Guid UnidadMedidaId,
    decimal StockMinimo);
public sealed record ActividadAgricolaDto(Guid Id, Guid ParcelaId, Guid? LoteCultivoId, string Titulo,
    string? Descripcion, DateTimeOffset FechaProgramada, string EstadoActividad);
public sealed record InsumoActividadDto(Guid Id, Guid ActividadId, Guid InsumoId, decimal Cantidad);
public sealed record RecursoDto(Guid Id, IReadOnlyDictionary<string, object?> Datos,
    string EstadoSincronizacion, DateTimeOffset FechaActualizacion, long Version, bool Eliminado);
public sealed record CrearRecursoDto(Guid Id, JsonElement Datos);
public sealed record EdicionRecursoDto(long VersionBase, JsonElement Datos);
public sealed record EliminacionRecursoDto(long VersionBase);

public sealed record UnidadMedidaDto(Guid Id, string Nombre, string Abreviatura);
public sealed record CrearRolDto(string Codigo, string Nombre, string? Descripcion);
public sealed record ReemplazarPermisosRolDto(IReadOnlyList<Guid> PermisoIds);
public sealed record AsignarRolesMiembroDto(IReadOnlyList<Guid> RolIds);
public sealed record RolDto(Guid Id, string Codigo, string Nombre, string? Descripcion);
public sealed record PermisoDto(Guid Id, string Codigo, string Nombre);

public sealed record MovimientoPendienteDto(Guid InsumoId, string TipoMovimiento, decimal Cantidad,
    Guid? MovimientoRevertidoId, string? Motivo);
public sealed record MovimientoCrearDto(Guid InsumoId, string TipoMovimiento, decimal Cantidad, string? Motivo);
public sealed record ReversionMovimientoDto(string? Motivo);
public sealed record MovimientoDto(Guid Id, Guid InsumoId, string TipoMovimiento, decimal Cantidad,
    Guid? MovimientoRevertidoId, Guid UsuarioId, string? Motivo, DateTimeOffset FechaEvento);

public sealed record OperacionSincronizacionDto(Guid IdOperacion, string Entidad, Guid EntidadId,
    string TipoOperacion, long VersionBase, JsonElement Payload);
public sealed record SolicitudEmpujeDto(Guid ClienteId, IReadOnlyList<OperacionSincronizacionDto> Operaciones);
public sealed record ReciboSincronizacionDto(Guid IdOperacion, Guid EntidadId, string Estado,
    long? VersionServidor, long Cursor, JsonElement? Conflicto = null);
public sealed record CambioSincronizacionDto(long Cursor, Guid IdOperacion, string Entidad,
    Guid EntidadId, string TipoOperacion, JsonElement Resultado, string Estado);
public sealed record EventoAuditoriaDto(Guid Id, Guid UsuarioId, string TipoEvento, string Entidad,
    Guid? EntidadId, JsonElement DetallesJson, DateTimeOffset FechaEvento);

public sealed record DiagnosticoSimuladoDto(string Cultivo, string CategoriaSintomas, Guid? ParcelaId);
public sealed record DiagnosticoSimuladoRespuestaDto(string Estado, string Mensaje, string Modelo,
    bool EsInferenciaReal, string ReferenciaSintetica);

public sealed class ErrorApi(string codigo, string mensaje) : Exception(mensaje)
{
    public string Codigo { get; } = codigo;
}

public sealed class ConflictoVersionException(long versionServidor, JsonElement? payloadServidor)
    : Exception("La versión base ya no está vigente.")
{
    public long VersionServidor { get; } = versionServidor;
    public JsonElement? PayloadServidor { get; } = payloadServidor;
}
