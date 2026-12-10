import 'package:material_ui/material_ui.dart';
import 'local_file_entries.dart';

/// A graphical picker inside the authenticated route, not an external OS dialog.
/// No lifecycle exemption, arbitrary command, or access by a generative model.
class LocalFileBrowser extends StatefulWidget {
  final Set<String> extensions;
  final bool Function() current;
  final bool enabled;
  final ValueChanged<String> selected;
  const LocalFileBrowser({
    super.key,
    required this.extensions,
    required this.current,
    required this.enabled,
    required this.selected,
  });
  @override
  State<LocalFileBrowser> createState() => _LocalFileBrowserState();
}

class _LocalFileBrowserState extends State<LocalFileBrowser> {
  String? root, error;
  final history = <String>[];
  List<LocalFileEntry>? rows;
  bool busy = false;
  int page = 0, epoch = 0;
  @override
  void dispose() {
    epoch++;
    super.dispose();
  }

  Future<void> load({String? path, bool back = false}) async {
    if (busy || !widget.enabled || !widget.current()) return;
    final token = ++epoch;
    setState(() {
      busy = true;
      rows = null;
      error = null;
    });
    bool current() => mounted && widget.current() && epoch == token;
    try {
      final base = root ?? await localFileRoot();
      final target = path ?? base;
      final data = await localFileEntries(
        base,
        target,
        widget.extensions,
        current,
      );
      if (!current()) return;
      setState(() {
        root = base;
        if (path == null) {
          history.clear();
          history.add(base);
        } else if (back) {
          history.removeLast();
        } else {
          history.add(target);
        }
        rows = data;
        page = 0;
      });
    } catch (_) {
      if (current()) {
        setState(
          () => error =
              'No se pudo abrir esta carpeta. Selecciona otra ubicación o usa la ruta manual.',
        );
      }
    } finally {
      if (mounted && epoch == token) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    final data = rows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: widget.enabled && !busy ? () => load() : null,
          icon: const Icon(Icons.folder_open),
          label: const Text('Explorar archivos locales'),
        ),
        if (history.length > 1)
          TextButton(
            onPressed: widget.enabled && !busy
                ? () => load(path: history[history.length - 2], back: true)
                : null,
            child: const Text('Carpeta anterior'),
          ),
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (data?.isEmpty == true) const Text('No hay archivos compatibles.'),
        if (data != null) ...[
          for (final entry in data.skip(page * 20).take(20))
            ListTile(
              dense: true,
              leading: Icon(
                entry.directory
                    ? Icons.folder_outlined
                    : Icons.insert_drive_file_outlined,
              ),
              title: Text(
                entry.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: widget.enabled && !busy
                  ? () {
                      if (!widget.current()) return;
                      if (entry.directory) {
                        load(path: entry.path);
                      } else {
                        setState(() => rows = null);
                        widget.selected(entry.path);
                      }
                    }
                  : null,
            ),
          Wrap(
            children: [
              if (page > 0)
                TextButton(
                  onPressed: () => setState(() => page--),
                  child: const Text('Anterior'),
                ),
              if ((page + 1) * 20 < data.length)
                TextButton(
                  onPressed: () => setState(() => page++),
                  child: const Text('Siguiente'),
                ),
              TextButton(
                onPressed: () => setState(() => rows = null),
                child: const Text('Cerrar selector'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
