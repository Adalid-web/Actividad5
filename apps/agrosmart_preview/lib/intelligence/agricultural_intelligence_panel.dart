import '../ui/agro_design.dart';
import 'package:material_ui/material_ui.dart';
import 'agricultural_assistant.dart';
import 'ollama_client.dart';
import 'farm_insights.dart';
import 'conversation_turn.dart';
import 'document_library.dart';
import 'document_assistant_panel.dart';
import 'attachment_panel.dart';
import '../auth/passwords.dart' show newId;
import '../auth/resource_access.dart' show ResourceSummary;
import '../auth/local_auth.dart' show LocalAuth, LocalSession;

/// Mount inside the existing authenticated workspace, keyed by its session/scope.
/// No storage or permissions are inferred here. Repository callbacks must enforce
/// resource authorization on each read. The parent removes this on session lock.
class AgriculturalIntelligencePanel extends StatefulWidget {
  final String scope;
  final bool Function() current;
  final Future<AssistantProjection> Function(AssistantKind) load;
  final LocalOllama? ollama;
  final Future<List<DocumentHit>> Function(String)? searchDocuments;
  final int Function()? libraryRevision;
  final Future<void> Function()? authorizeAttachment;
  final LocalAuth? privateAuth;
  final LocalSession? privateSession;
  final Future<void> Function(
    String title,
    String source,
    String rights,
    String text,
    bool Function() active,
  )?
  indexAttachment;
  final Future<int> Function(
    List<(String, String)> rows,
    bool Function() active,
  )?
  importProducers;
  final Set<String> importKinds;
  final Future<List<ResourceSummary>> Function(String, String)? importParents;
  final Future<int> Function(
    String,
    String?,
    List<List<String>>,
    bool Function(),
  )?
  importMapped;
  final Future<List<SavedAssistantQuery>> Function()? loadHistory;
  final Future<void> Function(String)? saveQuery;
  final Future<void> Function()? clearHistory;
  final Future<String> Function(
    String question,
    String server,
    String user,
    String password,
    String organization,
    String localPassword,
    bool Function() current,
  )?
  askRemote;
  final Future<GeneralReply> Function(
    String question,
    String server,
    String user,
    String password,
    String organization,
    String localPassword,
    bool Function() current,
    List<GeneralContextTurn> context,
    void Function(String) progress,
  )?
  streamRemote;
  final Future<List<GeneralTurn>> Function()? loadConversations;
  final Future<void> Function(
    String conversation,
    String question,
    GeneralReply reply,
  )?
  saveTurn;
  final Future<void> Function(String? conversation)? deleteConversation;
  const AgriculturalIntelligencePanel({
    super.key,
    required this.scope,
    required this.current,
    required this.load,
    this.ollama,
    this.searchDocuments,
    this.libraryRevision,
    this.authorizeAttachment,
    this.privateAuth,
    this.privateSession,
    this.indexAttachment,
    this.importProducers,
    this.importKinds = const {},
    this.importParents,
    this.importMapped,
    this.loadHistory,
    this.saveQuery,
    this.clearHistory,
    this.askRemote,
    this.streamRemote,
    this.loadConversations,
    this.saveTurn,
    this.deleteConversation,
  });
  @override
  State<AgriculturalIntelligencePanel> createState() =>
      _AgriculturalIntelligencePanelState();
}

