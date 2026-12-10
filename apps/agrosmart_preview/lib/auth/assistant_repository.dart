part of 'local_auth.dart';

/// Read-only projection over the same encrypted database and authorization
/// queries as the existing agricultural module. No free-form SQL or AI access.
extension FarmAssistantRepository on LocalAuth {
  Future<AssistantProjection> assistantProjection(
    String org,
    AssistantKind kind,
  ) => _exclusive(() async {
    final session = _require();
    if (!assistantEnabled || !LocalAuth._resourceId(org)) {
      throw const AuthDenied();
    }
    final result = await _db.transaction(() async {
      await _validateSessionCredential(session);
      final actor = await _select(
        "SELECT m.id FROM organization_members m JOIN users u ON u.id=m.user_id JOIN organizations o ON o.id=m.organization_id WHERE m.organization_id=? AND u.id=? AND u.disabled=0 AND u.identity_kind='local' AND o.kind='local' AND m.status='active'",
        [org, session.userId],
      );
      if (actor.length != 1) throw const AuthDenied();
      _check(session);
      final rows = <AssistantRecord>[];
      var complete = false;
      String? note;
      String label(String value) {
        final clean = value
            .replaceAll(
              RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),
              ' ',
            )
            .trim();
        if (clean.isEmpty) return 'Registro sin etiqueta';
        return clean.length <= 180 ? clean : clean.substring(0, 180);
      }

      Future<void> capability(ResourceKind resource) async {
        if ((await _select(resourceCapabilitySql, [
          org,
          session.userId,
          resource.permission,
          resource.scope,
        ])).isEmpty) {
          throw const AuthDenied();
        }
        _check(session);
      }

      switch (kind) {
        case AssistantKind.harvest:
          await capability(ResourceKind.cropBatch);
          final now = DateTime.now();
          final day =
              '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
          final page = await _select(farmCalendar, [
            org,
            session.userId,
            'crop.read',
            day,
            '',
          ]);
          for (final r in page) {
            rows.add(
              AssistantRecord(
                kind,
                r.read<String>('id'),
                label(r.read<String>('crop_name')),
                date: DateTime.parse(r.read<String>('estimated_harvest_date')),
                detail: 'Fecha estimada registrada',
              ),
            );
          }
          complete = page.length < 50;
          break;
        case AssistantKind.producer:
          await capability(ResourceKind.producer);
          final page = await _select(farmBrowseSql, [
            org,
            'producer',
            '',
            session.userId,
            '',
            '0',
          ]);
          for (final r in page) {
            rows.add(
              AssistantRecord(
                kind,
                r.read<String>('id'),
                label(r.read<String>('label')),
                detail: 'Productor registrado',
              ),
            );
          }
          complete = page.length < 50;
          break;
        case AssistantKind.harvestProjection:
          if (!insightsEnabled) {
            note = 'Estimaciones históricas no habilitadas.';
            break;
          }
          await capability(ResourceKind.cropBatch);
          final page = await _select(farmBrowseSql, [
            org,
            'cropBatch',
            '',
            session.userId,
            '',
            '0',
          ]);
          for (final r in page.take(8)) {
            final id = r.read<String>('id');
            final samples = await _select(insightHarvestSamples, [
              org,
              session.userId,
              id,
            ]);
            _check(session);
            final estimate = HarvestEstimate.fromMilli(
              samples.map((r) => r.read<int>('milli')),
            );
            ({double prediction, String family, String evaluatedAt})? active;
            try {
              active = await _assistantActiveForecast(session, org, id, true);
            } on AuthDenied {
              _check(session);
            }
            if (active != null && active.family != 'median') {
              rows.add(
                AssistantRecord(
                  kind,
                  id,
                  label(r.read<String>('label')),
                  detail: label(
                    'Modelo activo ${active.family}: ${active.prediction.toStringAsFixed(2)} kg por ciclo · evaluación ${active.evaluatedAt.substring(0, 10)}.',
                  ),
                ),
              );
              continue;
            }
            if (estimate.medianKg != null) {
              rows.add(
                AssistantRecord(
                  kind,
                  id,
                  label(r.read<String>('label')),
                  detail:
                      'Estadística: mediana ${estimate.medianKg!.toStringAsFixed(2)} kg · ${estimate.samples} ciclos comparables.',
                ),
              );
            }
          }
          note =
              'Primeros ocho cultivos autorizados. Modelo activo: pronóstico previamente evaluado con datos y permisos aún idénticos; en su ausencia, mediana histórica. No es diagnóstico neuronal ni garantía de rendimiento.';
          break;
        case AssistantKind.supplyProjection:
          if (!insightsEnabled) {
            note = 'Estimaciones históricas no habilitadas.';
            break;
          }
          await _farmActor(session, org, 'report.read', 'inventory.read');
          final now = DateTime.now().toUtc(),
              end = DateTime.utc(
                now.year,
                now.month,
                now.day,
              ).toIso8601String();
          final page = await _select(farmStockPage, [org, '']);
          for (final item in page.take(8)) {
            final id = item.read<String>('id');
            final result = await _select(advancedSupplyProjection, [
              org,
              session.userId,
              id,
              end,
            ]);
            _check(session);
            if (result.length != 1) throw const AuthDenied();
            final r = result.single;
            final p = SupplyProjection(
              name: r.read<String>('name'),
              unit: r.read<String>('unit_of_measure'),
              stock: r.read<int>('stock'),
              active: r.read<int>('active'),
              low: r.read<int>('low'),
              high: r.read<int>('high'),
              median: r.read<double>('median'),
              recent: r.read<int>('recent'),
              priorActive: r.read<int>('prior_active'),
              priorMedian: r.read<int>('prior_median').toDouble(),
              priorHigh: r.read<int>('prior_high'),
              eligible: r.read<int>('eligible') == 1,
            );
            ({double prediction, String family, String evaluatedAt})? active;
            try {
              active = await _assistantActiveForecast(session, org, id, false);
            } on AuthDenied {
              _check(session);
            }
            if (active != null && active.family != 'median') {
              rows.add(
                AssistantRecord(
                  kind,
                  id,
                  label(p.name),
                  detail: label(
                    'Modelo activo ${active.family}: ${active.prediction.toStringAsFixed(2)} ${p.unit} en 14 días · evaluación ${active.evaluatedAt.substring(0, 10)}.',
                  ),
                ),
              );
              continue;
            }
            if (p.expected14Days != null) {
              rows.add(
                AssistantRecord(
                  kind,
                  id,
                  label(p.name),
                  detail: label(
                    'Estadística: ${p.expected14Days!.toStringAsFixed(2)} ${p.unit} en 14 días${p.projectedShortfall ? " · posible insuficiencia" : ""}.',
                  ),
                ),
              );
            }
          }
          note =
              'Primeros ocho insumos autorizados. Pronóstico del modelo activo solo si sus datos y permisos siguen idénticos; en su ausencia, referencia histórica. No es una recomendación de compra.';
          break;
        case AssistantKind.plot:
          await capability(ResourceKind.plot);
          final page = await _select(farmBrowseSql, [
            org,
            'plot',
            '',
            session.userId,
            '',
            '0',
          ]);
          for (final r in page) {
            rows.add(
              AssistantRecord(
                kind,
                r.read<String>('id'),
                label(r.read<String>('label')),
              ),
            );
          }
          complete = page.length < 50;
          break;
        case AssistantKind.lowStock:
          // The current schema has no reorder threshold. Only zero stock can
          // be asserted; do not infer a low quantity across different units.
          await _farmActor(session, org, 'inventory.read', 'inventory.read');
          final page = await _select(farmStockPage, [org, '']);
          for (final r in page) {
            if (r.read<int>('balance_milli') == 0) {
              rows.add(
                AssistantRecord(
                  kind,
                  r.read<String>('id'),
                  label(r.read<String>('name')),
                  detail:
                      'Sin existencias (${r.read<String>('unit_of_measure')})',
                ),
              );
            }
          }
          complete = false;
          note = page.length == 50
              ? 'Se revisaron los primeros 50 insumos; solo se informa stock cero. No hay umbrales de reposición configurados.'
              : 'Solo se informa stock cero; el esquema aún no dispone de umbrales de reposición.';
          break;
        case AssistantKind.crop:
        case AssistantKind.activityHistory:
          final resource = kind == AssistantKind.crop
              ? ResourceKind.cropBatch
              : ResourceKind.activity;
          await capability(resource);
          final page = await _select(farmBrowseSql, [
            org,
            resource.name,
            '',
            session.userId,
            '',
            '0',
          ]);
          for (final r in page) {
            rows.add(
              AssistantRecord(
                kind,
                r.read<String>('id'),
                label(r.read<String>('label')),
                detail: kind == AssistantKind.crop
                    ? 'Cultivo registrado'
                    : 'Actividad registrada',
              ),
            );
          }
          complete = page.length < 50;
          break;
        case AssistantKind.weather:
          if (!insightsEnabled) {
            note = 'No hay caché meteorológica habilitada.';
            break;
          }
          final cached = await _select(insightWeatherRead, [
            org,
            session.userId,
          ]);
          if (cached.isEmpty) {
            note =
                'No hay pronóstico guardado. Actualízalo con consentimiento desde Análisis y alertas.';
            break;
          }
          final forecast = FarmForecast.parse(
            jsonDecode(cached.single.read<String>('payload')),
          );
          if (!forecast.fresh(DateTime.now())) {
            note = 'Pronóstico caducado; no se usa para alertas.';
            break;
          }
          final now = DateTime.now();
          final day =
              '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
          for (final d in forecast.days.where(
            (d) => d.day.compareTo(day) >= 0,
          )) {
            rows.add(
              AssistantRecord(
                kind,
                d.day,
                'Pronóstico ${d.day}',
                date: DateTime.parse(d.day),
                detail: label(
                  '${d.minC ?? "—"} a ${d.maxC ?? "—"} °C · lluvia ${d.rainMm ?? "—"} mm${d.screening().isEmpty ? "" : " · ${d.screening().join(", ")}"}',
                ),
              ),
            );
          }
          note =
              'Open-Meteo. Consultado ${forecast.retrievedAt.toIso8601String()}. Umbrales informativos, no recomendación de riego.';
          complete = true;
          break;
        case AssistantKind.overdueIrrigation:
          await capability(ResourceKind.activity);
          if (!insightsEnabled) {
            note = 'La consulta de riegos vencidos no está habilitada.';
            break;
          }
          final page = await _select(insightOverdue, [
            org,
            session.userId,
            'activity.read',
            'scheduled',
            '',
            '',
            LocalAgriculturalServices._utc(DateTime.now()),
          ]);
          for (final r in page) {
            rows.add(
              AssistantRecord(
                kind,
                r.read<String>('id'),
                label(r.read<String>('crop_name')),
                date: DateTime.parse(r.read<String>('scheduled_at')),
                detail: 'Riego programado vencido',
              ),
            );
          }
          complete = page.length < 50;
          break;
        case AssistantKind.task:
        case AssistantKind.irrigation:
          await capability(ResourceKind.activity);
          if (servicesEnabled) {
            final page = await _select(serviceAgenda, [
              org,
              session.userId,
              'activity.read',
              'scheduled',
              '',
              '',
            ]);
            for (final r in page) {
              rows.add(
                AssistantRecord(
                  kind,
                  r.read<String>('id'),
                  label(r.read<String>('crop_name')),
                  date: DateTime.parse(r.read<String>('scheduled_at')),
                  detail: 'Riego programado',
                ),
              );
            }
            complete = page.length < 50 && kind == AssistantKind.irrigation;
            note = kind == AssistantKind.task
                ? 'Solo incluye riegos programados; no hay agenda general de otras tareas.'
                : null;
          } else {
            note =
                'El esquema actual registra actividades realizadas, no tareas pendientes ni riegos programados.';
          }
          break;
      }
      _check(session);
      return AssistantProjection(
        org,
        rows,
        complete ? {kind} : <AssistantKind>{},
        note: note,
      );
    });
    _check(session);
    return result;
  });
}
