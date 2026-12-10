import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'auth/agriculture_sql.dart';
import 'auth/local_auth.dart';
import 'auth/resource_access.dart';
import 'build_capabilities.dart';
import 'ui/agro_design.dart';
import 'active_recall_page.dart';

// Inline QA panel: no routes, dialogs, background tasks, external storage or
// IDs exposed. The containing AccountPage controls lifecycle and busy state.
class AgricultureQaPanel extends StatefulWidget {
  final LocalAuth auth;
  final String org;
  final WorkspaceAccess access;
  final bool enabled;
  final bool Function() begin, current;
  final void Function() end;
  const AgricultureQaPanel({
    super.key,
    required this.auth,
    required this.org,
    required this.access,
    required this.enabled,
    required this.begin,
    required this.current,
    required this.end,
  });
  @override
  State<AgricultureQaPanel> createState() => _AgricultureQaPanelState();
}

class _AgricultureQaPanelState extends State<AgricultureQaPanel> {
  final controllers = List.generate(5, (_) => TextEditingController());
  FarmAction? action;
  List<ResourceSummary> rows = const [];
  String? target, cursor;
  int? revision;
  bool confirmArchive = false;
  String? notice;
  Map<String, int>? counts, harvestTotals;
  List<FarmStock>? stock;
  String? stockCursor;
  bool loading = false;
  final syncServer = TextEditingController(),
      syncOrganization = TextEditingController(),
      syncUser = TextEditingController(),
      syncOnlinePassword = TextEditingController(),
      syncLocalPassword = TextEditingController();
  bool syncConsent = false;
  bool confirmedCompensation = false;
  FarmSyncResult? syncResult;
  InventoryMetadataPlan? inventoryPlan;
  InventoryDivergencePlan? divergencePlan;
  final search = TextEditingController();
  ResourceKind? browseKind;
  bool harvestOnly = false;
  String appliedQuery = '';
  List<ResourceSummary>? browseRows;
  String? browseCursor;
  FarmSnapshot? browseDetail;
  String? browseLabel;
  static const browseKinds = {
    ResourceKind.producer: 'Productores',
    ResourceKind.plot: 'Parcelas',
    ResourceKind.cropBatch: 'Cultivos',
    ResourceKind.activity: 'Actividades',
    ResourceKind.input: 'Insumos',
  };

