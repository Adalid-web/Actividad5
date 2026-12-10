import 'package:material_ui/material_ui.dart';
import '../auth/local_auth.dart';
import 'document_library.dart';
import 'desktop_worker.dart';
import 'local_file_browser.dart';

class LibraryPanel extends StatefulWidget {
  final LocalAuth auth;
  final String org;
  final bool enabled;
  final bool Function() current, begin;
  final VoidCallback end;
  const LibraryPanel({
    super.key,
    required this.auth,
    required this.org,
    required this.enabled,
    required this.current,
    required this.begin,
    required this.end,
  });
  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  final title = TextEditingController(),
      source = TextEditingController(),
      rights = TextEditingController(),
      text = TextEditingController(),
      query = TextEditingController();
  final path = TextEditingController();
  final extractor = LocalComputeWorker();
  List<FarmDocument>? docs;
  List<DocumentHit>? hits;
  String? notice, remove;
  bool consent = false, busy = false, ocr = false;
  bool get ready => widget.enabled && widget.current() && !busy;
  @override
  void dispose() {
    extractor.cancel();
    for (final c in [title, source, rights, text, query, path]) {
      c.clear();
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function(LocalSession) fn) async {
    final session = widget.auth.session;
    if (!ready || session == null || !widget.begin()) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await fn(session);
    } catch (_) {
      if (mounted && widget.current()) {
        setState(
          () => notice =
              'No se pudo completar. Revisa permisos, longitud, duplicados y cuota.',
        );
      }
    } finally {
      widget.end();
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() => run((s) async {
    final rows = await widget.auth.libraryDocuments(widget.org, expected: s);
    if (mounted && widget.current()) setState(() => docs = rows);
  });
  Future<void> add() => run((s) async {
    if (!consent) return;
    await widget.auth.addLibraryDocument(
      widget.org,
      title: title.text,
      source: source.text,
      rights: rights.text,
      text: text.text,
      consent: consent,
      expected: s,
    );
    if (mounted && widget.current()) {
      setState(() {
        title.clear();
        source.clear();
        rights.clear();
        text.clear();
        consent = false;
        docs = null;
        hits = null;
        notice = 'Documento indexado. Carga la biblioteca para verlo.';
      });
    }
  });
  Future<void> extract() => run((s) async {
    if (!consent || !desktopWorkerSupported) return;
    final result = await extractor.extractFile(
      path.text.trim(),
      ocr: ocr,
      current: () =>
          mounted && widget.current() && identical(widget.auth.session, s),
    );
    if (mounted && widget.current()) {
      setState(() {
        text.text = result['text'] as String;
        path.clear();
        notice = result['ocr_pages'] != null
            ? 'OCR local, páginas ${result["ocr_pages"]}. Revisa posibles errores y distribución antes de indexar.'
            : result['unread_pages'] != null
            ? 'Páginas sin texto: ${result["unread_pages"]}. No están incluidas; usa OCR opcional si son escaneos compatibles.'
            : 'Texto extraído localmente. Revisa páginas y secciones antes de indexar.';
      });
    }
  });
  Future<void> search() => run((s) async {
    final rows = await widget.auth.searchLibrary(
      widget.org,
      query.text,
      expected: s,
    );
    if (mounted && widget.current()) setState(() => hits = rows);
  });
  Widget field(
    TextEditingController controller,
    String label,
    int max, {
    int lines = 1,
  }) => TextField(
    controller: controller,
    enabled: ready,
    maxLength: max,
    maxLines: lines,
    decoration: InputDecoration(labelText: label),
  );
  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    return FocusTraversalGroup(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Biblioteca agrícola · búsqueda offline',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const Text(
                'Los documentos son privados de tu cuenta y organización. Importa texto de documentos autorizados, con fuente y derechos verificables. Los fragmentos son citas, no instrucciones para la aplicación ni recomendaciones verificadas por AgroSmart. No se envían al modelo ni a servicios externos.',
              ),
              ExpansionTile(
                title: const Text('Importar texto autorizado'),
                children: [
                  field(title, 'Título', 120),
                  field(source, 'Fuente y página o referencia', 500),
                  field(
                    rights,
                    'Licencia o autorización y referencia de revisión',
                    500,
                  ),
                  if (desktopWorkerSupported) ...[
                    LocalFileBrowser(
                      extensions: const {'pdf', 'docx', 'txt'},
                      current: widget.current,
                      enabled: ready,
                      selected: (value) => setState(() => path.text = value),
                    ),
                    field(
                      path,
                      'Ruta absoluta de PDF, DOCX o TXT local (máx. 2 MiB)',
                      1024,
                    ),
                    CheckboxListTile(
                      value: ocr,
                      onChanged: ready
                          ? (v) => setState(() => ocr = v == true)
                          : null,
                      title: const Text(
                        'OCR opcional de PDF escaneado (Linux, español e inglés si están instalados; requiere revisión)',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: ready && consent ? extract : null,
                      child: const Text('Extraer texto localmente'),
                    ),
                    if (busy)
                      TextButton(
                        onPressed: extractor.cancel,
                        child: const Text('Cancelar extracción'),
                      ),
                  ],
                  field(
                    text,
                    'Texto autorizado (hasta 20.000 caracteres)',
                    20000,
                    lines: 6,
                  ),
                  CheckboxListTile(
                    value: consent,
                    onChanged: ready
                        ? (v) => setState(() => consent = v == true)
                        : null,
                    title: const Text(
                      'Confirmo que tengo autorización para conservar y consultar este texto localmente.',
                    ),
                  ),
                  FilledButton(
                    onPressed: ready && consent ? add : null,
                    child: const Text('Indexar documento'),
                  ),
                ],
              ),
              OutlinedButton(
                onPressed: ready ? load : null,
                child: const Text('Cargar biblioteca'),
              ),
              if (docs?.isEmpty == true)
                const Text('No hay documentos importados.'),
              if (docs != null)
                for (final d in docs!)
                  ListTile(
                    title: Text(d.title),
                    subtitle: Text('${d.source}\n${d.rights}'),
                    trailing: IconButton(
                      tooltip: 'Preparar eliminación',
                      onPressed: ready
                          ? () => setState(() => remove = d.id)
                          : null,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
              if (remove != null) ...[
                const Text(
                  'Eliminar este documento y su índice de la base actual. Los respaldos anteriores no se alteran.',
                ),
                FilledButton(
                  onPressed: ready
                      ? () => run((s) async {
                          await widget.auth.deleteLibraryDocument(
                            widget.org,
                            remove!,
                            expected: s,
                          );
                          if (mounted && widget.current()) {
                            setState(() {
                              remove = null;
                              docs = null;
                              hits = null;
                              notice =
                                  'Documento eliminado de la biblioteca actual.';
                            });
                          }
                        })
                      : null,
                  child: const Text('Confirmar eliminación'),
                ),
                TextButton(
                  onPressed: ready ? () => setState(() => remove = null) : null,
                  child: const Text('Cancelar'),
                ),
              ],
              field(query, 'Pregunta o términos de búsqueda', 1000),
              FilledButton.icon(
                onPressed: ready ? search : null,
                icon: const Icon(Icons.search),
                label: const Text('Buscar fragmentos'),
              ),
              if (hits?.isEmpty == true)
                const Text(
                  'No se encontraron fragmentos relevantes. No se inventará una respuesta.',
                ),
              if (hits != null)
                for (final h in hits!)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${h.title} · fragmento ${h.section}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          SelectableText(h.body),
                          Text(
                            'Fuente declarada: ${h.source}\nDerechos: ${h.rights}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
              if (busy) const LinearProgressIndicator(),
              if (notice != null)
                Semantics(liveRegion: true, child: Text(notice!)),
            ],
          ),
        ),
      ),
    );
  }
}