class _AgriculturalIntelligencePanelState
    extends State<AgriculturalIntelligencePanel>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _server = TextEditingController(),
      _user = TextEditingController(),
      _org = TextEditingController(),
      _secret = TextEditingController(),
      _local = TextEditingController();
  final _history = <(String, AssistantAnswer)>[];
  bool _busy = false, _consent = false, _generated = false, _remember = false;
  AssistantKind? _previous;
  List<SavedAssistantQuery> _saved = const [];
  String? _error, _partial;
  String _conversation = newId();
  bool _continueContext = false, _confirmDelete = false;
  List<GeneralTurn> _savedTurns = const [];
  int _epoch = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _invalidate() {
    _epoch++;
    widget.ollama?.cancel();
    _input.clear();
    _secret.clear();
    _local.clear();
    _history.clear();
    _saved = const [];
    _savedTurns = const [];
    _conversation = newId();
    _partial = null;
    _continueContext = false;
    _confirmDelete = false;
    _server.clear();
    _user.clear();
    _org.clear();
    _previous = null;
    _remember = false;
    _busy = false;
    _consent = false;
    _generated = false;
    _error = null;
  }

  @override
  void didUpdateWidget(covariant AgriculturalIntelligencePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope != widget.scope || !widget.current()) {
      oldWidget.ollama?.cancel();
      _invalidate();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) {
      setState(_invalidate);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ollama?.cancel();
    _epoch++;
    _history.clear();
    for (final c in [_input, _server, _user, _org, _secret, _local]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final q = _input.text.trim();
    if (_busy ||
        !widget.current() ||
        q.isEmpty ||
        q.length > 1000 ||
        (_generated && !_consent)) {
      return;
    }
    final epoch = ++_epoch,
        scope = widget.scope,
        useModel = _generated,
        consent = _consent,
        remember = _remember,
        conversation = _conversation;
    final generic = _history.where((t) => t.$2.generated).toList();
    final context = _continueContext
        ? generic
              .skip(generic.length > 2 ? generic.length - 2 : 0)
              .where((t) => t.$2.text.length <= 1500)
              .map((t) => GeneralContextTurn(t.$1, t.$2.text))
              .toList()
        : <GeneralContextTurn>[];
    final password = _secret.text, localPassword = _local.text;
    _secret.clear();
    _local.clear();
    bool current() =>
        mounted && epoch == _epoch && scope == widget.scope && widget.current();
    setState(() {
      _busy = true;
      _error = null;
      _input.clear();
      _consent = false;
      _remember = false;
      _continueContext = false;
      _partial = null;
    });
    try {
      final AssistantAnswer answer;
      GeneralReply? reply;
      if (useModel) {
        final provider = widget.ollama;
        if (provider?.supported == true) {
          answer = AssistantAnswer(
            await provider!.ask(q, consent: consent, current: current),
            generated: true,
          );
        } else if (widget.streamRemote != null) {
          final result = await widget.streamRemote!(
            q,
            _server.text,
            _user.text,
            password,
            _org.text,
            localPassword,
            current,
            context,
            (partial) {
              if (current()) setState(() => _partial = partial);
            },
          );
          reply = result;
          answer = AssistantAnswer(result.text, generated: true);
        } else if (widget.askRemote != null) {
          answer = AssistantAnswer(
            await widget.askRemote!(
              q,
              _server.text,
              _user.text,
              password,
              _org.text,
              localPassword,
              current,
            ),
            generated: true,
          );
        } else {
          throw StateError('Unavailable');
        }
      } else {
        answer = await RulesAssistant.answer(
          q,
          scope: scope,
          load: widget.load,
          current: current,
          previous: _previous,
        );
      }
      if (!current()) return;
      if (!useModel && remember && widget.saveQuery != null) {
        await widget.saveQuery!(q);
        if (!current()) return;
      }
      if (useModel && remember && reply != null && widget.saveTurn != null) {
        await widget.saveTurn!(conversation, q, reply);
        if (!current()) return;
      }
      if (current()) {
        setState(() {
          _partial = null;
          while (_history.length >= 30) {
            _history.removeAt(0);
          }
          _history.add((q, answer));
          if (!useModel) _previous = RulesAssistant.intent(q) ?? _previous;
        });
      }
    } catch (_) {
      if (current()) {
        setState(() {
          _partial = null;
          _error =
              'No se pudo completar la consulta. Los fragmentos incompletos no se guardaron.';
        });
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  Future<void> _privateHistory({bool clear = false}) async {
    if (_busy || !widget.current() || widget.loadHistory == null) return;
    final epoch = ++_epoch;
    bool current() => mounted && epoch == _epoch && widget.current();
    setState(() => _busy = true);
    try {
      if (clear) {
        await widget.clearHistory!();
      }
      final rows = await widget.loadHistory!();
      if (current()) setState(() => _saved = rows);
    } catch (_) {
      if (current()) {
        setState(
          () => _error = 'No se pudo abrir o modificar tu historial privado.',
        );
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  Future<void> _conversations({bool remove = false, bool all = false}) async {
    if (_busy || !widget.current() || widget.loadConversations == null) return;
    final epoch = ++_epoch, selected = _conversation;
    bool current() => mounted && epoch == _epoch && widget.current();
    setState(() => _busy = true);
    try {
      if (remove) {
        if (!_confirmDelete) throw StateError('Confirmation required');
        await widget.deleteConversation!(all ? null : selected);
      }
      final rows = await widget.loadConversations!();
      if (!current()) return;
      setState(() {
        _savedTurns = rows;
        _confirmDelete = false;
        if (remove) {
          _conversation = newId();
          _history.clear();
          _previous = null;
          _partial = null;
        }
      });
    } catch (_) {
      if (current()) {
        setState(() => _error = 'No se pudo gestionar el historial privado.');
      }
    } finally {
      if (current()) setState(() => _busy = false);
    }
  }

  void _openConversation(String id) {
    if (_busy || !widget.current()) return;
    final rows = _savedTurns
        .where((t) => t.conversation == id)
        .toList()
        .reversed;
    setState(() {
      _conversation = id;
      _history.clear();
      _previous = null;
      _partial = null;
      _confirmDelete = false;
      for (final t in rows.take(30)) {
        _history.add((t.question, AssistantAnswer(t.answer, generated: true)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    final directModel = widget.ollama?.supported == true;
    final modelAvailable =
        directModel || widget.askRemote != null || widget.streamRemote != null;
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final controls = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AgroSectionHeader(
              eyebrow: 'ASISTENCIA INTELIGENTE',
              title: 'Inteligencia agrícola',
            ),
            const SizedBox(height: 8),
            const Text(
              'Consulta tus registros autorizados sin conexión. La orientación generativa es opcional y no accede a tu finca.',
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _generated && modelAvailable,
              onChanged: _busy || !modelAvailable
                  ? null
                  : (v) => setState(() {
                      _generated = v;
                      _consent = false;
                    }),
              title: const Text('Orientación generativa local'),
              subtitle: Text(
                modelAvailable
                    ? directModel
                          ? 'Modelo configurado; se verifica antes de cada consulta.'
                          : 'Servicio local HTTPS QA; requiere cuenta online y modelo revisado.'
                    : 'Modelo local no disponible en esta plataforma.',
              ),
            ),
            if (_generated && !directModel) ...[
              for (final pair in [
                (_server, 'Dirección HTTPS QA'),
                (_org, 'Organización online QA'),
                (_user, 'Usuario online QA'),
                (_secret, 'Contraseña online QA'),
                (_local, 'Contraseña local QA'),
              ])
                TextField(
                  controller: pair.$1,
                  enabled: !_busy,
                  obscureText:
                      identical(pair.$1, _secret) || identical(pair.$1, _local),
                  enableSuggestions: false,
                  autocorrect: false,
                  maxLength: 200,
                  decoration: InputDecoration(labelText: pair.$2),
                ),
              const Text(
                'La consulta se envía al servidor local. No incluyas datos privados. El servidor no recibe registros agrícolas. Solo recibe esta pregunta y, si lo autorizas por separado, hasta dos turnos generales breves.',
              ),
            ],
            if (_generated)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _consent,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _consent = v == true),
                title: const Text(
                  'Autorizo enviar esta pregunta al servicio local. No incluiré información privada.',
                ),
              ),
            if (_generated && widget.streamRemote != null)
              CheckboxListTile(
                value: _continueContext,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _continueContext = v == true),
                title: const Text(
                  'Incluir hasta dos turnos generales anteriores (pregunta y respuesta de hasta 1500 caracteres)',
                ),
                subtitle: const Text(
                  'No se envían respuestas basadas en registros agrícolas.',
                ),
              ),
            if (_generated &&
                widget.saveTurn != null &&
                widget.streamRemote != null)
              CheckboxListTile(
                value: _remember,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _remember = v == true),
                title: const Text(
                  'Guardar pregunta y respuesta completa en mi conversación privada',
                ),
                subtitle: const Text(
                  'Solo si el servicio confirma el final. Retención de hasta 30 turnos en 30 días, sin sincronización.',
                ),
              ),
            if (!_generated)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in [
                    'Actividades pendientes',
                    'Próximos riegos',
                    'Próximas cosechas',
                    'Existencias bajas',
                    'Parcelas',
                    'Cultivos',
                    'Actividades realizadas',
                    'Riegos vencidos',
                    'Pronóstico',
                  ])
                    ActionChip(
                      label: Text(q),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _input.text = q),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _input,
              enabled: !_busy,
              maxLength: 1000,
              minLines: 1,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Escribe una consulta',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            if (!_generated && widget.saveQuery != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _remember,
                onChanged: _busy
                    ? null
                    : (v) => setState(() => _remember = v == true),
                title: const Text(
                  'Guardar esta pregunta en mi historial cifrado',
                ),
                subtitle: const Text(
                  'Solo la pregunta, no respuestas ni datos de finca. Máximo 30 preguntas; se depuran las de más de 30 días al acceder.',
                ),
              ),
            FilledButton.icon(
              onPressed: _busy || (_generated && !_consent) ? null : _submit,
              icon: const Icon(Icons.send_outlined),
              label: const Text('Consultar'),
            ),
            if (_busy) ...[
              const LinearProgressIndicator(),
              TextButton(
                onPressed: () => setState(() {
                  _epoch++;
                  widget.ollama?.cancel();
                  _busy = false;
                  _consent = false;
                  _partial = null;
                  _continueContext = false;
                }),
                child: Text(
                  widget.streamRemote != null && _generated
                      ? 'Cancelar solicitud'
                      : 'Cancelar visualización',
                ),
              ),
            ],
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (widget.loadHistory != null) ...[
              OutlinedButton(
                onPressed: _busy ? null : () => _privateHistory(),
                child: const Text('Abrir historial privado'),
              ),
              for (final q in _saved)
                ListTile(
                  title: Text(q.question),
                  subtitle: Text(q.createdAt),
                  onTap: _busy
                      ? null
                      : () => setState(() {
                          _input.text = q.question;
                          _generated = false;
                          _remember = false;
                        }),
                ),
              if (widget.clearHistory != null)
                TextButton(
                  onPressed: _busy ? null : () => _privateHistory(clear: true),
                  child: const Text('Eliminar preguntas guardadas'),
                ),
              const Text(
                'Las preguntas guardadas se vuelven a consultar con los permisos actuales. Los respaldos cifrados anteriores pueden conservarlas.',
              ),
            ],
            if (widget.loadConversations != null) ...[
              OutlinedButton(
                onPressed: _busy ? null : () => _conversations(),
                child: const Text('Abrir conversaciones privadas'),
              ),
              for (final entry in {
                for (final t in _savedTurns.reversed) t.conversation: t,
              }.entries)
                ListTile(
                  title: Text(
                    entry.value.question,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${entry.value.model} · ${entry.value.createdAt}',
                  ),
                  selected: _conversation == entry.key,
                  onTap: _busy ? null : () => _openConversation(entry.key),
                ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _conversation = newId();
                        _history.clear();
                        _previous = null;
                        _partial = null;
                        _confirmDelete = false;
                      }),
                child: const Text('Nueva conversación'),
              ),
              if (widget.deleteConversation != null) ...[
                CheckboxListTile(
                  value: _confirmDelete,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _confirmDelete = v == true),
                  title: const Text(
                    'Confirmo eliminar del historial privado. Los respaldos anteriores pueden conservar copias.',
                  ),
                ),
                TextButton(
                  onPressed: !_busy && _confirmDelete
                      ? () => _conversations(remove: true)
                      : null,
                  child: const Text('Eliminar conversación seleccionada'),
                ),
                TextButton(
                  onPressed: !_busy && _confirmDelete
                      ? () => _conversations(remove: true, all: true)
                      : null,
                  child: const Text('Eliminar todas mis conversaciones'),
                ),
              ],
            ],
            TextButton(
              onPressed: () => setState(_invalidate),
              child: const Text('Borrar conversación de esta sesión'),
            ),
            if (widget.authorizeAttachment != null)
              AttachmentPanel(
                key: ValueKey((
                  widget.scope,
                  widget.libraryRevision?.call(),
                  'attachments',
                )),
                current: widget.current,
                authorize: widget.authorizeAttachment!,
                privateAuth: widget.privateAuth,
                privateSession: widget.privateSession,
                privateOrg: widget.scope,
                indexDocument: widget.indexAttachment,
                importProducers: widget.importProducers,
                importKinds: widget.importKinds,
                importParents: widget.importParents,
                importMapped: widget.importMapped,
              ),
            if (widget.searchDocuments != null)
              DocumentAssistantPanel(
                key: ValueKey((widget.scope, widget.libraryRevision?.call())),
                current: widget.current,
                search: widget.searchDocuments!,
              ),
          ],
        );
        final history = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Conversación de esta sesión',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (_history.isEmpty && _partial == null)
              const AgroEmptyState(message: 'Todavía no hay consultas.'),
            if (_partial != null)
              AgroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AgroStatusLabel(
                      label: 'Respuesta en progreso · aún no confirmada',
                      icon: Icons.timelapse,
                    ),
                    SelectableText(_partial!),
                  ],
                ),
              ),
            for (final (q, a) in _history) ...[
              AgroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Tu consulta', style: theme.textTheme.labelMedium),
                    const SizedBox(height: 6),
                    Text(q, style: theme.textTheme.titleMedium),
                    const Divider(),
                    AgroStatusLabel(
                      label: a.generated
                          ? 'Orientación generativa; puede contener errores.'
                          : 'Asistencia basada en reglas',
                      icon: a.generated
                          ? Icons.auto_awesome_outlined
                          : Icons.fact_check_outlined,
                    ),
                    const SizedBox(height: 8),
                    SelectableText(a.text),
                    for (final r in a.records)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(r.label),
                        subtitle: Text(
                          [
                            if (r.date != null)
                              MaterialLocalizations.of(
                                context,
                              ).formatShortDate(r.date!.toLocal()),
                            if (r.detail != null) r.detail!,
                          ].join(' · '),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
        return wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: controls),
                  const SizedBox(width: 24),
                  Expanded(child: history),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [controls, const SizedBox(height: 24), history],
              );
      },
    );
  }
}
