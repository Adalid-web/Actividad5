using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace AgroSmart.Api.Dominio;

public static class ValidadorOperacion
{
    public const int MaximoBytes = 32_768;
    public const int MaximoOperaciones = 50;

    public static byte[] CalcularHuella(Guid organizacionId, OperacionSincronizacionDto operacion)
    {
        Validar(organizacionId, operacion);
        using var buffer = new MemoryStream();
        using (var writer = new Utf8JsonWriter(buffer))
        {
            writer.WriteStartArray();
            writer.WriteStringValue(organizacionId.ToString("D"));
            writer.WriteStringValue(operacion.IdOperacion.ToString("D"));
            writer.WriteStringValue(operacion.Entidad);
            writer.WriteStringValue(operacion.EntidadId.ToString("D"));
            writer.WriteStringValue(operacion.TipoOperacion);
            writer.WriteNumberValue(operacion.VersionBase);
            EscribirCanonico(writer, operacion.Payload);
            writer.WriteEndArray();
        }
        return SHA256.HashData(buffer.ToArray());
    }

    public static void Validar(Guid organizacionId, OperacionSincronizacionDto operacion)
    {
        if (organizacionId == Guid.Empty || operacion.IdOperacion == Guid.Empty || operacion.EntidadId == Guid.Empty)
            throw new ErrorApi("solicitud_invalida", "Los identificadores deben ser UUID no vacíos.");
        if (operacion.Entidad.Length is < 1 or > 64 || operacion.TipoOperacion is not ("crear" or "actualizar" or "eliminar"))
            throw new ErrorApi("solicitud_invalida", "Entidad u operación no válida.");
        if (operacion.VersionBase < 0 || (operacion.TipoOperacion == "crear" && operacion.VersionBase != 0) ||
            (operacion.TipoOperacion != "crear" && operacion.VersionBase == 0))
            throw new ErrorApi("version_base_invalida", "La versión base no corresponde a la operación.");
        if (operacion.Payload.ValueKind != JsonValueKind.Object)
            throw new ErrorApi("payload_invalido", "payload debe ser un objeto JSON.");
        var bytes = Encoding.UTF8.GetByteCount(operacion.Payload.GetRawText());
        if (bytes > MaximoBytes)
            throw new ErrorApi("payload_demasiado_grande", "El payload supera el límite permitido.");
    }

    private static void EscribirCanonico(Utf8JsonWriter writer, JsonElement element)
    {
        switch (element.ValueKind)
        {
            case JsonValueKind.Object:
                writer.WriteStartObject();
                foreach (var propiedad in element.EnumerateObject().OrderBy(x => x.Name, StringComparer.Ordinal))
                {
                    writer.WritePropertyName(propiedad.Name);
                    EscribirCanonico(writer, propiedad.Value);
                }
                writer.WriteEndObject();
                break;
            case JsonValueKind.Array:
                writer.WriteStartArray();
                foreach (var valor in element.EnumerateArray()) EscribirCanonico(writer, valor);
                writer.WriteEndArray();
                break;
            default:
                element.WriteTo(writer);
                break;
        }
    }
}
