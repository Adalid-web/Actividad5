using System.Globalization;
using System.Text.Json;
using NpgsqlTypes;

namespace AgroSmart.Api.Infraestructura;

public sealed record CampoRecurso(string NombreJson, string Columna, NpgsqlDbType Tipo,
    Func<JsonElement, object?> Analizar);

public sealed record DefinicionRecurso(string Entidad, string Tabla, IReadOnlyList<CampoRecurso> Campos,
    string? ConsultaHijosActivos);

public static class CatalogoRecursos
{
    private static readonly IReadOnlyDictionary<string, DefinicionRecurso> PorEntidad =
        new Dictionary<string, DefinicionRecurso>(StringComparer.Ordinal)
        {
            ["productores"] = new("productores", "productores",
            [
                Texto("nombreCompleto", "nombre_completo", 160),
                TextoOpcional("telefono", "telefono", 40),
                TextoOpcional("comunidad", "comunidad", 120)
            ], "SELECT EXISTS(SELECT 1 FROM parcelas WHERE organizacion_id=$1 AND productor_id=$2 AND NOT eliminado)"),
            ["parcelas"] = new("parcelas", "parcelas",
            [
                Uuid("productorId", "productor_id"),
                Texto("nombre", "nombre", 120),
                Decimal("superficieHa", "superficie_ha", positivo: true),
                TextoOpcional("ubicacion", "ubicacion", 240)
            ], "SELECT EXISTS(SELECT 1 FROM lotes_cultivo WHERE organizacion_id=$1 AND parcela_id=$2 AND NOT eliminado) OR EXISTS(SELECT 1 FROM actividades_agricolas WHERE organizacion_id=$1 AND parcela_id=$2 AND NOT eliminado)"),
            ["lotesCultivo"] = new("lotesCultivo", "lotes_cultivo",
            [
                Uuid("parcelaId", "parcela_id"),
                Texto("cultivo", "cultivo", 100),
                TextoOpcional("variedad", "variedad", 100),
                Fecha("fechaSiembra", "fecha_siembra"),
                FechaOpcional("fechaCosecha", "fecha_cosecha"),
                Enumerado("estadoCultivo", "estado_cultivo", "planificado", "activo", "cosechado", "archivado")
            ], "SELECT EXISTS(SELECT 1 FROM actividades_agricolas WHERE organizacion_id=$1 AND lote_cultivo_id=$2 AND NOT eliminado)"),
            ["insumosAgricolas"] = new("insumosAgricolas", "insumos_agricolas",
            [
                Texto("nombre", "nombre", 140),
                Texto("categoria", "categoria", 100),
                Uuid("unidadMedidaId", "unidad_medida_id"),
                Decimal("stockMinimo", "stock_minimo", positivo: false)
            ], "SELECT EXISTS(SELECT 1 FROM insumos_actividad WHERE organizacion_id=$1 AND insumo_id=$2 AND NOT eliminado) OR EXISTS(SELECT 1 FROM movimientos_inventario WHERE organizacion_id=$1 AND insumo_id=$2)"),
            ["actividadesAgricolas"] = new("actividadesAgricolas", "actividades_agricolas",
            [
                Uuid("parcelaId", "parcela_id"),
                UuidOpcional("loteCultivoId", "lote_cultivo_id"),
                Texto("titulo", "titulo", 160),
                TextoOpcional("descripcion", "descripcion", 2000),
                InstanteUtc("fechaProgramada", "fecha_programada"),
                Enumerado("estadoActividad", "estado_actividad", "pendiente", "en_progreso", "completada", "cancelada")
            ], "SELECT EXISTS(SELECT 1 FROM insumos_actividad WHERE organizacion_id=$1 AND actividad_id=$2 AND NOT eliminado)"),
            ["insumosActividad"] = new("insumosActividad", "insumos_actividad",
            [
                Uuid("actividadId", "actividad_id"),
                Uuid("insumoId", "insumo_id"),
                Decimal("cantidad", "cantidad", positivo: true)
            ], null)
        };

    public static bool TryObtener(string entidad, out DefinicionRecurso definicion) =>
        PorEntidad.TryGetValue(entidad, out definicion!);

