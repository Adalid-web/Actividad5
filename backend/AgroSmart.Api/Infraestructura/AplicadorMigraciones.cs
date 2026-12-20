using System.Security.Cryptography;
using System.Text;
using Npgsql;

namespace AgroSmart.Api.Infraestructura;

public static class AplicadorMigraciones
{
    public static async Task AplicarAsync(string cadenaConexion, string directorio, CancellationToken ct = default)
    {
        await using var fuente = NpgsqlDataSource.Create(cadenaConexion);
        await using var conexion = await fuente.OpenConnectionAsync(ct);
        // Serializa también la creación inicial de la tabla de control.
        await using var transaccion = await conexion.BeginTransactionAsync(ct);
        await using (var bloqueo = new NpgsqlCommand(
            "SELECT pg_advisory_xact_lock(833315, 1)", conexion, transaccion))
            await bloqueo.ExecuteNonQueryAsync(ct);

        await using (var crear = new NpgsqlCommand("""
            CREATE TABLE IF NOT EXISTS migraciones_aplicadas (
                version text PRIMARY KEY,
                sha256 bytea NOT NULL CHECK(octet_length(sha256)=32),
                fecha_aplicacion timestamptz NOT NULL DEFAULT now()
            )
            """, conexion))
        {
            await crear.ExecuteNonQueryAsync(ct);
        }

        foreach (var archivo in Directory.GetFiles(directorio, "*.sql").OrderBy(Path.GetFileName, StringComparer.Ordinal))
        {
            var version = Path.GetFileName(archivo);
            var sql = await File.ReadAllTextAsync(archivo, Encoding.UTF8, ct);
            var hash = SHA256.HashData(Encoding.UTF8.GetBytes(sql));
            await using var buscar = new NpgsqlCommand(
                "SELECT sha256 FROM migraciones_aplicadas WHERE version=$1", conexion);
            buscar.Parameters.AddWithValue(version);
            var previo = await buscar.ExecuteScalarAsync(ct) as byte[];
            if (previo is not null)
            {
                if (!CryptographicOperations.FixedTimeEquals(previo, hash))
                    throw new InvalidOperationException($"La migración aplicada {version} fue modificada; no se continuará.");
                continue;
            }

            await using (var ejecutar = new NpgsqlCommand(sql, conexion, transaccion))
                await ejecutar.ExecuteNonQueryAsync(ct);
            await using (var registrar = new NpgsqlCommand(
                "INSERT INTO migraciones_aplicadas(version,sha256) VALUES($1,$2)", conexion, transaccion))
            {
                registrar.Parameters.AddWithValue(version);
                registrar.Parameters.AddWithValue(hash);
                await registrar.ExecuteNonQueryAsync(ct);
            }
        }
        await transaccion.CommitAsync(ct);
    }
}