  final amount = TextEditingController(), reason = TextEditingController();
  String movement = 'receive';
  String? inputId, activityId, originalId;
  List<ResourceSummary> activityOptions = const [];
  String? activityCursor;
  List<FarmMovementItem>? movements;
  String? movementCursor;
  List<FarmCalendarItem>? calendar;
  FarmCalendarItem? calendarCursor;
  bool get globalInventory =>
      widget.access.roles.length == 1 &&
      widget.access.roles.any((r) => r == 'Owner' || r == 'Administrator');
  bool permitted(String permission) =>
      widget.access.permissions.contains(permission);
  static const names = <FarmAction, String>{
    FarmAction.producerCreate: 'Registrar productor',
    FarmAction.producerUpdate: 'Editar productor',
    FarmAction.producerArchive: 'Archivar productor',
    FarmAction.plotCreate: 'Registrar parcela',
    FarmAction.plotUpdate: 'Editar parcela',
    FarmAction.plotArchive: 'Archivar parcela',
    FarmAction.cropCreate: 'Registrar cultivo',
    FarmAction.cropUpdate: 'Editar cultivo',
    FarmAction.cropArchive: 'Archivar cultivo',
    FarmAction.activityCreate: 'Registrar actividad',
    FarmAction.activityUpdate: 'Editar actividad',
    FarmAction.activityArchive: 'Cancelar actividad',
    FarmAction.inputCreate: 'Registrar insumo',
    FarmAction.inputUpdate: 'Editar insumo',
    FarmAction.cropActivate: 'Activar cultivo',
    FarmAction.cropHarvest: 'Finalizar cosecha',
  };
  static const fields = <String, List<(String, String)>>{
    'producer': [('full_name', 'Nombre completo'), ('community', 'Comunidad')],
    'plot': [
      ('name', 'Nombre de parcela'),
      ('location', 'Ubicación'),
      ('area_hectares', 'Superficie (ha)'),
    ],
    'cropBatch': [
      ('crop_name', 'Cultivo'),
      ('variety', 'Variedad (opcional)'),
      ('planting_date', 'Siembra (AAAA-MM-DD)'),
      ('estimated_harvest_date', 'Cosecha estimada (opcional, AAAA-MM-DD)'),
    ],
    'activity': [
      ('activity_type', 'Tipo de actividad'),
      ('description', 'Descripción (opcional)'),
      ('performed_at', 'Fecha y hora UTC (ISO 8601)'),
      ('harvest_quantity_milli', 'Cantidad cosechada (hasta 3 decimales)'),
      ('harvest_unit', 'Unidad de cosecha'),
    ],
    'input': [
      ('name', 'Nombre del insumo'),
      ('category', 'Categoría'),
      ('unit_of_measure', 'Unidad'),
    ],
  };
  static const activityLabels = {
    'planting': 'Siembra',
    'irrigation': 'Riego',
    'fertilization': 'Fertilización',
    'pestControl': 'Control de plagas',
    'harvest': 'Cosecha',
    'other': 'Otra',
  };
  static const units = {'kg': 'Kilogramos', 'l': 'Litros', 'unit': 'Unidades'};
  bool get ready => widget.enabled && !loading;
  List<FarmAction> get available => FarmAction.values
      .where(
        (a) =>
            widget.access.permissions.contains(a.permission) &&
            widget.access.permissions.contains(a.readPermission),
      )
      .toList(growable: false);
  @override
  void dispose() {
    for (final c in controllers) {
      c.dispose();
    }
    amount.dispose();
    reason.dispose();
    search.dispose();
    for (final c in [
      syncServer,
      syncOrganization,
      syncUser,
      syncOnlinePassword,
      syncLocalPassword,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void clearFields() {
    confirmArchive = false;
    for (final c in controllers) {
      c.clear();
    }
    revision = null;
  }

  void choose(FarmAction? value) {
    setState(() {
      action = value;
      rows = const [];
      target = null;
      cursor = null;
      notice = null;
      clearFields();
      if (value == FarmAction.activityCreate) {
        controllers[0].text = 'irrigation';
        controllers[2].text = DateTime.now().toUtc().toIso8601String();
      }
      if (value == FarmAction.inputCreate) {
        controllers[2].text = 'kg';
      }
    });
  }

  Future<void> perform(Future<void> Function() work) async {
    if (!ready || !widget.begin()) return;
    setState(() {
      loading = true;
      notice = null;
    });
    try {
      await work();
    } on FarmConflict {
      if (mounted && widget.current()) {
        setState(() {
          notice =
              'El registro cambió o tiene datos asociados. Vuelve a cargarlo.';
          revision = null;
        });
      }
    } catch (_) {
      if (mounted && widget.current()) {
        setState(() {
          notice =
              'No se pudo completar la operación. Revisa los datos, permisos y disponibilidad.';
          syncReviews = null;
          selectedReview = null;
          reviewConsent = false;
          remoteReview = null;
          inventoryPlan = null;
          revision = null;
          rows = const [];
          target = null;
          counts = null;
          harvestTotals = null;
          stock = null;
          movements = null;
          calendar = null;
          inputId = null;
          activityId = null;
          originalId = null;
          activityOptions = const [];
          browseRows = null;
          browseDetail = null;
          browseLabel = null;
        });
      }
    } finally {
      widget.end();
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> load({String? after}) async {
    final a = action;
    if (a == null || a.guardKind.isEmpty) return;
    await perform(() async {
      final kind = ResourceKind.values.firstWhere((k) => k.name == a.guardKind);
      final result = await widget.auth.listResources(
        widget.org,
        kind,
        afterId: after,
      );
      if (!mounted || !widget.current() || action != a) return;
      setState(() {
        rows = result;
        target = null;
        cursor = after;
        revision = null;
        if (a.operation != 'create') clearFields();
      });
    });
  }

  Future<void> select(String? id) async {
    final a = action;
    if (a == null || id == null) return;
    if (a.operation == 'create') {
      setState(() => target = id);
      return;
    }
    await perform(() async {
      final snap = await widget.auth.farmRead(widget.org, a, id);
      if (!mounted || !widget.current() || action != a) return;
      setState(() {
        clearFields();
        target = id;
        revision = snap.revision;
        for (var i = 0; i < a.types.length; i++) {
          final v = snap.fields[fields[a.entity]![i].$1];
          controllers[i].text = a.types[i] == 'optionalQuantity' && v is int
              ? formatMilli(v)
              : v?.toString() ?? '';
        }
      });
    });
  }

  static String formatMilli(int value) =>
      '${value ~/ 1000}.${(value % 1000).toString().padLeft(3, '0')}';
  static int? parseMilli(String value) {
    final normalized = value.replaceAll(',', '.');
    final match = RegExp(
      r'^(\d{1,10})(?:\.(\d{1,3}))?$',
    ).firstMatch(normalized);
    if (match == null) return null;
    return int.parse(match.group(1)!) * 1000 +
        int.parse((match.group(2) ?? '').padRight(3, '0'));
  }

  List<Object?> values(FarmAction a) => List.generate(a.types.length, (i) {
    final v = controllers[i].text.trim();
    return switch (a.types[i]) {
      'area' => double.tryParse(v.replaceAll(',', '.')),
      'optional' || 'optionalDate' || 'optionalUnit' => v.isEmpty ? null : v,
      'optionalQuantity' => parseMilli(v),
      _ => v,
    };
  });
  Future<void> save() async {
    final a = action;
    if (a == null) return;
    final create = a.operation == 'create',
        id = target,
        rev = revision,
        input = values(a);
    await perform(() async {
      await widget.auth.farmWrite(
        widget.org,
        a,
        input,
        parent: create ? id : null,
        id: create ? null : id,
        revision: create ? null : rev,
      );
      if (!mounted || !widget.current()) return;
      setState(() {
        notice = 'Guardado localmente. Sin sincronización remota.';
        rows = const [];
        target = null;
        cursor = null;
        counts = null;
        harvestTotals = null;
        stock = null;
        browseRows = null;
        browseDetail = null;
        browseLabel = null;
        clearFields();
      });
    });
  }

  Future<void> report() async => perform(() async {
    final v = await widget.auth.scopedFarmCounts(widget.org);
    final totals = await widget.auth.scopedHarvestTotals(widget.org);
    if (mounted && widget.current()) {
      setState(() {
        counts = v;
        harvestTotals = totals;
      });
    }
  });
  Future<void> inventory({String? after}) async => perform(() async {
    final v = await widget.auth.farmStock(widget.org, afterId: after);
    if (mounted && widget.current()) {
      setState(() {
        stock = v;
        stockCursor = after;
        inputId = null;
      });
    }
  });
  Future<void> movementPage({String? after}) => perform(() async {
    final result = await widget.auth.farmMovementPage(widget.org, after: after);
    if (mounted && widget.current()) {
      setState(() {
        movements = result;
        movementCursor = after;
        originalId = null;
      });
    }
  });
  Future<void> activities({String? after}) => perform(() async {
    final result = await widget.auth.listResources(
      widget.org,
      ResourceKind.activity,
      afterId: after,
    );
    if (mounted && widget.current()) {
      setState(() {
        activityOptions = result;
        activityCursor = after;
        activityId = null;
      });
    }
  });
  Future<void> calendarPage({FarmCalendarItem? after}) => perform(() async {
    final result = await widget.auth.farmCalendarPage(widget.org, after: after);
    if (mounted && widget.current()) {
      setState(() {
        calendar = result;
        calendarCursor = after;
      });
    }
  });
  Future<void> submitMovement() => perform(() async {
    final qty = parseMilli(amount.text.trim());
    final why = reason.text.trim();
    if (movement == 'reverse') {
      if (originalId == null || why.isEmpty) throw const AuthDenied();
      if (confirmedCompensation) {
        final local = syncLocalPassword.text,
            remote = syncOnlinePassword.text,
            consent = syncConsent;
        syncLocalPassword.clear();
        syncOnlinePassword.clear();
        setState(() => syncConsent = false);
        await widget.auth.compensateConfirmedMovement(
          widget.org,
          originalId!,
          why,
          localPassword: local,
          server: syncServer.text,
          onlineUser: syncUser.text,
          onlinePassword: remote,
          onlineOrganization: syncOrganization.text,
          consent: consent,
        );
      } else {
        await widget.auth.farmReverse(widget.org, originalId!, why);
      }
    } else {
      if (qty == null || qty <= 0 || inputId == null) throw const AuthDenied();
      if (movement == 'consume') {
        if (activityId == null) throw const AuthDenied();
        await widget.auth.farmConsume(widget.org, activityId!, inputId!, qty);
      } else {
        await widget.auth.farmStockMovement(
          widget.org,
          inputId!,
          FarmMovement.values.byName(movement),
          qty,
          reason: why.isEmpty ? null : why,
        );
      }
    }
    if (mounted && widget.current()) {
      setState(() {
        notice = confirmedCompensation && movement == 'reverse'
            ? 'Compensación registrada como pendiente. Sincroniza para confirmar el nuevo movimiento.'
            : 'Movimiento registrado localmente.';
        confirmedCompensation = false;
        amount.clear();
        reason.clear();
        inputId = null;
        activityId = null;
        originalId = null;
        stock = null;
        movements = null;
      });
    }
  });
  Future<void> browse({String? after}) async {
    final kind = browseKind;
    if (kind == null) return;
    final query = after == null ? search.text.trim() : appliedQuery;
    await perform(() async {
      final page = await widget.auth.browseFarm(
        widget.org,
        kind,
        query: query,
        after: after,
        harvestOnly: harvestOnly,
      );
      if (mounted && widget.current() && browseKind == kind) {
        setState(() {
          browseRows = page;
          browseCursor = after;
          appliedQuery = query;
          browseDetail = null;
          browseLabel = null;
        });
      }
    });
  }

  Future<void> openDetail(ResourceSummary item) async {
    final kind = browseKind;
    if (kind == null) return;
    await perform(() async {
      final detail = await widget.auth.browseFarmDetail(
        widget.org,
        kind,
        item.id,
      );
      if (mounted && widget.current() && browseKind == kind) {
        setState(() {
          browseDetail = detail;
          browseLabel = item.label;
        });
      }
    });
  }

  Widget browsePanel() {
    final kind = browseKind, detail = browseDetail;
    final options = browseKinds.entries.where(
      (e) => widget.access.resourceKinds.contains(e.key),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AgroSectionHeader(
          eyebrow: 'CATÁLOGO AGRÍCOLA',
          title: 'Explorar registros',
          description:
              'Elige un recurso, busca por su nombre y consulta su detalle autorizado.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final e in options)
              ChoiceChip(
                label: Text(e.value),
                selected: kind == e.key && !harvestOnly,
                onSelected: ready
                    ? (_) {
                        setState(() {
                          browseKind = e.key;
                          harvestOnly = false;
                          browseRows = null;
                          browseDetail = null;
                          browseLabel = null;
                          search.clear();
                        });
                      }
                    : null,
              ),
            if (widget.access.resourceKinds.contains(ResourceKind.activity))
              ChoiceChip(
                label: const Text('Cosechas'),
                selected: harvestOnly,
                onSelected: ready
                    ? (_) {
                        setState(() {
                          browseKind = ResourceKind.activity;
                          harvestOnly = true;
                          browseRows = null;
                          browseDetail = null;
                          browseLabel = null;
                          search.clear();
                        });
                      }
                    : null,
              ),
          ],
        ),
        if (kind != null) ...[
          TextField(
            controller: search,
            enabled: ready,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Buscar por etiqueta del registro',
              prefixIcon: Icon(Icons.search),
            ),
            onSubmitted: (_) => browse(),
          ),
          OutlinedButton(
            onPressed: ready ? () => browse() : null,
            child: const Text('Buscar / actualizar'),
          ),
          if (loading)
            const LinearProgressIndicator(semanticsLabel: 'Cargando registros'),
          if (browseRows?.isEmpty == true)
            const AgroEmptyState(
              message: 'No hay registros autorizados que coincidan.',
            ),
          if (browseRows != null)
            LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 960
                    ? 3
                    : box.maxWidth >= 580
                    ? 2
                    : 1;
                final width = (box.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    for (final item in browseRows!)
                      SizedBox(
                        width: width,
                        child: AgroFeatureCard(
                          title: item.label,
                          description: browseKinds[kind] ?? 'Registro agrícola',
                          icon: switch (kind) {
                            ResourceKind.producer => Icons.groups_outlined,
                            ResourceKind.plot => Icons.landscape_outlined,
                            ResourceKind.cropBatch => Icons.grass,
                            ResourceKind.input => Icons.inventory_2_outlined,
                            _ => Icons.event_note,
                          },
                          onTap: ready ? () => openDetail(item) : null,
                        ),
                      ),
                  ],
                );
              },
            ),
          if (browseCursor != null)
            TextButton(
              onPressed: ready ? () => browse() : null,
              child: const Text('Primera página'),
            ),
          if (browseRows?.length == 50)
            TextButton(
              onPressed: ready
                  ? () => browse(after: browseRows!.last.id)
                  : null,
              child: const Text('Siguiente página'),
            ),
          if (detail != null) ...[
            AgroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AgroSectionHeader(
                    eyebrow: 'DETALLE DEL REGISTRO',
                    title: browseLabel ?? 'Detalle',
                  ),
                  const SizedBox(height: 10),
                  for (final f
                      in fields[kind.name] ?? const <(String, String)>[])
                    if (detail.fields[f.$1] != null)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(f.$2),
                        subtitle: Text(displayField(f.$1, detail.fields[f.$1])),
                      ),
                  TextButton(
                    onPressed: ready
                        ? () => setState(() {
                            browseDetail = null;
                            browseLabel = null;
                          })
                        : null,
                    child: const Text('Cerrar detalle'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  String displayField(String field, Object? value) {
    if (field == 'harvest_quantity_milli' && value is int) {
      return formatMilli(value);
    }
    if (field == 'activity_type') return activityLabels[value] ?? 'Otra';
    if (field == 'harvest_unit' || field == 'unit_of_measure') {
      return units[value] ?? 'Unidad';
    }
    return value?.toString() ?? '';
  }

  Widget movementEditor() {
    final modes = <String, String>{
      if (permitted('inventory.receive')) 'receive': 'Entrada',
      if (permitted('inventory.adjust')) ...{
        'adjustIn': 'Ajuste positivo',
        'adjustOut': 'Ajuste negativo',
        'reverse': 'Revertir movimiento',
      },
      if (permitted('inventory.consume') && permitted('activity.read'))
        'consume': 'Consumo en actividad',
    };
    if (!globalInventory || !permitted('inventory.read') || modes.isEmpty) {
      return const SizedBox.shrink();
    }
    return ExpansionTile(
      title: const Text('Registrar movimiento de inventario'),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final e in modes.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: movement == e.key,
                onSelected: ready
                    ? (_) => setState(() {
                        movement = e.key;
                        inputId = null;
                        activityId = null;
                        originalId = null;
                        amount.clear();
                        reason.clear();
                      })
                    : null,
              ),
          ],
        ),
        if (modes.containsKey(movement)) ...[
          if (movement != 'reverse') ...[
            OutlinedButton(
              onPressed: ready ? () => inventory() : null,
              child: const Text('Cargar insumos'),
            ),
            if (stock != null)
              for (final s in stock!)
                ListTile(
                  title: Text(s.name),
                  subtitle: Text('${formatMilli(s.milli)} ${s.unit}'),
                  selected: inputId == s.id,
                  onTap: ready ? () => setState(() => inputId = s.id) : null,
                ),
            if (stockCursor != null)
              TextButton(
                onPressed: ready ? () => inventory() : null,
                child: const Text('Primeros insumos'),
              ),
            if (stock?.length == 50)
              TextButton(
                onPressed: ready
                    ? () => inventory(after: stock!.last.id)
                    : null,
                child: const Text('Más insumos'),
              ),
            TextField(
              controller: amount,
              enabled: ready,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              maxLength: 15,
              decoration: const InputDecoration(
                labelText: 'Cantidad (hasta 3 decimales)',
              ),
            ),
          ],
          if (movement == 'consume') ...[
            OutlinedButton(
              onPressed: ready ? () => activities() : null,
              child: const Text('Cargar actividades'),
            ),
            for (final a in activityOptions)
              ListTile(
                title: Text(a.label),
                selected: a.id == activityId,
                onTap: ready ? () => setState(() => activityId = a.id) : null,
              ),
            if (activityCursor != null)
              TextButton(
                onPressed: ready ? () => activities() : null,
                child: const Text('Primeras actividades'),
              ),
            if (activityOptions.length == 50)
              TextButton(
                onPressed: ready
                    ? () => activities(after: activityOptions.last.id)
                    : null,
                child: const Text('Más actividades'),
              ),
          ],
          if (movement == 'reverse') ...[
            if (inventoryClientEnabled) ...[
              CheckboxListTile(
                value: confirmedCompensation,
                onChanged: ready
                    ? (v) => setState(() => confirmedCompensation = v == true)
                    : null,
                title: const Text(
                  'Compensar movimiento confirmado en servidor QA',
                ),
              ),
              if (confirmedCompensation)
                const Text(
                  'Completa credenciales y consentimiento en Sincronización. Se exige saldo y cursor coincidentes, sin operaciones pendientes. El movimiento nuevo quedará pendiente hasta la confirmación del servidor.',
                ),
            ],
            OutlinedButton(
              onPressed: ready ? () => movementPage() : null,
              child: const Text('Cargar historial de movimientos'),
            ),
            if (movements != null)
              for (final m in movements!)
                ListTile(
                  title: Text('${m.name} · ${movementLabel(m.kind)}'),
                  subtitle: Text(
                    '${formatMilli(m.milli)} ${m.unit} · ${m.date}',
                  ),
                  selected: originalId == m.id,
                  onTap: ready && !m.kind.startsWith('reverse')
                      ? () => setState(() => originalId = m.id)
                      : null,
                ),
            if (movementCursor != null)
              TextButton(
                onPressed: ready ? () => movementPage() : null,
                child: const Text('Primeros movimientos'),
              ),
            if (movements?.length == 50)
              TextButton(
                onPressed: ready
                    ? () => movementPage(after: movements!.last.id)
                    : null,
                child: const Text('Más movimientos'),
              ),
          ],
          if (movement != 'consume')
            TextField(
              controller: reason,
              enabled: ready,
              maxLength: 240,
              decoration: InputDecoration(
                labelText: movement == 'receive'
                    ? 'Motivo (opcional)'
                    : 'Motivo obligatorio',
              ),
            ),
          FilledButton(
            onPressed: ready ? submitMovement : null,
            child: const Text('Confirmar movimiento'),
          ),
        ],
      ],
    );
  }

  String movementLabel(String kind) =>
      const {
        'receive': 'Entrada',
        'consume': 'Consumo',
        'adjustIn': 'Ajuste positivo',
        'adjustOut': 'Ajuste negativo',
        'reverseIn': 'Reversión positiva',
        'reverseOut': 'Reversión negativa',
      }[kind] ??
      'Movimiento';
  Widget field(FarmAction a, int i) {
    final label = fields[a.entity]![i].$2, type = a.types[i];
    final options = type == 'activity'
        ? activityLabels
        : (type == 'unit' || type == 'optionalUnit')
        ? units
        : null;
    if (options != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final e in options.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: controllers[i].text == e.key,
                  onSelected: ready
                      ? (_) => setState(() {
                          controllers[i].text = e.key;
                          if (type == 'activity' && e.key != 'harvest') {
                            controllers[3].clear();
                            controllers[4].clear();
                          }
                        })
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controllers[i],
        enabled: ready,
        maxLength: type == 'optional' ? 2000 : 240,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        keyboardType: (type == 'area' || type == 'optionalQuantity')
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
      ),
    );
  }

