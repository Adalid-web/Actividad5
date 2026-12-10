/// Pure Dart rule engine. The host must load an authorized resource projection.
enum AssistantKind {
  task,
  irrigation,
  harvest,
  lowStock,
  plot,
  crop,
  activityHistory,
  weather,
  overdueIrrigation,
  producer,
  harvestProjection,
  supplyProjection,
}

final class AssistantRecord {
  final AssistantKind kind;
  final String reference, label;
  final String? detail;
  final DateTime? date;
  const AssistantRecord(
    this.kind,
    this.reference,
    this.label, {
    this.date,
    this.detail,
  });
}

final class AssistantProjection {
  final String scope;
  final List<AssistantRecord> records;
  final Set<AssistantKind> completeKinds;
  final String? note;
  AssistantProjection(
    this.scope,
    Iterable<AssistantRecord> rows,
    Set<AssistantKind> complete, {
    this.note,
  }) : records = List.unmodifiable(rows),
       completeKinds = Set.unmodifiable(complete) {
    if (scope.isEmpty || scope.length > 200 || records.length > 200) {
      throw const FormatException('Invalid projection');
    }
    final seen = <String>{};
    for (final r in records) {
      if (!_valid(r.reference, 128) ||
          !_valid(r.label, 180) ||
          (r.detail != null && !_valid(r.detail!, 180)) ||
          !seen.add('${r.kind.name}:${r.reference}') ||
          (const {
                AssistantKind.task,
                AssistantKind.irrigation,
                AssistantKind.harvest,
              }.contains(r.kind) &&
              r.date == null)) {
        throw const FormatException('Invalid record');
      }
    }
  }
  static bool _valid(String v, int max) =>
      v.trim().isNotEmpty &&
      v.length <= max &&
      !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(v);
}

final class AssistantAnswer {
  final String text;
  final List<AssistantRecord> records;
  final bool complete, generated;
  AssistantAnswer(
    this.text, {
    Iterable<AssistantRecord> records = const [],
    this.complete = false,
    this.generated = false,
  }) : records = List.unmodifiable(records);
}

final class RulesAssistant {
  static AssistantKind? intent(String question) {
    if (question.trim().isEmpty || question.length > 1000) {
      throw const FormatException('Invalid question');
    }
    var q = question.toLowerCase();
    const accents = {
      'á': 'a',
      'é': 'e',
      'í': 'i',
      'ó': 'o',
      'ú': 'u',
      'ü': 'u',
    };
    for (final e in accents.entries) {
      q = q.replaceAll(e.key, e.value);
    }
    final words = RegExp(
      r'[a-z0-9]+',
    ).allMatches(q).map((m) => m.group(0)!).toSet();
    const terms = {
      AssistantKind.task: {
        'tarea',
        'tareas',
        'actividad',
        'actividades',
        'pendientes',
      },
      AssistantKind.irrigation: {'riego', 'riegos', 'regar'},
      AssistantKind.harvest: {'cosecha', 'cosechas', 'cosechar'},
      AssistantKind.lowStock: {'stock', 'existencias', 'insumos', 'inventario'},
      AssistantKind.plot: {'parcela', 'parcelas'},
    };
    final wantsEstimate = words.intersection({
      'estima',
      'estimacion',
      'estimaciones',
      'estimado',
      'prediccion',
      'predicciones',
      'proyeccion',
      'proyecciones',
      'prevision',
      'agotamiento',
    }).isNotEmpty;
    final harvest = words.intersection({
          'cosecha',
          'cosechas',
          'produccion',
        }).isNotEmpty,
        supply = words.intersection({
          'stock',
          'existencias',
          'insumos',
          'inventario',
          'consumo',
        }).isNotEmpty;
    if (wantsEstimate &&
        words.intersection({'fecha', 'calendario', 'cuando'}).isNotEmpty) {
      return null;
    }
    if (wantsEstimate && harvest && supply) return null;
    if (wantsEstimate && harvest) return AssistantKind.harvestProjection;
    if (wantsEstimate && supply) return AssistantKind.supplyProjection;
    if (words.intersection({'productor', 'productores'}).isNotEmpty &&
        words.intersection({
          'riego',
          'riegos',
          'cosecha',
          'cosechas',
          'parcela',
          'parcelas',
          'cultivo',
          'cultivos',
          'inventario',
        }).isEmpty) {
      return AssistantKind.producer;
    }
    if (words.intersection({
      'clima',
      'meteorologia',
      'pronostico',
      'helada',
      'lluvia',
      'temperatura',
    }).isNotEmpty) {
      return AssistantKind.weather;
    }
    if (words.intersection({'riego', 'riegos'}).isNotEmpty &&
        words.intersection({
          'vencido',
          'vencidos',
          'atrasado',
          'atrasados',
        }).isNotEmpty) {
      return AssistantKind.overdueIrrigation;
    }
    if (words.intersection({'actividad', 'actividades'}).isNotEmpty &&
        words.intersection({
          'historial',
          'realizada',
          'realizadas',
          'realizados',
        }).isNotEmpty) {
      return AssistantKind.activityHistory;
    }
    if (words.intersection({'cultivo', 'cultivos'}).isNotEmpty &&
        words.intersection({
          'riego',
          'riegos',
          'cosecha',
          'cosechas',
          'parcela',
          'parcelas',
          'inventario',
        }).isEmpty) {
      return AssistantKind.crop;
    }
    if (words.contains('calendario') &&
        words.intersection({'riego', 'riegos'}).isEmpty) {
      return AssistantKind.harvest;
    }
    final hits = terms.entries
        .where((e) => words.intersection(e.value).isNotEmpty)
        .map((e) => e.key)
        .toSet();
    if (hits.length > 1) {
      hits.remove(AssistantKind.task);
    }
    return hits.length == 1 ? hits.single : null;
  }