    public static IReadOnlyCollection<string> Entidades => PorEntidad.Keys.ToArray();

    private static CampoRecurso Texto(string nombre, string columna, int maximo) =>
        new(nombre, columna, NpgsqlDbType.Text, e => LeerTexto(e, maximo, false));

    private static CampoRecurso TextoOpcional(string nombre, string columna, int maximo) =>
        new(nombre, columna, NpgsqlDbType.Text, e => e.ValueKind == JsonValueKind.Null ? null : LeerTexto(e, maximo, true));

    private static CampoRecurso Uuid(string nombre, string columna) =>
        new(nombre, columna, NpgsqlDbType.Uuid, e => LeerUuid(e, false));

    private static CampoRecurso UuidOpcional(string nombre, string columna) =>
        new(nombre, columna, NpgsqlDbType.Uuid, e => e.ValueKind == JsonValueKind.Null ? null : LeerUuid(e, false));

    private static CampoRecurso Decimal(string nombre, string columna, bool positivo) =>
        new(nombre, columna, NpgsqlDbType.Numeric, e =>
        {
            if (e.ValueKind != JsonValueKind.Number || !e.TryGetDecimal(out var valor) ||
                (positivo ? valor <= 0 : valor < 0))
                throw new Dominio.ErrorApi("campo_invalido", $"El campo {nombre} no tiene un valor numérico válido.");
            return valor;
        });

    private static CampoRecurso Fecha(string nombre, string columna) =>
        new(nombre, columna, NpgsqlDbType.Date, e => LeerFecha(e, nombre));

    private static CampoRecurso FechaOpcional(string nombre, string columna) =>
        new(nombre, columna, NpgsqlDbType.Date, e => e.ValueKind == JsonValueKind.Null ? null : LeerFecha(e, nombre));

    private static CampoRecurso InstanteUtc(string nombre, string columna) =>
        new(nombre, columna, NpgsqlDbType.TimestampTz, e =>
        {
            var texto = LeerTexto(e, 40, false);
            if (!DateTimeOffset.TryParse(texto, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var fecha) ||
                fecha.Offset != TimeSpan.Zero)
                throw new Dominio.ErrorApi("fecha_invalida", $"{nombre} debe ser un timestamp UTC con Z o +00:00.");
            return fecha;
        });

    private static CampoRecurso Enumerado(string nombre, string columna, params string[] permitidos) =>
        new(nombre, columna, NpgsqlDbType.Text, e =>
        {
            var valor = LeerTexto(e, 40, false);
            if (!permitidos.Contains(valor, StringComparer.Ordinal))
                throw new Dominio.ErrorApi("campo_invalido", $"El valor de {nombre} no está permitido.");
            return valor;
        });

    private static string LeerTexto(JsonElement element, int maximo, bool permitirVacio)
    {
        if (element.ValueKind != JsonValueKind.String)
            throw new Dominio.ErrorApi("campo_invalido", "Se esperaba un texto.");
        var value = element.GetString() ?? string.Empty;
        if (value.Length > maximo || value.Contains('\0') || (!permitirVacio && string.IsNullOrWhiteSpace(value)))
            throw new Dominio.ErrorApi("campo_invalido", "El texto está vacío o supera el límite.");
        return value;
    }

    private static Guid LeerUuid(JsonElement element, bool permitirVacio)
    {
        if (element.ValueKind != JsonValueKind.String || !Guid.TryParseExact(element.GetString(), "D", out var id) ||
            (!permitirVacio && id == Guid.Empty))
            throw new Dominio.ErrorApi("uuid_invalido", "Se esperaba un UUID válido.");
        return id;
    }

    private static DateOnly LeerFecha(JsonElement element, string nombre)
    {
        if (element.ValueKind != JsonValueKind.String ||
            !DateOnly.TryParseExact(element.GetString(), "yyyy-MM-dd", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var fecha))
            throw new Dominio.ErrorApi("fecha_invalida", $"{nombre} debe usar el formato yyyy-MM-dd.");
        return fecha;
    }
}
