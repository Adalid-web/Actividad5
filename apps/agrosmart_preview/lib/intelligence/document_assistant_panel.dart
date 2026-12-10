import 'package:material_ui/material_ui.dart';
import 'document_library.dart';
import 'desktop_worker.dart';

/// A private, explicitly selected assistant mode. Excerpts are never sent to
/// the general remote assistant, nor persisted as generated conversation text.
class DocumentAssistantPanel extends StatefulWidget {
  final bool Function() current;
  final Future<List<DocumentHit>> Function(String) search;
  const DocumentAssistantPanel({
    super.key,
    required this.current,
    required this.search,
  });
  @override
  State<DocumentAssistantPanel> createState() => _DocumentAssistantPanelState();
}

class _DocumentAssistantPanelState extends State<DocumentAssistantPanel> {
  final question = TextEditingController(),
      model = TextEditingController(),
      digest = TextEditingController();
  final worker = LocalComputeWorker();
  List<DocumentHit> hits = const [];
  String? answer, partial, notice;
  List<String> references = const [];
  bool busy = false, consent = false;
  int epoch = 0;
  String? observedQuestion;
  bool get ready => widget.current() && !busy;
  void cancel() {
    epoch++;
    worker.cancel();
    if (mounted) {
      setState(() {
        busy = false;
        consent = false;
        answer = null;
        partial = null;
        references = const [];
        hits = const [];
        observedQuestion = null;
      });
    }
  }

  @override
  void dispose() {
    epoch++;
    worker.cancel();
    for (final c in [question, model, digest]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DocumentAssistantPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.current()) cancel();
  }

  Future<void> retrieve() async {
    if (!ready || question.text.trim().isEmpty) return;
    final q = question.text.trim(), e = ++epoch;
    setState(() {
      busy = true;
      consent = false;
      answer = null;
      partial = null;
      notice = null;
      references = const [];
      hits = const [];
      observedQuestion = null;
    });
    try {
      final rows = await widget.search(q);
      if (mounted && widget.current() && e == epoch) {
        setState(() {
          hits = rows;
          observedQuestion = q;
          notice = rows.isEmpty
              ? 'Sin fragmentos relevantes autorizados.'
              : null;
        });
      }
    } catch (_) {
      if (mounted && widget.current() && e == epoch) {
        setState(() => notice = 'No se pudo consultar la biblioteca.');
      }
    } finally {
      if (mounted && e == epoch) setState(() => busy = false);
    }
  }

  bool same(List<DocumentHit> a, List<DocumentHit> b) =>
      a.length == b.length &&
      List.generate(
        a.length,
        (i) =>
            a[i].id == b[i].id &&
            a[i].digest == b[i].digest &&
            a[i].section == b[i].section &&
            a[i].body == b[i].body,
      ).every((v) => v);
  Future<void> generate() async {
    if (!ready ||
        !consent ||
        !desktopWorkerSupported ||
        hits.isEmpty ||
        observedQuestion != question.text.trim()) {
      return;
    }
    final q = observedQuestion!,
        snapshot = List<DocumentHit>.of(hits),
        e = ++epoch,
        chosen = model.text.trim(),
        pin = digest.text.trim();
    bool current() => mounted && widget.current() && e == epoch;
    Future<void> validate() async {
      if (!current() || !same(snapshot, await widget.search(q)) || !current()) {
        throw StateError('Evidence changed');
      }
    }

    setState(() {
      busy = true;
      consent = false;
      answer = null;
      partial = null;
      references = const [];
      notice = null;
    });
    try {
      await validate();
      final result = await worker.rag(
        {
          'question': q,
          'model': chosen,
          'digest': pin,
          'fragments': snapshot.map((h) => h.body).toList(),
          'consent': true,
        },
        current: current,
        progress: (text) async {
          await validate();
          if (current()) setState(() => partial = text);
        },
      );
      await validate();
      if (result['text'] is! String || result['references'] is! List) {
        throw const FormatException('Result');
      }
      final refs = List<String>.from(result['references'] as List);
      if (refs.isEmpty ||
          refs.any(
            (r) =>
                !RegExp(r'^D[1-5]$').hasMatch(r) ||
                int.parse(r.substring(1)) > snapshot.length,
          )) {
        throw const FormatException('References');
      }
      if (current()) {
        setState(() {
          answer = result['text'] as String;
          references = refs;
          partial = null;
        });
      }
    } catch (_) {
      if (current()) {
        setState(() {
          answer = null;
          partial = null;
          references = const [];
          hits = const [];
          observedQuestion = null;
          notice =
              'Síntesis no disponible o fuentes modificadas. Busca de nuevo; no se guardó la respuesta.';
        });
      }
    } finally {
      if (mounted && e == epoch) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    return ExpansionTile(
      title: const Text('Asistente documental · RAG'),
      children: [
        const Text(
          'Consulta fragmentos privados mediante BM25. La búsqueda funciona sin IA generativa. Los documentos son fuentes declaradas, no recomendaciones verificadas. La síntesis local requiere un daemon Ollama de confianza, sin servicios en la nube; nunca usa el servidor remoto general.',
        ),
        TextField(
          controller: question,
          enabled: ready,
          maxLength: 1000,
          decoration: const InputDecoration(labelText: 'Pregunta documental'),
          onChanged: (_) => setState(() {
            hits = const [];
            observedQuestion = null;
            answer = null;
            partial = null;
            references = const [];
            consent = false;
          }),
        ),
        FilledButton(
          onPressed: ready ? retrieve : null,
          child: const Text('Buscar evidencias'),
        ),
        if (hits.isNotEmpty) ...[
          for (var i = 0; i < hits.length; i++)
            ListTile(
              title: Text(
                '[D${i + 1}] ${hits[i].title} · fragmento ${hits[i].section}',
              ),
              subtitle: SelectableText(
                '${hits[i].body}\nFuente: ${hits[i].source} · Derechos: ${hits[i].rights}',
              ),
            ),
          if (desktopWorkerSupported) ...[
            TextField(
              controller: model,
              enabled: ready,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Nombre exacto del modelo local revisado',
              ),
            ),
            TextField(
              controller: digest,
              enabled: ready,
              maxLength: 64,
              decoration: const InputDecoration(
                labelText: 'SHA-256 del modelo revisado',
              ),
            ),
            CheckboxListTile(
              value: consent,
              onChanged: ready
                  ? (v) => setState(() => consent = v == true)
                  : null,
              title: const Text(
                'Autorizo enviar estos fragmentos y mi pregunta al daemon Ollama local de confianza, sin servicios externos. No se conservará la respuesta.',
              ),
            ),
            FilledButton(
              onPressed: ready && consent ? generate : null,
              child: const Text('Sintetizar con IA local'),
            ),
          ] else
            const Text(
              'Síntesis local no disponible en este dispositivo; puedes consultar las fuentes.',
            ),
        ],
        if (busy) ...[
          const LinearProgressIndicator(),
          TextButton(
            onPressed: cancel,
            child: const Text('Cancelar y limpiar'),
          ),
        ],
        if (partial != null) ...[
          const Text('Respuesta provisional, todavía no validada'),
          SelectableText(partial!),
        ],
        if (answer != null) ...[
          const Text(
            'Síntesis generativa orientativa; contrasta el contenido con las fuentes.',
          ),
          SelectableText(answer!),
          Text('Referencias utilizadas: ${references.join(', ')}'),
        ],
        if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        if (!busy && (hits.isNotEmpty || answer != null))
          TextButton(
            onPressed: cancel,
            child: const Text('Limpiar consulta documental'),
          ),
      ],
    );
  }
}
