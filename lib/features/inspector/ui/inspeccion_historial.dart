import 'dart:io';

import 'package:drift/drift.dart' show QueryRow;
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/datos_locales.dart';
import '../inspeccion_repo.dart';

class InspeccionHistorial extends StatefulWidget {
  const InspeccionHistorial({required this.datos, super.key});
  final DatosLocales datos;

  @override
  State<InspeccionHistorial> createState() => _InspeccionHistorialState();
}

class _InspeccionHistorialState extends State<InspeccionHistorial> {
  late final Future<List<QueryRow>> _registros =
      InspeccionRepo(widget.datos.db).listar(widget.datos.idOrganizacion);
  AudioPlayer? _player;

  Future<void> _reproducir(String ruta) async {
    try {
      final player = _player ??= AudioPlayer();
      await player.setFilePath(ruta);
      if (mounted) await player.play();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo reproducir el audio.')),
        );
      }
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Inspecciones guardadas')),
        body: FutureBuilder<List<QueryRow>>(
          future: _registros,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(
                  child: Text('No se pudo cargar el historial.'));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final registros = snapshot.data!;
            if (registros.isEmpty) {
              return const Center(
                  child: Text('Aún no hay inspecciones guardadas.'));
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: registros.length,
              itemBuilder: (context, index) {
                final fila = registros[index];
                final foto = fila.readNullable<String>('foto');
                final audio = fila.readNullable<String>('audio');
                return Card(
                    child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fila.read<String>('titulo'),
                            style: Theme.of(context).textTheme.titleMedium),
                        Text(fila.read<String>('parcela')),
                        const SizedBox(height: 8),
                        Text(fila.read<String>('descripcion')),
                        if (foto != null)
                          Image.file(File(foto),
                              height: 180,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  const Text('Foto no disponible')),
                        if (audio != null)
                          TextButton.icon(
                              onPressed: () => _reproducir(audio),
                              icon: const Icon(Icons.play_arrow),
                              label: const Text('Reproducir evidencia')),
                      ]),
                ));
              },
            );
          },
        ),
      );
}