  Future<void> runSync({String? retryConflictId}) async {
    final server = syncServer.text,
        organization = syncOrganization.text,
        user = syncUser.text,
        onlinePassword = syncOnlinePassword.text,
        localPassword = syncLocalPassword.text,
        consent = syncConsent;
    syncOnlinePassword.clear();
    syncLocalPassword.clear();
    setState(() {
      syncConsent = false;
      syncResult = null;
      syncReviews = null;
      selectedReview = null;
      reviewConsent = false;
      remoteReview = null;
      inventoryPlan = null;
    });
    await perform(() async {
      final result = await widget.auth.synchronizeFarm(
        widget.org,
        localPassword: localPassword,
        server: server,
        onlineUser: user,
        onlinePassword: onlinePassword,
        onlineOrganization: organization,
        consent: consent,
        retryConflictId: retryConflictId,
      );
      if (!mounted || !widget.current()) return;
      setState(() {
        syncResult = result;
        rows = const [];
        target = null;
        revision = null;
        counts = null;
        harvestTotals = null;
        calendar = null;
        browseRows = null;
        browseDetail = null;
        browseLabel = null;
        clearFields();
      });
    });
  }

  Map<String, int>? inventorySyncCounts;
  List<FarmSyncReview>? syncReviews;
  FarmSyncReview? selectedReview;
  bool reviewConsent = false;
  Map<String, Object?>? remoteReview;
  Future<void> loadSyncReviews({String? after}) => perform(() async {
    final data = await widget.auth.syncReviews(widget.org, after: after);
    if (mounted && widget.current()) {
      setState(() {
        syncReviews = data;
        selectedReview = null;
        reviewConsent = false;
        remoteReview = null;
      });
    }
  });
  Future<void> acknowledgeReview() async {
    final item = selectedReview, password = syncLocalPassword.text;
    if (item == null || !reviewConsent) return;
    syncLocalPassword.clear();
    setState(() => reviewConsent = false);
    await perform(() async {
      await widget.auth.acknowledgeSyncReview(
        widget.org,
        item.id,
        password,
        consent: true,
      );
      if (mounted && widget.current()) {
        setState(() {
          syncReviews = null;
          selectedReview = null;
          remoteReview = null;
          notice =
              'Revisión registrada en auditoría; el conflicto sigue pendiente.';
        });
      }
    });
  }

