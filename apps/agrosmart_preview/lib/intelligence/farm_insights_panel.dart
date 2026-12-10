import 'package:material_ui/material_ui.dart';
import '../ui/agro_design.dart';
import '../auth/local_auth.dart';
import '../auth/resource_access.dart';
import 'farm_insights.dart';
import 'supply_insights.dart';
import 'plot_map_panel.dart';
import 'desktop_worker.dart';
import 'private_reminder.dart';
import '../build_capabilities.dart';

/// Real repository reads; no mock metrics. On TV and desktop, focus traverses
/// visual groups; no gesture-only control. Parent owns session and busy gate.
class FarmInsightsPanel extends StatefulWidget {
  final LocalAuth auth;
  final String org;
  final WorkspaceAccess access;
  final bool enabled;
  final bool Function() current, begin;
  final VoidCallback end;
  const FarmInsightsPanel({
    super.key,
    required this.auth,
    required this.org,
    required this.access,
    required this.enabled,
    required this.current,
    required this.begin,
    required this.end,
  });
  @override
  State<FarmInsightsPanel> createState() => _FarmInsightsPanelState();
}

class _FarmInsightsPanelState extends State<FarmInsightsPanel> {
  final lat = TextEditingController(),
      lon = TextEditingController(),
      server = TextEditingController(),
      user = TextEditingController(),
      organization = TextEditingController(),
      secret = TextEditingController(),
      local = TextEditingController();
  List<ResourceSummary> crops = const [];
  List<FarmStock> supplies = const [];
  List<ActivityReviewFlag>? flags;
  List<String>? alerts;
  String? selectedSupply;
  SupplyProjection? projection;
  HarvestEstimate? estimate;
  SavedFarmForecast? weather;
  String? selected, notice;
  bool busy = false,
      consent = false,
      mlConsent = false,
      reminderConsent = false;
  int reminderSlot = 0, reminderDays = 0;
  final mlWorker = LocalComputeWorker();
  Map<String, Object?>? supplyMl, harvestMl;
  final modelRuns = <bool, List<FarmModelRun>>{};
  final sampleCounts = <bool, int>{};
  final historical = <bool, FarmModelRun>{};
  bool saveMl = false;
  String? deleteRun;
  final activated = <bool, Map<String, Object?>>{};
  final activeSelections = <bool, Map<String, Object?>?>{};
  void clearModelState() {
    activeSelections.clear();
    activated.clear();
    modelRuns.clear();
    sampleCounts.clear();
    historical.clear();
    saveMl = false;
    deleteRun = null;
  }

  bool get ready => !busy && widget.enabled && widget.current();
  @override
  void dispose() {
    mlWorker.cancel();
    for (final c in [lat, lon, server, user, organization, secret, local]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<void> Function() f) async {
    if (!ready || !widget.begin()) return;
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await f();
    } catch (_) {
      if (mounted && widget.current()) {
        setState(
          () => notice =
              'No fue posible completar la consulta. Revisa permisos, datos y servicio.',
        );
      }
    } finally {
      widget.end();
      if (mounted) {
        secret.clear();
        local.clear();
        setState(() => busy = false);
      }
    }
  }

