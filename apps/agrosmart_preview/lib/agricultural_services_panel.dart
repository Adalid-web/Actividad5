import 'package:material_ui/material_ui.dart';
import 'auth/local_auth.dart';
import 'auth/resource_access.dart';

/// Local, keyboard-focusable form; no external activity or permission dialog.
class AgriculturalServicesPanel extends StatefulWidget {
  final LocalAuth auth;
  final String org;
  final WorkspaceAccess access;
  final bool Function() current, begin;
  final VoidCallback end;
  final bool enabled;
  const AgriculturalServicesPanel({
    super.key,
    required this.auth,
    required this.org,
    required this.access,
    required this.current,
    required this.begin,
    required this.end,
    required this.enabled,
  });
  @override
  State<AgriculturalServicesPanel> createState() =>
      _AgriculturalServicesPanelState();
}

class _AgriculturalServicesPanelState extends State<AgriculturalServicesPanel> {
  final note = TextEditingController(),
      observation = TextEditingController(),
      password = TextEditingController(),
      dateInput = TextEditingController();
  List<ResourceSummary> crops = const [];
  List<IrrigationPlan>? plans;
  List<PlantObservation>? observations;
  String? crop, notice, cursor, removeId;
  IrrigationPlan? confirmation;
  String? confirmationAction;
  DateTime? due;
  IrrigationPlan? editing;
  String filter = 'scheduled';
  bool busy = false;
  bool get ready => widget.enabled && !busy && widget.current();
  bool allowed(String p) => widget.access.permissions.contains(p);
  @override
  void dispose() {
    note.dispose();
    observation.dispose();
    password.dispose();
    dateInput.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    if (!ready || !widget.begin()) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await work();
    } on FarmConflict {
      if (mounted && widget.current()) {
        setState(() {
          notice = 'El registro cambió. Actualiza la agenda.';
          plans = null;
          editing = null;
        });
      }
    } catch (_) {
      if (mounted && widget.current()) {
        setState(() {
          notice = 'No se pudo completar. Verifica los permisos y los datos.';
          plans = null;
          observations = null;
          crops = const [];
          crop = null;
          removeId = null;
        });
      }
    } finally {
      widget.end();
      if (mounted) {
        password.clear();
        setState(() => busy = false);
      }
    }
  }

  Future<void> loadCrops({String? after}) => run(() async {
    final items = await widget.auth.browseFarm(
      widget.org,
      ResourceKind.cropBatch,
      after: after,
    );
    if (mounted && widget.current()) {
      setState(() {
        crops = items;
        crop = null;
        cursor = after;
      });
    }
  });
  Future<void> loadPlans({IrrigationPlan? after}) => run(() async {
    final items = await widget.auth.irrigationPlans(
      widget.org,
      status: filter,
      after: after,
    );
    if (mounted && widget.current()) setState(() => plans = items);
  });
  Future<void> loadObservations({PlantObservation? after}) => run(() async {
    final items = await widget.auth.plantObservations(widget.org, after: after);
    if (mounted && widget.current()) {
      setState(() {
        observations = items;
        removeId = null;
      });
    }
  });
  DateTime? parseLocalDate() {
    final value = dateInput.text.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$').hasMatch(value)) {
      return null;
    }
    final d = DateTime.tryParse(value.replaceFirst(' ', 'T'));
    if (d == null ||
        d.year < 1900 ||
        d.year > 2200 ||
        d.toIso8601String().substring(0, 16) != value.replaceFirst(' ', 'T')) {
      return null;
    }
    return d;
  }

  Future<void> savePlan() async {
    final date = parseLocalDate(),
        selected = crop,
        item = editing,
        text = note.text;
    if (date == null ||
        !date.isAfter(DateTime.now()) ||
        (item == null && selected == null)) {
      setState(() => notice = 'Introduce fecha y hora futuras válidas.');
      return;
    }
    await run(() async {
      if (item == null) {
        await widget.auth.scheduleIrrigation(widget.org, selected!, date, text);
      } else {
        await widget.auth.changeIrrigation(
          widget.org,
          item.id,
          item.revision,
          'reschedule',
          date: date,
          note: text,
        );
      }
      if (mounted && widget.current()) {
        setState(() {
          notice = 'Agenda guardada localmente.';
          due = null;
          dateInput.clear();
          note.clear();
          editing = null;
          plans = null;
        });
      }
    });
  }

  Future<void> transition(IrrigationPlan p, String action) async {
    if (!ready) return;
    if (confirmation?.id != p.id || confirmationAction != action) {
      setState(() {
        confirmation = p;
        confirmationAction = action;
      });
      return;
    }
    setState(() {
      confirmation = null;
      confirmationAction = null;
    });
    await run(() async {
      await widget.auth.changeIrrigation(widget.org, p.id, p.revision, action);
      if (mounted && widget.current()) {
        setState(() {
          plans = null;
          editing = null;
          notice = 'Estado actualizado.';
        });
      }
    });
  }

  String dateLabel(String value) {
    final date = DateTime.parse(value).toLocal();
    return '${MaterialLocalizations.of(context).formatShortDate(date)} · ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    final create = allowed('activity.create');
    final theme = Theme.of(context);
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(),
          Semantics(
            header: true,
            child: Text(
              'Agenda de riegos y campo',
              style: theme.textTheme.titleLarge,
            ),
          ),
          const Text(
            'Agenda local. Los riegos completados se registran como actividades; las programaciones y observaciones no se sincronizan todavía.',
          ),
          if (create) ...[
            OutlinedButton(
              onPressed: ready ? () => loadCrops() : null,
              child: const Text('Seleccionar cultivo de una parcela'),
            ),
            for (final c in crops)
              ListTile(
                title: Text(c.label),
                selected: crop == c.id,
                onTap: ready ? () => setState(() => crop = c.id) : null,
              ),
            if (cursor != null)
              TextButton(
                onPressed: ready ? () => loadCrops() : null,
                child: const Text('Primeros cultivos'),
              ),
            if (crops.length == 50)
              TextButton(
                onPressed: ready ? () => loadCrops(after: crops.last.id) : null,
                child: const Text('Más cultivos'),
              ),
          ],
          if ((create && crop != null) || editing != null) ...[
            Text(
              editing == null
                  ? 'Programar riego'
                  : 'Reprogramar ${editing!.crop}',
              style: theme.textTheme.titleMedium,
            ),
            TextField(
              controller: dateInput,
              enabled: ready,
              maxLength: 16,
              decoration: const InputDecoration(
                labelText: 'Fecha y hora local (AAAA-MM-DD HH:mm)',
                hintText: '2027-01-15 08:30',
              ),
            ),
            TextField(
              controller: note,
              maxLength: 240,
              enabled: ready,
              decoration: const InputDecoration(
                labelText: 'Nota opcional del riego',
              ),
            ),
            FilledButton(
              onPressed: ready ? savePlan : null,
              child: Text(editing == null ? 'Programar' : 'Guardar cambios'),
            ),
            if (editing != null)
              TextButton(
                onPressed: ready
                    ? () => setState(() {
                        editing = null;
                        due = null;
                        dateInput.clear();
                        note.clear();
                      })
                    : null,
                child: const Text('Cancelar edición'),
              ),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final e in const {
                'scheduled': 'Pendientes',
                'completed': 'Realizados',
                'cancelled': 'Cancelados',
                'all': 'Todos',
              }.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: filter == e.key,
                  onSelected: ready
                      ? (_) => setState(() {
                          filter = e.key;
                          plans = null;
                        })
                      : null,
                ),
            ],
          ),
          OutlinedButton(
            onPressed: ready ? () => loadPlans() : null,
            child: const Text('Consultar agenda'),
          ),
          if (plans?.isEmpty == true)
            const Text('No hay registros visibles para este filtro.'),
          for (final p in plans ?? const <IrrigationPlan>[])
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.crop, style: theme.textTheme.titleMedium),
                    Text(dateLabel(p.scheduledAt)),
                    Text(
                      p.status == 'scheduled'
                          ? (DateTime.parse(
                                  p.scheduledAt,
                                ).isBefore(DateTime.now())
                                ? 'Pendiente vencido'
                                : 'Programado')
                          : p.status == 'completed'
                          ? 'Realizado'
                          : 'Cancelado',
                    ),
                    if (p.note.isNotEmpty) Text(p.note),
                    if (p.status == 'scheduled')
                      Wrap(
                        spacing: 8,
                        children: [
                          if (allowed('activity.update'))
                            TextButton(
                              onPressed: ready
                                  ? () => setState(() {
                                      editing = p;
                                      due = DateTime.parse(
                                        p.scheduledAt,
                                      ).toLocal();
                                      dateInput.text = due!
                                          .toIso8601String()
                                          .substring(0, 16)
                                          .replaceFirst('T', ' ');
                                      note.text = p.note;
                                    })
                                  : null,
                              child: const Text('Reprogramar'),
                            ),
                          if (create)
                            TextButton(
                              onPressed: ready
                                  ? () => transition(p, 'complete')
                                  : null,
                              child: const Text('Marcar realizado'),
                            ),
                          if (allowed('activity.cancel'))
                            TextButton(
                              onPressed: ready
                                  ? () => transition(p, 'cancel')
                                  : null,
                              child: const Text('Cancelar riego'),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          if (confirmation != null) ...[
            Text(
              confirmationAction == 'complete'
                  ? 'Confirma que el riego realmente se realizó ahora.'
                  : 'Confirma cancelar la programación; se conserva el historial.',
            ),
            FilledButton(
              onPressed: ready
                  ? () => transition(confirmation!, confirmationAction!)
                  : null,
              child: const Text('Confirmar'),
            ),
            TextButton(
              onPressed: ready
                  ? () => setState(() {
                      confirmation = null;
                      confirmationAction = null;
                    })
                  : null,
              child: const Text('Volver'),
            ),
          ],
          if (plans?.length == 50)
            TextButton(
              onPressed: ready ? () => loadPlans(after: plans!.last) : null,
              child: const Text('Más riegos'),
            ),
          const Divider(),
          Semantics(
            header: true,
            child: Text(
              'Observaciones de plantas',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const Text(
            'Anotaciones del usuario, no diagnósticos neuronales. Se guardan en la base cifrada de este dispositivo.',
          ),
          if (create && crop != null) ...[
            TextField(
              controller: observation,
              enabled: ready,
              maxLength: 1000,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Observación de campo',
              ),
            ),
            FilledButton(
              onPressed: ready
                  ? () => run(() async {
                      await widget.auth.recordPlantObservation(
                        widget.org,
                        crop!,
                        observation.text,
                      );
                      if (mounted && widget.current()) {
                        setState(() {
                          observation.clear();
                          observations = null;
                          notice = 'Observación guardada.';
                        });
                      }
                    })
                  : null,
              child: const Text('Guardar observación'),
            ),
          ],
          OutlinedButton(
            onPressed: ready ? () => loadObservations() : null,
            child: const Text('Consultar historial de observaciones'),
          ),
          if (observations?.isEmpty == true)
            const Text('Sin observaciones visibles.'),
          for (final o in observations ?? const <PlantObservation>[])
            ListTile(
              title: Text(o.crop),
              subtitle: Text('${dateLabel(o.observedAt)}\n${o.note}'),
              trailing: widget.access.roles.contains('Owner')
                  ? IconButton(
                      tooltip: 'Eliminar observación del historial actual',
                      onPressed: ready
                          ? () => setState(() => removeId = o.id)
                          : null,
                      icon: const Icon(Icons.delete_outline),
                    )
                  : null,
            ),
          if (observations?.length == 50)
            TextButton(
              onPressed: ready
                  ? () => loadObservations(after: observations!.last)
                  : null,
              child: const Text('Más observaciones'),
            ),
          if (removeId != null) ...[
            const Text(
              'La eliminación del historial actual no elimina copias cifradas anteriores.',
            ),
            TextField(
              controller: password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Confirma contraseña local',
              ),
            ),
            FilledButton(
              onPressed: ready
                  ? () => run(() async {
                      await widget.auth.removePlantObservation(
                        widget.org,
                        removeId!,
                        password.text,
                      );
                      if (mounted && widget.current()) {
                        setState(() {
                          removeId = null;
                          observations = null;
                          notice =
                              'Observación eliminada del historial actual.';
                        });
                      }
                    })
                  : null,
              child: const Text('Confirmar eliminación'),
            ),
            TextButton(
              onPressed: ready
                  ? () => setState(() {
                      removeId = null;
                      password.clear();
                    })
                  : null,
              child: const Text('Volver'),
            ),
          ],
          if (busy) const LinearProgressIndicator(),
          if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        ],
      ),
    );
  }
}