  static Future<AssistantAnswer> answer(
    String question, {
    required String scope,
    required Future<AssistantProjection> Function(AssistantKind) load,
    required bool Function() current,
    DateTime? today,
    AssistantKind? previous,
  }) async {
    if (!current()) throw StateError('Session expired');
    final kind =
        intent(question) ??
        (const {
              'y ahora',
              'actualiza',
              'actualizar',
              'muestrame de nuevo',
              'muéstrame de nuevo',
            }.contains(question.trim().toLowerCase())
            ? previous
            : null);
    if (kind == null) {
      return AssistantAnswer(
        'Consulta productores, parcelas, cultivos, tareas, riegos, cosechas, existencias, actividades, clima o estimaciones históricas de cosecha e insumos.',
      );
    }
    final snapshot = await load(kind);
    if (!current() || snapshot.scope != scope) {
      throw StateError('Access revoked');
    }
    final now = (today ?? DateTime.now()).toLocal();
    final day = DateTime(now.year, now.month, now.day);
    final rows = snapshot.records
        .where(
          (r) =>
              r.kind == kind &&
              (!const {
                    AssistantKind.harvest,
                    AssistantKind.irrigation,
                  }.contains(kind) ||
                  !r.date!.toLocal().isBefore(day)),
        )
        .toList();
    rows.sort((a, b) {
      final d = (a.date ?? DateTime(1900)).compareTo(b.date ?? DateTime(1900));
      return d == 0 ? a.reference.compareTo(b.reference) : d;
    });
    final complete = snapshot.completeKinds.contains(kind) && rows.length <= 30;
    final shown = rows.take(30).toList();
    if (!current()) throw StateError('Access revoked');
    final summary = shown.isEmpty
        ? (complete
              ? 'No se encontraron registros autorizados.'
              : 'No hay resultados disponibles; cobertura parcial.')
        : (complete
              ? '${shown.length} registros autorizados.'
              : '${shown.length} registros mostrados; cobertura parcial.');
    return AssistantAnswer(
      snapshot.note == null ? summary : '$summary ${snapshot.note}',
      records: shown,
      complete: complete,
    );
  }
}