  Future<void> listCrops({String? after}) => run(() async {
    final rows = await widget.auth.browseFarm(
      widget.org,
      ResourceKind.cropBatch,
      after: after,
    );
    if (mounted && widget.current()) {
      setState(() {
        crops = rows;
        selected = null;
        estimate = null;
        harvestMl = null;
        clearModelState();
      });
    }
  });
  Future<void> calculate() => run(() async {
    final crop = selected;
    if (crop == null) return;
    final e = await widget.auth.harvestEstimate(widget.org, crop);
    if (mounted && widget.current() && crop == selected) {
      setState(() => estimate = e);
    }
  });
  Future<void> readWeather() => run(() async {
    final v = await widget.auth.cachedWeather(widget.org);
    if (mounted && widget.current()) {
      setState(() {
        weather = v;
        notice = v == null ? 'No hay pronóstico guardado.' : null;
        if (v != null) {
          lat.text = v.latitude;
          lon.text = v.longitude;
        }
      });
    }
  });
  Future<void> refresh() => run(() async {
    final a = double.tryParse(lat.text.replaceAll(',', '.')),
        b = double.tryParse(lon.text.replaceAll(',', '.'));
    if (a == null || b == null) throw const FormatException();
    final allow = consent, p = secret.text, l = local.text;
    secret.clear();
    local.clear();
    setState(() => consent = false);
    final v = await widget.auth.refreshWeather(
      widget.org,
      latitude: a,
      longitude: b,
      server: server.text,
      onlineUser: user.text,
      onlineOrganization: organization.text,
      onlinePassword: p,
      localPassword: l,
      consent: allow,
    );
    if (mounted && widget.current()) setState(() => weather = v);
  });
  Future<void> listSupplies({String? after}) => run(() async {
    final rows = await widget.auth.farmStock(widget.org, afterId: after);
    if (mounted && widget.current()) {
      setState(() {
        supplies = rows;
        selectedSupply = null;
        projection = null;
        supplyMl = null;
        clearModelState();
      });
    }
  });
  Future<void> project() => run(() async {
    final id = selectedSupply;
    if (id == null) return;
    final result = await widget.auth.supplyProjection(widget.org, id);
    if (mounted && widget.current() && id == selectedSupply) {
      setState(() => projection = result);
    }
  });
  Future<void> learn(bool harvest) => run(() async {
    final session = widget.auth.session,
        id = harvest ? selected : selectedSupply;
    if (session == null || id == null || !mlConsent) return;
    final persist = saveMl && modelRegistryEnabled;
    setState(() {
      mlConsent = false;
      saveMl = false;
      activated.remove(harvest);
      historical.remove(harvest);
      modelRuns.remove(harvest);
      if (harvest) {
        harvestMl = null;
      } else {
        supplyMl = null;
      }
    });
    final answer = await widget.auth.trainFarmProjection(
      widget.org,
      id,
      harvest: harvest,
      consent: true,
      worker: mlWorker,
      expected: session,
      saveEvaluation: persist,
    );
    if (mounted &&
        widget.current() &&
        id == (harvest ? selected : selectedSupply)) {
      setState(() {
        if (harvest) {
          harvestMl = answer;
        } else {
          supplyMl = answer;
        }
      });
    }
  });
  Future<void> loadModelRuns(bool harvest, {String? remove}) => run(() async {
    final session = widget.auth.session,
        id = harvest ? selected : selectedSupply;
    if (session == null || id == null) return;
    if (remove != null) {
      await widget.auth.deleteFarmModelRun(
        widget.org,
        id,
        remove,
        harvest: harvest,
        expected: session,
      );
    }
    final rows = await widget.auth.farmModelRuns(
      widget.org,
      id,
      harvest: harvest,
      expected: session,
    );
    final active = await widget.auth.activeFarmModel(
      widget.org,
      id,
      harvest: harvest,
      expected: session,
    );
    if (mounted &&
        widget.current() &&
        id == (harvest ? selected : selectedSupply)) {
      setState(() {
        modelRuns[harvest] = rows;
        activeSelections[harvest] = active;
        activated.remove(harvest);
        historical.remove(harvest);
        deleteRun = null;
      });
    }
  });
  Future<void> activateSaved(
    bool harvest, {
    bool persist = false,
    bool useActive = false,
  }) => run(() async {
    final session = widget.auth.session,
        id = harvest ? selected : selectedSupply,
        version = useActive
            ? (activeSelections[harvest]?['id'] as String?)
            : historical[harvest]?.id;
    if (session == null || id == null || version == null || !mlConsent) return;
    setState(() {
      mlConsent = false;
      activated.remove(harvest);
    });
    final result = await widget.auth.replayFarmModelRun(
      widget.org,
      id,
      version,
      harvest: harvest,
      consent: true,
      worker: mlWorker,
      expected: session,
      persist: persist,
      requireActive: useActive,
    );
    final active = await widget.auth.activeFarmModel(
      widget.org,
      id,
      harvest: harvest,
      expected: session,
    );
    // Stale artifacts never issue a new prediction. Read the existing
    // authorized descriptive reference independently of the old worker report.
    HarvestEstimate? fallbackHarvest;
    SupplyProjection? fallbackSupply;
    if (result['status'] == 'stale') {
      if (harvest) {
        fallbackHarvest = await widget.auth.harvestEstimate(widget.org, id);
      } else {
        fallbackSupply = await widget.auth.supplyProjection(widget.org, id);
      }
    }
    if (mounted &&
        widget.current() &&
        identical(widget.auth.session, session) &&
        id == (harvest ? selected : selectedSupply)) {
      setState(() {
        activated[harvest] = result;
        activeSelections[harvest] = active;
        if (result['status'] == 'stale') {
          if (harvest) {
            estimate = fallbackHarvest;
          } else {
            projection = fallbackSupply;
          }
        }
      });
    }
  });
  Future<void> clearActive(bool harvest) => run(() async {
    final session = widget.auth.session,
        id = harvest ? selected : selectedSupply;
    if (session == null || id == null) return;
    await widget.auth.clearActiveFarmModel(
      widget.org,
      id,
      harvest: harvest,
      expected: session,
    );
    if (mounted && widget.current()) {
      setState(() {
        activeSelections[harvest] = null;
        activated.remove(harvest);
      });
    }
  });
  Future<void> countSamples(bool harvest) => run(() async {
    final session = widget.auth.session,
        id = harvest ? selected : selectedSupply;
    if (session == null || id == null) return;
    final n = await widget.auth.farmTrainingSamples(
      widget.org,
      id,
      harvest: harvest,
      expected: session,
    );
    if (mounted &&
        widget.current() &&
        id == (harvest ? selected : selectedSupply)) {
      setState(() => sampleCounts[harvest] = n);
    }
  });
  Widget mlCard(bool harvest) {
    final answer = harvest ? harvestMl : supplyMl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const Text(
          'Aprendizaje local QA: evaluación temporal progresiva y comparación con la mediana. Los datos no se transmiten. Las versiones guardadas son privadas y no se activan automáticamente.',
        ),
        OutlinedButton(
          onPressed: ready && (harvest ? selected : selectedSupply) != null
              ? () => countSamples(harvest)
              : null,
          child: const Text('Comprobar datos históricos disponibles'),
        ),
        if (sampleCounts.containsKey(harvest))
          Text(
            '${sampleCounts[harvest]} observaciones comparables; se requieren al menos 40 y variación suficiente.',
          ),
        CheckboxListTile(
          value: mlConsent,
          onChanged: ready
              ? (v) => setState(() => mlConsent = v == true)
              : null,
          title: const Text(
            'Autorizo el análisis local de cantidades históricas del recurso seleccionado.',
          ),
        ),
        if (modelRegistryEnabled)
          CheckboxListTile(
            value: saveMl,
            onChanged: ready ? (v) => setState(() => saveMl = v == true) : null,
            title: const Text(
              'Conservar versión privada, parámetros y métricas de esta evaluación',
            ),
          ),
        FilledButton(
          onPressed:
              ready &&
                  mlConsent &&
                  (harvest ? selected : selectedSupply) != null
              ? () => learn(harvest)
              : null,
          child: const Text('Entrenar y comparar'),
        ),
        if (busy)
          TextButton(
            onPressed: mlWorker.cancel,
            child: const Text('Cancelar cálculo local'),
          ),
        if (answer != null) ...[
          if (answer['status'] == 'insufficient_history')
            const Text(
              'No hay suficientes observaciones comparables. Se conserva la referencia histórica.',
            )
          else ...[
            Text(
              'Modelo seleccionado: ${answer['selected']} · ${answer['samples']} observaciones',
            ),
            Text(
              'Estimación: ${(answer['prediction'] as num).toStringAsFixed(2)} ${harvest ? 'kg' : 'unidades del insumo'}',
            ),
            Text(
              'Rango orientativo por error histórico: ${(answer['range_low'] as num).toStringAsFixed(2)}–${(answer['range_high'] as num).toStringAsFixed(2)}. No es intervalo de confianza.',
            ),
            if (answer['stock_risk'] == 'possible_shortage')
              const Text('Revisar posible insuficiencia de existencias.'),
            if (answer['recent_pattern_review'] == true)
              const Text(
                'Patrón reciente atípico para revisión; no implica fraude ni error.',
              ),
            if (answer['validation_folds'] is List)
              Text(
                'Ventanas progresivas: ${(answer['validation_folds'] as List).length} · prueba final independiente.',
              ),
            if (answer['selected'] == 'median')
              const Text(
                'Ningún modelo alternativo superó el criterio de aceptación; se mantiene la referencia.',
              ),
            AgroChartCard(
              title: 'Error absoluto medio · menor es mejor',
              values: {
                for (final e in (answer['holdout'] as Map).entries)
                  if (e.key is String &&
                      e.value is Map &&
                      e.value['mae'] is num &&
                      (e.value['mae'] as num).isFinite &&
                      (e.value['mae'] as num) >= 0)
                    e.key as String: e.value['mae'] as num,
              },
            ),
            for (final e in (answer['holdout'] as Map).entries)
              Text(
                '${e.key}: MAE ${(e.value['mae'] as num).toStringAsFixed(3)} · RMSE ${(e.value['rmse'] as num).toStringAsFixed(3)} (evaluación temporal)',
              ),
          ],
        ],
        if (modelRegistryEnabled) ...[
          OutlinedButton(
            onPressed: ready && (harvest ? selected : selectedSupply) != null
                ? () => loadModelRuns(harvest)
                : null,
            child: const Text('Abrir versiones privadas'),
          ),
          if (modelRuns[harvest]?.isEmpty == true)
            const Text('Sin evaluaciones guardadas para este recurso.'),
          for (final run in modelRuns[harvest] ?? const <FarmModelRun>[])
            ListTile(
              title: Text('${run.report['selected']} · ${run.createdAt}'),
              subtitle: Text(
                '${run.report['samples']} observaciones · huella ${run.datasetSha.substring(0, 12)}',
              ),
              selected: historical[harvest]?.id == run.id,
              onTap: ready
                  ? () => setState(() {
                      historical[harvest] = run;
                      activated.remove(harvest);
                    })
                  : null,
              trailing: IconButton(
                tooltip: 'Preparar eliminación',
                onPressed: ready
                    ? () => setState(() => deleteRun = run.id)
                    : null,
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          if (historical[harvest] != null) ...[
            const Text(
              'Evaluación histórica, no una predicción actual ni un modelo activo.',
            ),
            Text(
              'Estimación histórica: ${historical[harvest]!.report['prediction']}',
            ),
            for (final e
                in (historical[harvest]!.report['holdout'] as Map).entries)
              Text('${e.key}: MAE ${e.value['mae']}'),
          ],
          if (historical[harvest] != null)
            OutlinedButton(
              onPressed: ready && mlConsent
                  ? () => activateSaved(harvest)
                  : null,
              child: const Text(
                'Verificar y utilizar versión en esta consulta',
              ),
            ),
          if (historical[harvest] != null)
            OutlinedButton(
              onPressed: ready && mlConsent
                  ? () => activateSaved(harvest, persist: true)
                  : null,
              child: const Text('Verificar y seleccionar como modelo activo'),
            ),
          if (activeSelections[harvest] != null) ...[
            Text(
              'Selección guardada: ${activeSelections[harvest]!["activated_at"]} · ${activeSelections[harvest]!["status"] == "stale" ? "requiere nueva evaluación" : "verificación actual requerida"}',
            ),
            OutlinedButton(
              onPressed:
                  ready &&
                      mlConsent &&
                      activeSelections[harvest]!["status"] != "stale"
                  ? () => activateSaved(harvest, useActive: true)
                  : null,
              child: const Text('Consultar modelo activo'),
            ),
            TextButton(
              onPressed: ready ? () => clearActive(harvest) : null,
              child: const Text('Desactivar selección'),
            ),
          ],
          if (activated[harvest] != null)
            Text(
              activated[harvest]!['status'] == 'stale'
                  ? 'Datos o permisos cambiaron: la evaluación ya no es vigente. Entrena de nuevo.'
                  : 'Versión comprobada para esta consulta: ${activated[harvest]!["selected"]} · estimación ${(activated[harvest]!["prediction"] as num).toStringAsFixed(2)}. La selección persistente no evita la reevaluación de datos.',
            ),
          if (activated[harvest]?['status'] == 'stale')
            Text(
              harvest
                  ? (estimate?.medianKg == null
                        ? 'Referencia histórica: datos insuficientes.'
                        : 'Referencia descriptiva actual: ${estimate!.medianKg!.toStringAsFixed(2)} kg.')
                  : (projection?.expected14Days == null
                        ? 'Referencia histórica: datos insuficientes.'
                        : 'Referencia descriptiva para 14 días: ${projection!.expected14Days!.toStringAsFixed(2)} ${projection!.unit}.'),
            ),
          if (activated[harvest]?['monitoring'] case final Map m)
            Text(
              'Ventanas posteriores: ${m["windows"]} · MAE del modelo: ${m["mean_absolute_error"]} · MAE de la referencia: ${m["reference_mae"]}. ${m["degradation_flag"] == true ? "Señal de degradación operativa: utiliza la referencia y reentrena." : "Sin evidencia suficiente para afirmar degradación estadística; la versión sigue obsoleta."}',
            ),
          if (deleteRun != null &&
              (modelRuns[harvest] ?? []).any((r) => r.id == deleteRun))
            FilledButton(
              onPressed: ready
                  ? () => loadModelRuns(harvest, remove: deleteRun)
                  : null,
              child: const Text('Confirmar eliminación de la versión privada'),
            ),
        ],
      ],
    );
  }