  Future<void> loadRemoteReview() async {
    final item = selectedReview;
    if (item == null || item.status != 'conflict' || !syncConsent) return;
    final server = syncServer.text,
        organization = syncOrganization.text,
        user = syncUser.text,
        onlinePassword = syncOnlinePassword.text,
        localPassword = syncLocalPassword.text;
    syncOnlinePassword.clear();
    syncLocalPassword.clear();
    setState(() {
      syncConsent = false;
      remoteReview = null;
    });
    await perform(() async {
      final result = await widget.auth.previewSyncConflict(
        widget.org,
        item.id,
        localPassword: localPassword,
        server: server,
        onlineUser: user,
        onlinePassword: onlinePassword,
        onlineOrganization: organization,
        consent: true,
      );
      if (mounted && widget.current() && selectedReview?.id == item.id) {
        setState(() => remoteReview = result);
      }
    });
  }

  Future<void> acceptRemoteProducer() async {
    final item = selectedReview, remote = remoteReview;
    if (item == null ||
        !const ['producer', 'plot'].contains(item.kind) ||
        item.operation != 'update' ||
        item.status != 'conflict' ||
        remote == null ||
        remote['archived'] != false ||
        remote['version'] is! int ||
        !syncConsent) {
      return;
    }
    final version = remote['version'] as int;
    if (version <= item.baseVersion) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aceptar versión remota'),
        content: const Text(
          'Se descartará únicamente esta edición local de los datos del productor o parcela; se conserva su relación original y las coordenadas y límites privados. Se conservará la operación rechazada y su historial. Si cambió la versión o hay otros pendientes, no se aplicará ningún cambio.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Aceptar versión remota'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !widget.current() ||
        selectedReview?.id != item.id) {
      return;
    }
    final server = syncServer.text,
        organization = syncOrganization.text,
        user = syncUser.text,
        onlinePassword = syncOnlinePassword.text,
        localPassword = syncLocalPassword.text;
    syncOnlinePassword.clear();
    syncLocalPassword.clear();
    setState(() {
      syncConsent = false;
      remoteReview = null;
    });
    await perform(() async {
      final count = await widget.auth.acceptRemoteProducerConflict(
        widget.org,
        item.id,
        version,
        localPassword: localPassword,
        server: server,
        onlineUser: user,
        onlinePassword: onlinePassword,
        onlineOrganization: organization,
        consent: true,
        kind: item.kind,
      );
      if (mounted && widget.current()) {
        setState(() {
          syncReviews = null;
          selectedReview = null;
          rows = const [];
          target = null;
          revision = null;
          counts = null;
          harvestTotals = null;
          calendar = null;
          browseRows = null;
          browseDetail = null;
          browseLabel = null;
          clearFields();
          notice =
              'Edición local rechazada y versión remota aplicada. Cambios recibidos: $count.';
        });
      }
    });
  }