  Widget supplyCard() {
    final p = projection;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Inventario predictivo',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Text(
              'Consumos efectivos de ocho ventanas de siete días UTC completas. No se incluyen ajustes ni consumos revertidos. Requiere registros anteriores al período y cuatro semanas con consumo. No presupone que el historial sea completo.',
            ),
            OutlinedButton(
              onPressed: ready ? () => listSupplies() : null,
              child: const Text('Cargar insumos'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in supplies)
                  ChoiceChip(
                    label: Text(s.name),
                    selected: s.id == selectedSupply,
                    onSelected: ready
                        ? (_) => setState(() {
                            selectedSupply = s.id;
                            projection = null;
                            supplyMl = null;
                            clearModelState();
                          })
                        : null,
                  ),
              ],
            ),
            if (supplies.length == 50)
              TextButton(
                onPressed: ready
                    ? () => listSupplies(after: supplies.last.id)
                    : null,
                child: const Text('Siguiente página'),
              ),
            FilledButton(
              onPressed: ready && selectedSupply != null ? project : null,
              child: const Text('Analizar consumo'),
            ),
            if (p != null)
              Semantics(
                liveRegion: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Existencia registrada: ${(p.stock / 1000).toStringAsFixed(3)} ${p.unit}',
                    ),
                    Text('${p.active}/8 semanas con consumo registrado'),
                    if (p.expected14Days == null)
                      const Text(
                        'Historial insuficiente; no se proyecta consumo.',
                      )
                    else ...[
                      Text(
                        'Referencia de 14 días: ${p.expected14Days!.toStringAsFixed(3)} ${p.unit}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Rango histórico semanal × 2: ${p.observedLow14Days!.toStringAsFixed(3)}–${p.observedHigh14Days!.toStringAsFixed(3)} ${p.unit}. No es intervalo de confianza.',
                      ),
                      if (p.projectedShortfall)
                        const Text(
                          'Revisar existencias: inferiores a la referencia de consumo.',
                        ),
                      if (p.unusualConsumption)
                        const Text(
                          'Revisar consumo reciente: supera el máximo anterior y el doble de la mediana previa.',
                        ),
                      const Text(
                        'No calcula compras ni considera entregas, actividades futuras, estacionalidad o reservas no registradas.',
                      ),
                    ],
                  ],
                ),
              ),
            if (desktopWorkerSupported) mlCard(false),
          ],
        ),
      ),
    );
  }

  Widget anomalyCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Revisión de actividades',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Posibles duplicados de los últimos 30 días: mismo cultivo, tipo, hora y medición. No implica error y no elimina registros.',
          ),
          OutlinedButton(
            onPressed: ready
                ? () => run(() async {
                    final rows = await widget.auth.activityReviewFlags(
                      widget.org,
                    );
                    if (mounted && widget.current()) {
                      setState(() => flags = rows);
                    }
                  })
                : null,
            child: const Text('Buscar coincidencias'),
          ),
          if (flags?.isEmpty == true)
            const Text(
              'No se encontraron coincidencias en el alcance consultado.',
            ),
          for (final f in flags ?? const <ActivityReviewFlag>[])
            ListTile(
              title: Text('${f.crop} · ${f.count} registros'),
              subtitle: Text('${f.type} · ${f.date}'),
            ),
          if (flags?.length == 50)
            const Text('Se muestran las primeras 50 coincidencias.'),
        ],
      ),
    ),
  );
  Future<void> refreshAlerts() => run(() async {
    final now = DateTime.now(), items = <String>[];
    if (widget.access.permissions.contains('activity.read')) {
      final plans = await widget.auth.irrigationPlans(widget.org);
      for (final p in plans) {
        final when = DateTime.tryParse(p.scheduledAt);
        if (when != null && when.isBefore(now.add(const Duration(hours: 24)))) {
          items.add(
            '${when.isBefore(now) ? "Riego vencido" : "Riego próximo"}: ${p.crop} · ${when.toLocal()}',
          );
        }
      }
      if (plans.length == 50) {
        items.add('Agenda: primeras 50 tareas autorizadas; puede haber más.');
      }
    }
    if (widget.access.permissions.contains('crop.read')) {
      items.addAll(await widget.auth.farmUpcomingHarvestAlerts(widget.org));
    }
    final w = await widget.auth.cachedWeather(widget.org);
    if (w != null && w.forecast.fresh(now)) {
      final today = now.toIso8601String().substring(0, 10);
      for (final d in w.forecast.days) {
        if (d.day.compareTo(today) >= 0 && d.screening().isNotEmpty) {
          items.add(
            'Revisión meteorológica ${d.day}: ${d.screening().join(', ')}',
          );
        }
      }
    }
    if (mounted && widget.current()) {
      setState(() => alerts = List.unmodifiable(items));
    }
  });
  Future<void> scheduleReminder() => run(() async {
    if (!reminderConsent) return;
    final session = widget.auth.session;
    if (session == null) return;
    // Re-read permissions and source data, rather than trusting an old UI list.
    final now = DateTime.now();
    final plans = widget.access.permissions.contains('activity.read')
        ? await widget.auth.irrigationPlans(widget.org)
        : <IrrigationPlan>[];
    final dates =
        plans
            .map((p) => DateTime.tryParse(p.scheduledAt))
            .whereType<DateTime>()
            .where((d) => d.isBefore(now.add(const Duration(days: 7))))
            .toList()
          ..sort();
    final harvests = widget.access.permissions.contains('crop.read')
        ? await widget.auth.farmUpcomingHarvestAlerts(widget.org)
        : <String>[];
    final w = await widget.auth.cachedWeather(widget.org);
    final weatherRisk =
        w != null &&
        w.forecast.fresh(now) &&
        w.forecast.days.any((d) => d.screening().isNotEmpty);
    if (!identical(widget.auth.session, session) || !widget.current()) {
      throw const AuthDenied();
    }
    if (dates.isEmpty && harvests.isEmpty && !weatherRisk) {
      if (mounted) {
        setState(
          () => notice = 'No hay alertas próximas autorizadas para programar.',
        );
      }
      return;
    }
    final earliest = dates.isEmpty
        ? now.add(const Duration(hours: 1))
        : dates.first;
    final when = earliest.isAfter(now.add(const Duration(minutes: 2)))
        ? earliest
        : now.add(const Duration(minutes: 2));
    // The permission dialog may invalidate the session. Never schedule after lock.
    if (!await PrivateReminder.permission() ||
        !widget.current() ||
        !identical(widget.auth.session, session)) {
      throw const AuthDenied();
    }
    final ok = await PrivateReminder.schedule(
      when,
      slot: reminderSlot,
      days: reminderDays,
    );
    if (mounted && widget.current()) {
      setState(() {
        reminderConsent = false;
        notice = ok
            ? 'Recordatorio genérico solicitado al sistema. La entrega puede retrasarse.'
            : 'No se pudo programar.';
      });
    }
  });
  Widget alertCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Centro de alertas',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const Text(
            'Consulta en primer plano. Riegos vencidos y próximos 24 h, cosechas previstas en siete días y pronóstico vigente. No se muestran notificaciones fuera de sesión.',
          ),
          OutlinedButton(
            onPressed: ready ? refreshAlerts : null,
            child: const Text('Actualizar alertas autorizadas'),
          ),
          if (alerts?.isEmpty == true)
            const Text('Sin alertas en el alcance consultado.'),
          for (final a in alerts ?? const <String>[])
            ListTile(leading: const Icon(Icons.info_outline), title: Text(a)),
          const Text(
            'Las alertas de existencias se consultan en Inventario predictivo. No se consulta la base de datos en segundo plano.',
          ),
          if (PrivateReminder.supported) ...[
            CheckboxListTile(
              value: reminderConsent,
              onChanged: ready
                  ? (v) => setState(() => reminderConsent = v == true)
                  : null,
              title: const Text(
                'Permitir recordatorios genéricos del dispositivo, sin nombres ni detalles agrícolas.',
              ),
            ),
            if (PrivateReminder.multiple) ...[
              const Text(
                'Ocho espacios compartidos por esta instalación. El espacio seleccionado se reemplaza al guardar. La recurrencia usa intervalos UTC durante un máximo de 30 días, sin ajustar la hora por cambios de zona.',
              ),
              DropdownButtonFormField<int>(
                initialValue: reminderSlot,
                decoration: const InputDecoration(
                  labelText: 'Espacio del recordatorio',
                ),
                items: [
                  for (var i = 0; i < 8; i++)
                    DropdownMenuItem(value: i, child: Text('Espacio ${i + 1}')),
                ],
                onChanged: ready
                    ? (v) => setState(() => reminderSlot = v ?? 0)
                    : null,
              ),
              DropdownButtonFormField<int>(
                initialValue: reminderDays,
                decoration: const InputDecoration(labelText: 'Recurrencia'),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Una vez')),
                  DropdownMenuItem(value: 1, child: Text('Cada 24 horas UTC')),
                  DropdownMenuItem(value: 7, child: Text('Cada 7 días UTC')),
                ],
                onChanged: ready
                    ? (v) => setState(() => reminderDays = v ?? 0)
                    : null,
              ),
            ],
            FilledButton(
              onPressed: ready && reminderConsent ? scheduleReminder : null,
              child: const Text('Programar recordatorio próximo'),
            ),
            OutlinedButton(
              onPressed: ready
                  ? () => run(() async {
                      await PrivateReminder.cancel(slot: reminderSlot);
                      if (mounted && widget.current()) {
                        setState(() => notice = 'Recordatorio cancelado.');
                      }
                    })
                  : null,
              child: const Text('Cancelar recordatorio'),
            ),
            if (PrivateReminder.multiple)
              TextButton(
                onPressed: ready
                    ? () => run(() async {
                        await PrivateReminder.cancelAll();
                        if (mounted && widget.current()) {
                          setState(
                            () => notice =
                                'Todos los recordatorios del dispositivo fueron cancelados.',
                          );
                        }
                      })
                    : null,
                child: const Text('Cancelar todos los espacios'),
              ),
          ],
        ],
      ),
    ),
  );
  Widget field(
    TextEditingController c,
    String label, {
    bool password = false,
    bool coordinate = false,
  }) => TextField(
    controller: c,
    enabled: ready,
    obscureText: password,
    enableSuggestions: !password,
    autocorrect: !password,
    keyboardType: coordinate
        ? const TextInputType.numberWithOptions(decimal: true, signed: true)
        : TextInputType.text,
    maxLength: password ? 128 : 200,
    decoration: InputDecoration(labelText: label),
  );
  Widget harvestCard() {
    final e = estimate;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Estimación de cosecha',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Text(
              'Mediana de hasta 20 ciclos finalizados, del mismo cultivo, variedad y parcela. Solo ciclos marcados finalizados con cantidades registradas en kg; pueden faltar mediciones. No sustituye una estimación agronómica.',
            ),
            OutlinedButton(
              onPressed: ready ? () => listCrops() : null,
              child: const Text('Cargar cultivos'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in crops)
                  ChoiceChip(
                    label: Text(c.label),
                    selected: selected == c.id,
                    onSelected: ready
                        ? (_) => setState(() {
                            selected = c.id;
                            estimate = null;
                            harvestMl = null;
                            clearModelState();
                          })
                        : null,
                  ),
              ],
            ),
            if (crops.length == 50)
              TextButton(
                onPressed: ready ? () => listCrops(after: crops.last.id) : null,
                child: const Text('Siguiente página'),
              ),
            FilledButton(
              onPressed: ready && selected != null ? calculate : null,
              child: const Text('Calcular referencia histórica'),
            ),
            if (e != null)
              Semantics(
                liveRegion: true,
                child: e.medianKg == null
                    ? Text(
                        'Datos comparables insuficientes (${e.samples}/3). No se genera una estimación.',
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${e.medianKg!.toStringAsFixed(1)} kg',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          Text('Mediana histórica · ${e.samples} ciclos'),
                          Text(
                            'Rango observado: ${e.minKg!.toStringAsFixed(1)}–${e.maxKg!.toStringAsFixed(1)} kg',
                          ),
                          const Text(
                            'No es un intervalo de confianza. La superficie histórica, el clima y el manejo pueden haber cambiado.',
                          ),
                        ],
                      ),
              ),
            if (desktopWorkerSupported) mlCard(true),
          ],
        ),
      ),
    );
  }

  Widget weatherCard() {
    final now = DateTime.now(), w = weather;
    final fresh = w?.forecast.fresh(now) ?? false;
    final today =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Pronóstico y revisión climática',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Text(
              'Open-Meteo · pronóstico, no medición local. Consulta sin conexión la última copia de tu cuenta; los datos caducan a las 24 horas.',
            ),
            OutlinedButton(
              onPressed: ready ? readWeather : null,
              child: const Text('Leer pronóstico guardado'),
            ),
            if (widget.access.canPortableArchive)
              ExpansionTile(
                title: const Text('Actualizar mediante HTTPS QA'),
                children: [
                  field(lat, 'Latitud aproximada', coordinate: true),
                  field(lon, 'Longitud aproximada', coordinate: true),
                  field(server, 'Servidor HTTPS QA'),
                  field(organization, 'Organización online QA'),
                  field(user, 'Usuario online QA'),
                  field(secret, 'Contraseña online QA', password: true),
                  field(local, 'Contraseña local', password: true),
                  CheckboxListTile(
                    value: consent,
                    onChanged: ready
                        ? (v) => setState(() => consent = v == true)
                        : null,
                    title: const Text(
                      'Autorizo enviar las coordenadas redondeadas a Open-Meteo para esta consulta. Se guardará el pronóstico localmente.',
                    ),
                  ),
                  FilledButton(
                    onPressed: ready && consent ? refresh : null,
                    child: const Text('Actualizar pronóstico'),
                  ),
                ],
              ),
            if (w != null) ...[
              Text('Ubicación aproximada: ${w.latitude}, ${w.longitude}'),
              Text(
                'Fuente: ${w.forecast.source} · ${w.forecast.retrievedAt.toLocal()}',
              ),
              if (!fresh)
                const Text(
                  'Datos caducados. No se generan alertas ni orientación a partir de esta copia.',
                ),
              for (final day in w.forecast.days)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(day.day),
                  subtitle: Text(
                    '${day.minC?.toStringAsFixed(1) ?? "—"} a ${day.maxC?.toStringAsFixed(1) ?? "—"} °C · lluvia ${day.rainMm?.toStringAsFixed(1) ?? "—"} mm${fresh && day.day.compareTo(today) >= 0 && day.screening().isNotEmpty ? "\nRevisar: ${day.screening().join(', ')}" : ""}',
                  ),
                ),
              const Text(
                'Umbrales informativos: ≤ 0 °C, ≥ 35 °C y ≥ 20 mm/día; no determinan riego, tratamiento ni riesgo específico del cultivo.',
              ),
              TextButton(
                onPressed: ready
                    ? () => run(() async {
                        await widget.auth.clearWeather(widget.org);
                        if (mounted && widget.current()) {
                          setState(() => weather = null);
                        }
                      })
                    : null,
                child: const Text('Eliminar pronóstico guardado'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    return FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Análisis y alertas agrícolas · QA',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          alertCard(),
          LayoutBuilder(
            builder: (context, c) {
              final cards = [
                if (widget.access.permissions.contains('report.read') &&
                    widget.access.permissions.contains('crop.read'))
                  harvestCard(),
                weatherCard(),
              ];
              return c.maxWidth >= 820 && cards.length == 2
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: cards[0]),
                        Expanded(child: cards[1]),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: cards,
                    );
            },
          ),
          if (widget.access.permissions.contains('inventory.read') &&
              widget.access.permissions.contains('report.read') &&
              widget.access.roles.any(
                (r) => r == 'Owner' || r == 'Administrator',
              ))
            supplyCard(),
          if (widget.access.permissions.contains('report.read') &&
              widget.access.permissions.contains('activity.read'))
            anomalyCard(),
          if (conversationsEnabled &&
              widget.access.permissions.contains('plot.read'))
            PlotMapPanel(
              auth: widget.auth,
              org: widget.org,
              editable: widget.access.permissions.contains('plot.update'),
              enabled: widget.enabled && !busy,
              current: widget.current,
              begin: widget.begin,
              end: widget.end,
            ),
          if (busy) const LinearProgressIndicator(),
          if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
        ],
      ),
    );
  }
}