  Future<void> reviewInventoryMetadata({bool commit = false}) async {
    if (!ready || !syncConsent || commit && inventoryPlan == null) return;
    final pin = commit ? inventoryPlan!.digest : null;
    if (commit) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirmar conciliación de catálogo'),
          content: const Text(
            'Se conservarán las versiones remotas de todos los nombres y categorías revisados. Las ediciones locales quedarán rechazadas con evidencia, nunca confirmadas. Se aplicará la página de cambios remotos en una sola transacción. Si el plan cambió, no se modificará nada.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar plan'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || !widget.current()) return;
    }
    final server = syncServer.text,
        organization = syncOrganization.text,
        user = syncUser.text,
        remote = syncOnlinePassword.text,
        local = syncLocalPassword.text;
    syncOnlinePassword.clear();
    syncLocalPassword.clear();
    setState(() {
      syncConsent = false;
      inventoryPlan = null;
    });
    await perform(() async {
      final plan = await widget.auth.reconcileInventoryMetadata(
        widget.org,
        localPassword: local,
        server: server,
        onlineUser: user,
        onlinePassword: remote,
        onlineOrganization: organization,
        consent: true,
        approvedDigest: pin,
      );
      if (mounted && widget.current()) {
        setState(() {
          if (plan.committed) {
            syncReviews = null;
            selectedReview = null;
            remoteReview = null;
            inventorySyncCounts = null;
            stock = null;
            movements = null;
            rows = const [];
            target = null;
            revision = null;
            browseRows = null;
            browseDetail = null;
            browseLabel = null;
            clearFields();
            notice =
                'Conciliación confirmada: ${plan.edits.length} ediciones rechazadas; ${plan.batches} lotes remotos aplicados.';
          } else {
            inventoryPlan = plan;
            notice =
                'Plan consultado sin modificar datos. Revisa las diferencias y vuelve a autenticarte para confirmar.';
          }
        });
      }
    });
  }

  Future<void> recoverInventoryReceipts() async {
    if (!ready || !syncConsent) return;
    final server = syncServer.text,
        user = syncUser.text,
        organization = syncOrganization.text,
        online = syncOnlinePassword.text,
        local = syncLocalPassword.text;
    syncOnlinePassword.clear();
    syncLocalPassword.clear();
    setState(() {
      syncConsent = false;
      inventoryPlan = null;
    });
    await perform(() async {
      final r = await widget.auth.recoverInventoryReceipts(
        widget.org,
        localPassword: local,
        server: server,
        onlineUser: user,
        onlinePassword: online,
        onlineOrganization: organization,
        consent: true,
      );
      if (mounted && widget.current()) {
        setState(() {
          syncReviews = null;
          selectedReview = null;
          remoteReview = null;
          inventorySyncCounts = null;
          stock = null;
          movements = null;
          notice =
              'Confirmaciones recuperadas: ${r.confirmed}. ${r.blocked ? 'La siguiente operación no tiene una confirmación verificable; permanece bloqueada.' : 'No se enviaron operaciones ni se alteraron existencias.'}';
        });
      }
    });
  }

  Future<void> reviewDivergence({bool commit = false}) async {
    if (!ready ||
        !syncConsent ||
        commit &&
            (divergencePlan == null || divergencePlan!.recoverable == 0)) {
      return;
    }
    final digest = commit ? divergencePlan!.digest : null;
    final server = syncServer.text,
        user = syncUser.text,
        organization = syncOrganization.text,
        online = syncOnlinePassword.text,
        local = syncLocalPassword.text;
    syncOnlinePassword.clear();
    syncLocalPassword.clear();
    setState(() {
      syncConsent = false;
      inventoryPlan = null;
      divergencePlan = null;
    });
    await perform(() async {
      final plan = await widget.auth.reviewInventoryDivergence(
        widget.org,
        localPassword: local,
        server: server,
        onlineUser: user,
        onlinePassword: online,
        onlineOrganization: organization,
        consent: true,
        approvedDigest: digest,
      );
      if (mounted && widget.current()) {
        setState(() {
          if (commit) {
            notice =
                'Recibos recuperados: ${plan.confirmed}. Revisa nuevamente los conflictos restantes; no se cambiaron saldos.';
            syncReviews = null;
            selectedReview = null;
            remoteReview = null;
            inventorySyncCounts = null;
            stock = null;
            movements = null;
          } else {
            divergencePlan = plan;
            notice =
                'Plan consultado sin cambiar registros. Se exigirá la misma evidencia al confirmar.';
          }
        });
      }
    });
  }

  Widget mixedInventoryReview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Divergencias mixtas: verifica también los lotes posteriores a un conflicto. Los pares uso/consumo son indivisibles. Solo se confirma el prefijo con recibos exactos; no se compensan operaciones nunca aceptadas.',
      ),
      OutlinedButton.icon(
        onPressed: ready && syncConsent ? () => reviewDivergence() : null,
        icon: const Icon(Icons.fact_check_outlined),
        label: const Text('Consultar divergencias mixtas'),
      ),
      if (divergencePlan case final plan?) ...[
        Text(
          'Operaciones recuperables: ${plan.recoverable}. ${plan.truncated ? 'Se muestran hasta ocho operaciones; hay más pendientes.' : ''}',
        ),
        for (final entry in plan.entries)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${entry.name} · ${entry.kind}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(
                    'Local: ${const {'pending': 'pendiente', 'syncing': 'en envío', 'conflict': 'en conflicto', 'failed': 'rechazada'}[entry.localState]} · ${entry.operations} operación(es)',
                  ),
                  Text(
                    'Servidor: ${const {'confirmed': 'recibo exacto', 'not_found': 'sin recibo', 'mismatch': 'evidencia incompatible'}[entry.remoteState]}',
                  ),
                  if (entry.remoteVersion != null)
                    Text(
                      'Versión de base ${entry.baseVersion} · remota ${entry.remoteVersion} · saldo remoto ${(entry.remoteBalanceMilli ?? 0) / 1000} ${entry.unit} (solo consulta)',
                    ),
                  Text(
                    entry.recoverable
                        ? 'Puede recuperar la confirmación.'
                        : 'Bloqueado: revisa dependencias y confirma movimientos previamente aceptados; no se ajusta el saldo con esta operación.',
                  ),
                ],
              ),
            ),
          ),
        if (plan.recoverable > 0)
          FilledButton(
            onPressed: ready && syncConsent
                ? () => reviewDivergence(commit: true)
                : null,
            child: const Text('Confirmar recuperación de recibos revisados'),
          ),
        const Text(
          'Si falta un recibo de consumo rechazado, el inventario conserva el bloqueo. El reintento autorizado del original solo procede cuando cambió la condición de negocio y la evidencia sigue vigente.',
        ),
        TextButton(
          onPressed: ready ? () => setState(() => divergencePlan = null) : null,
          child: const Text('Descartar revisión'),
        ),
      ],
    ],
  );
  Widget inventoryMetadataReview() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      OutlinedButton.icon(
        onPressed: ready && syncConsent ? recoverInventoryReceipts : null,
        icon: const Icon(Icons.sync),
        label: const Text('Recuperar confirmaciones sin reenviar movimientos'),
      ),
      const Text(
        'Conciliación de catálogo: permite resolver hasta ocho ediciones de nombres y categorías obsoletas. No se aplica a consumos, entradas, ajustes, reversiones ni creaciones pendientes. Si existe un movimiento incompatible, el inventario permanece bloqueado para revisión.',
      ),
      OutlinedButton.icon(
        onPressed: ready && syncConsent
            ? () => reviewInventoryMetadata()
            : null,
        icon: const Icon(Icons.compare_arrows),
        label: const Text('Consultar plan de conciliación'),
      ),
      if (inventoryPlan case final plan?) ...[
        Text('${plan.edits.length} ediciones · ${plan.batches} lotes remotos'),
        for (final edit in plan.edits)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Revisión local ${edit.localRevision} · versión ${edit.baseVersion} → ${edit.remoteVersion}',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  Text('Local: ${edit.localName} · ${edit.localCategory}'),
                  Text('Remoto: ${edit.remoteName} · ${edit.remoteCategory}'),
                ],
              ),
            ),
          ),
        FilledButton(
          onPressed: ready && syncConsent
              ? () => reviewInventoryMetadata(commit: true)
              : null,
          child: const Text('Aceptar las versiones remotas revisadas'),
        ),
        TextButton(
          onPressed: ready ? () => setState(() => inventoryPlan = null) : null,
          child: const Text('Descartar plan'),
        ),
      ],
    ],
  );
  List<String> _reviewValues(String payload) {
    try {
      final row = jsonDecode(payload);
      if (row is! Map) return const ['Registro no disponible.'];
      final labels = {
        'full_name': 'Nombre',
        'community': 'Comunidad',
        'name': 'Nombre',
        'category': 'Categoría',
        'location': 'Ubicación',
        'area_hectares': 'Superficie (ha)',
        'crop_name': 'Cultivo',
        'variety': 'Variedad',
        'status': 'Estado',
        'activity_type': 'Actividad',
        'description': 'Descripción',
        'performed_at': 'Fecha',
        'unit_of_measure': 'Unidad',
        'kind': 'Tipo de movimiento',
        'reason': 'Motivo',
      };
      return [
        for (final field in labels.entries)
          if (row[field.key] != null) '${field.value}: ${row[field.key]}',
        if (row['quantity_milli'] case final int qty) 'Cantidad: ${qty / 1000}',
        if (row['harvest_quantity_milli'] case final int qty)
          'Cosecha: ${qty / 1000}',
      ];
    } catch (_) {
      return const ['Registro no disponible.'];
    }
  }

  Widget syncReviewPanel() {
    final item = selectedReview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          onPressed: ready ? () => loadSyncReviews() : null,
          child: const Text('Revisar rechazos y conflictos conservados'),
        ),
        if (syncReviews?.isEmpty == true)
          const Text('Sin rechazos o conflictos locales.'),
        for (final review in syncReviews ?? const <FarmSyncReview>[])
          ListTile(
            title: Text('${review.kind} · ${review.operation}'),
            subtitle: Text(
              '${review.status} · ${review.created} · ${review.reason}',
            ),
            selected: item?.id == review.id,
            onTap: ready
                ? () => setState(() {
                    selectedReview = review;
                    reviewConsent = false;
                    remoteReview = null;
                  })
                : null,
          ),
        if (syncReviews?.length == 25)
          TextButton(
            onPressed: ready
                ? () => loadSyncReviews(after: syncReviews!.last.id)
                : null,
            child: const Text('Más operaciones'),
          ),
        if (item != null) ...[
          Text(
            'Versión base: ${item.baseVersion} · revisión local: ${item.localRevision}',
          ),
          const Text('Operación local registrada:'),
          for (final line in _reviewValues(item.localPayload)) Text(line),
          Text(
            item.remoteEvidence == null
                ? 'Sin evidencia remota guardada.'
                : 'Existe evidencia de conflicto conservada; consulta el estado remoto para revisar los valores.',
          ),
          Text(
            item.reviewedAt == null
                ? 'Sin revisión registrada.'
                : 'Última revisión: ${item.reviewedAt}',
          ),
          if (item.status == 'conflict')
            OutlinedButton(
              onPressed: ready && syncConsent ? loadRemoteReview : null,
              child: const Text('Consultar estado remoto con credenciales QA'),
            ),
          if (remoteReview != null) ...[
            Text(
              remoteReview!['exists'] == true
                  ? 'Estado remoto en el momento de la consulta · versión ${remoteReview!['version']}'
                  : 'Registro remoto no encontrado para este tipo y recurso.',
            ),
            if (remoteReview!['exists'] == true) ...[
              if (remoteReview!['archived'] == true)
                const Text('Registro remoto archivado.'),
              if (remoteReview!['balanceMilli'] case final int balance)
                Text(
                  'Existencias remotas: ${balance / 1000} ${((remoteReview!['payload'] as Map)['unit_of_measure'])}',
                ),
              const Text('Valores remotos registrados (solo consulta):'),
              if (remoteReview!['payload'] case final Map payload)
                for (final e in const {
                  'full_name': 'Nombre',
                  'community': 'Comunidad',
                  'name': 'Nombre',
                  'location': 'Ubicación',
                  'area_hectares': 'Superficie (ha)',
                  'crop_name': 'Cultivo',
                  'variety': 'Variedad',
                  'status': 'Estado',
                  'activity_type': 'Actividad',
                  'description': 'Descripción',
                  'performed_at': 'Fecha',
                  'category': 'Categoría',
                }.entries)
                  if (payload[e.key] != null)
                    Text('${e.value}: ${payload[e.key]}'),
            ],
            if (const ['producer', 'plot'].contains(item.kind) &&
                item.operation == 'update' &&
                item.status == 'conflict' &&
                remoteReview!['archived'] == false &&
                remoteReview!['version'] is int &&
                (remoteReview!['version'] as int) > item.baseVersion) ...[
              const Text(
                'Alternativa: conservar la versión remota, descartando esta única edición local. Vuelve a introducir las contraseñas y el consentimiento.',
              ),
              OutlinedButton(
                onPressed: ready && syncConsent ? acceptRemoteProducer : null,
                child: const Text('Aceptar versión remota revisada'),
              ),
            ],
            const Text(
              'Esta lectura no confirma el envío, no modifica el saldo ni sustituye la comprobación transaccional.',
            ),
          ],
          const Text(
            'Puedes solicitar un nuevo intento exacto del primer conflicto con las credenciales y el consentimiento de sincronización indicados abajo. Se conserva la operación original; si el servidor no confirma, el conflicto sigue pendiente. No se cambian versiones ni existencias para forzar una conciliación.',
          ),
          if (item.status == 'conflict')
            OutlinedButton(
              onPressed: ready && syncConsent
                  ? () => runSync(retryConflictId: item.id)
                  : null,
              child: const Text(
                'Reintentar operación original con confirmación remota',
              ),
            ),
          CheckboxListTile(
            value: reviewConsent,
            onChanged: ready
                ? (v) => setState(() => reviewConsent = v == true)
                : null,
            title: const Text(
              'Registrar que he revisado esta operación, sin resolverla.',
            ),
          ),
          FilledButton(
            onPressed: ready && reviewConsent ? acknowledgeReview : null,
            child: const Text(
              'Registrar revisión con contraseña local indicada abajo',
            ),
          ),
          TextButton(
            onPressed: ready
                ? () => setState(() {
                    selectedReview = null;
                    remoteReview = null;
                  })
                : null,
            child: const Text('Cerrar revisión'),
          ),
        ],
      ],
    );
  }

  Widget syncPanel() {
    if (!farmSyncEnabled ||
        widget.access.roles.length != 1 ||
        !widget.access.roles.contains('Owner')) {
      return const SizedBox.shrink();
    }
    return ExpansionTile(
      title: const Text('Sincronización agrícola · QA'),
      children: [
        Text(
          inventoryClientEnabled
              ? 'Solo datos ficticios. Inventario por lotes QA: no se sobrescriben existencias; un conflicto detiene el lote.'
              : 'Solo datos ficticios. Conecta una organización de propietario único a su cuenta online de prueba. Insumos e inventario permanecen locales. No introduzcas contraseñas reales.',
        ),
        if (inventoryClientEnabled) ...[
          OutlinedButton(
            onPressed: ready
                ? () => perform(() async {
                    final counts = await widget.auth.inventorySyncStatus(
                      widget.org,
                    );
                    if (mounted && widget.current()) {
                      setState(() => inventorySyncCounts = counts);
                    }
                  })
                : null,
            child: const Text('Consultar estado de inventario'),
          ),
          if (inventorySyncCounts != null)
            for (final e in const {
              'pending': 'Pendientes',
              'syncing': 'En envío/reintento',
              'synced': 'Confirmadas',
              'failed': 'Rechazadas',
              'conflict': 'En conflicto',
            }.entries)
              Text('${e.value}: ${inventorySyncCounts![e.key] ?? 0}'),
        ],
        if (inventoryClientEnabled) ...[
          mixedInventoryReview(),
          inventoryMetadataReview(),
        ],
        syncReviewPanel(),
        TextField(
          controller: syncServer,
          enabled: ready,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Dirección HTTPS del servicio QA',
          ),
        ),
        TextField(
          controller: syncOrganization,
          enabled: ready,
          decoration: const InputDecoration(
            labelText: 'Nombre exacto de organización online',
          ),
        ),
        TextField(
          controller: syncUser,
          enabled: ready,
          decoration: const InputDecoration(labelText: 'Usuario online QA'),
        ),
        TextField(
          controller: syncOnlinePassword,
          enabled: ready,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Contraseña online QA'),
        ),
        TextField(
          controller: syncLocalPassword,
          enabled: ready,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Confirma tu contraseña local QA',
          ),
        ),
        CheckboxListTile(
          value: syncConsent,
          onChanged: ready
              ? (v) => setState(() => syncConsent = v == true)
              : null,
          title: const Text(
            'Autorizo el envío de registros ficticios al servicio indicado y el vínculo permanente de estas organizaciones.',
          ),
        ),
        FilledButton(
          onPressed: ready && syncConsent ? () => runSync() : null,
          child: const Text('Sincronizar ahora'),
        ),
        if (syncResult != null)
          Semantics(
            liveRegion: true,
            child: Text(
              'Enviados: ${syncResult!.uploaded} · Recibidos: ${syncResult!.downloaded} · Solo locales: ${syncResult!.localOnly}. ${switch (syncResult!.state) {
                'complete' => 'Página confirmada.',
                'limited' => 'Quedan operaciones; puedes continuar después.',
                'retry' => 'Envío conservado para reintentar.',
                'conflict' => 'Conflicto conservado; no se sobrescribieron los datos.',
                'denied' => 'Autorización denegada.',
                'rejected' => 'Solicitud rechazada; operación conservada.',
                _ => 'Pendiente.',
              }}',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = action, actions = available;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Text(
          'Gestión agrícola · QA',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const Text(
          'Solo datos sintéticos. Los cambios permanecen en el paquete de prueba.',
        ),
        OutlinedButton.icon(
          onPressed: ready
              ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ActiveRecallPage(),
                  ),
                )
              : null,
          icon: const Icon(Icons.school_outlined),
          label: const Text('Practicar Active Recall'),
        ),
        AgroCard(child: syncPanel()),
        AgroCard(child: browsePanel()),
        const Divider(),
        ExpansionTile(
          title: Text(a == null ? 'Seleccionar operación' : names[a]!),
          children: [
            for (final op in actions)
              ListTile(
                title: Text(names[op]!),
                selected: a == op,
                onTap: ready ? () => choose(op) : null,
              ),
          ],
        ),
        if (a != null && actions.contains(a)) ...[
          if (a.guardKind.isNotEmpty) ...[
            OutlinedButton(
              onPressed: ready ? () => load() : null,
              child: Text(
                a.operation == 'create'
                    ? 'Cargar registros relacionados'
                    : 'Cargar registros para editar',
              ),
            ),
            if (rows.isNotEmpty)
              ExpansionTile(
                title: Text(
                  rows.any((r) => r.id == target)
                      ? rows.firstWhere((r) => r.id == target).label
                      : 'Seleccionar registro',
                ),
                children: [
                  for (final r in rows)
                    ListTile(
                      title: Text(r.label),
                      selected: r.id == target,
                      onTap: ready ? () => select(r.id) : null,
                    ),
                ],
              ),
            if (cursor != null)
              TextButton(
                onPressed: ready ? () => load() : null,
                child: const Text('Primera página'),
              ),
            if (rows.length == 50)
              TextButton(
                onPressed: ready ? () => load(after: rows.last.id) : null,
                child: const Text('Página siguiente'),
              ),
          ],
          if (a.guardKind.isEmpty || target != null) ...[
            for (var i = 0; i < a.types.length; i++)
              if (!(a.entity == 'activity' &&
                  i >= 3 &&
                  controllers[0].text != 'harvest'))
                field(a, i),
            if (a.operation == 'archive')
              CheckboxListTile(
                value: confirmArchive,
                onChanged: ready
                    ? (v) => setState(() => confirmArchive = v == true)
                    : null,
                title: const Text(
                  'Confirmo el archivado. Se conservará el historial.',
                ),
              ),
            FilledButton(
              onPressed:
                  ready &&
                      (a.operation == 'create' || revision != null) &&
                      (a.operation != 'archive' || confirmArchive)
                  ? save
                  : null,
              child: Text(names[a]!),
            ),
          ],
        ],
        if (widget.access.permissions.contains('report.read'))
          OutlinedButton(
            onPressed: ready ? report : null,
            child: const Text('Actualizar indicadores agrícolas'),
          ),
        if (counts != null)
          AgroChartCard(
            title: 'Registros agrícolas autorizados',
            values: {
              for (final e in const {
                'producer': 'Productores',
                'plot': 'Parcelas',
                'cropBatch': 'Cultivos',
                'activity': 'Actividades',
              }.entries)
                if (counts!.containsKey(e.key)) e.value: counts![e.key]!,
            },
          ),
        if (harvestTotals != null)
          for (final e in harvestTotals!.entries)
            Text('Cosechado: ${formatMilli(e.value)} ${e.key}'),
        if (permitted('crop.read'))
          OutlinedButton(
            onPressed: ready ? () => calendarPage() : null,
            child: const Text('Calendario de cosechas'),
          ),
        if (calendar != null) ...[
          if (calendar!.isEmpty)
            const Text('No hay cosechas estimadas en esta página.'),
          for (final c in calendar!)
            ListTile(title: Text(c.crop), subtitle: Text(c.day)),
          if (calendarCursor != null)
            TextButton(
              onPressed: ready ? () => calendarPage() : null,
              child: const Text('Primeras fechas'),
            ),
          if (calendar!.length == 50)
            TextButton(
              onPressed: ready
                  ? () => calendarPage(after: calendar!.last)
                  : null,
              child: const Text('Más fechas'),
            ),
        ],
        movementEditor(),
        if (globalInventory &&
            widget.access.permissions.contains('inventory.read'))
          OutlinedButton(
            onPressed: ready ? () => inventory() : null,
            child: const Text('Consultar existencias'),
          ),
        if (stock != null) ...[
          for (final s in stock!)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.name),
              subtitle: Text('${formatMilli(s.milli)} ${s.unit}'),
            ),
          if (stockCursor != null)
            TextButton(
              onPressed: ready ? () => inventory() : null,
              child: const Text('Primera página de stock'),
            ),
          if (stock!.length == 50)
            TextButton(
              onPressed: ready ? () => inventory(after: stock!.last.id) : null,
              child: const Text('Más existencias'),
            ),
        ],
        if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
      ],
    );
  }
}
