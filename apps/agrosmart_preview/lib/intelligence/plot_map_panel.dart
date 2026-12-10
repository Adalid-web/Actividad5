import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;
import '../auth/local_auth.dart';
import 'plot_map_model.dart';
import 'plot_boundary.dart';
import 'desktop_worker.dart';
import 'local_raster_map.dart';
import '../build_capabilities.dart';

/// Local coordinate sketch, not a road/satellite map or cadastral survey.
/// Coordinates originate from the user; no geolocation or tile service calls.
class PlotMapPanel extends StatefulWidget {
  final LocalAuth auth;
  final String org;
  final bool editable, enabled;
  final bool Function() current, begin;
  final VoidCallback end;
  const PlotMapPanel({
    super.key,
    required this.auth,
    required this.org,
    required this.editable,
    required this.enabled,
    required this.current,
    required this.begin,
    required this.end,
  });
  @override
  State<PlotMapPanel> createState() => _PlotMapPanelState();
}

class _PlotMapPanelState extends State<PlotMapPanel> {
  List<PlotMapPoint>? _rows;
  String? _mapPageAfter;
  PlotMapPoint? _selected;
  final lat = TextEditingController(), lon = TextEditingController();
  final boundaryText = TextEditingController();
  PlotBoundary? boundary;
  bool boundaryLoaded = false, boundaryConfirm = false;
  final transform = TransformationController();
  bool busy = false, confirm = false, locationConsent = false;
  static const location = MethodChannel('com.agrosmart/private_location_v1');
  bool get locationSupported =>
      modelRegistryEnabled &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;
  String? notice;
  bool get ready => widget.enabled && !busy && widget.current();
  @override
  void dispose() {
    if (locationSupported) {
      location.invokeMethod<void>('cancel').catchError((_) {});
    }
    lat.dispose();
    lon.dispose();
    boundaryText.dispose();
    transform.dispose();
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
    } catch (_) {
      if (mounted && widget.current()) {
        setState(
          () => notice =
              'Operación no completada. Comprueba coordenadas, versión y permisos.',
        );
      }
    } finally {
      widget.end();
      if (mounted) setState(() => busy = false);
    }
  }

  void resetBoundary() {
    boundary = null;
    boundaryLoaded = false;
    boundaryConfirm = false;
    boundaryText.clear();
  }

  void select(PlotMapPoint p) {
    if (!ready) return;
    setState(() {
      _selected = p;
      resetBoundary();
      lat.text = p.latitude?.toStringAsFixed(6) ?? '';
      lon.text = p.longitude?.toStringAsFixed(6) ?? '';
      confirm = false;
    });
  }

  Future<void> load({String? after}) => run(() async {
    final rows = await widget.auth.farmPlotMap(widget.org, after: after);
    if (mounted && widget.current()) {
      setState(() {
        _rows = rows;
        _mapPageAfter = after;
        _selected = null;
        resetBoundary();
        lat.clear();
        lon.clear();
        confirm = false;
        transform.value = transform.value.clone()..setIdentity();
      });
    }
  });
  Future<void> locate({bool permission = false}) => run(() async {
    final observed = widget.auth.session, point = _selected;
    if (!locationSupported ||
        !locationConsent ||
        observed == null ||
        point == null) {
      return;
    }
    setState(() => locationConsent = false);
    if (permission) {
      final ok = await location.invokeMethod<bool>('permission');
      if (mounted &&
          widget.current() &&
          identical(widget.auth.session, observed)) {
        setState(
          () => notice = ok == true
              ? 'Permiso disponible; solicita la posición de nuevo.'
              : 'Permiso no disponible.',
        );
      }
      return;
    }
    final raw = await location.invokeMapMethod<String, Object?>('locate');
    if (!mounted ||
        !widget.current() ||
        !identical(widget.auth.session, observed) ||
        _selected?.id != point.id) {
      return;
    }
    if (raw == null ||
        raw['latitude'] is! num ||
        raw['longitude'] is! num ||
        raw['accuracyMeters'] is! num) {
      setState(() => notice = 'No se obtuvo una posición reciente.');
      return;
    }
    final a = (raw['latitude'] as num).toDouble(),
        b = (raw['longitude'] as num).toDouble(),
        accuracy = (raw['accuracyMeters'] as num).toDouble();
    if (!a.isFinite ||
        !b.isFinite ||
        !accuracy.isFinite ||
        a.abs() > 90 ||
        b.abs() > 180 ||
        accuracy < 0 ||
        accuracy > 1000) {
      throw const FormatException();
    }
    setState(() {
      lat.text = a.toStringAsFixed(5);
      lon.text = b.toStringAsFixed(5);
      confirm = false;
      notice =
          'Posición aproximada (precisión informada: ${accuracy.toStringAsFixed(0)} m). Revisa y confirma antes de guardar.';
    });
  });
  Future<void> save({bool clear = false}) => run(() async {
    final point = _selected, session = widget.auth.session;
    if (point == null || session == null || !confirm || !widget.editable) {
      return;
    }
    final a = clear ? null : double.tryParse(lat.text.replaceAll(',', '.')),
        b = clear ? null : double.tryParse(lon.text.replaceAll(',', '.'));
    if (!clear && (a == null || b == null)) throw const FormatException();
    await widget.auth.setPlotCoordinates(
      widget.org,
      point.id,
      a,
      b,
      revision: point.revision,
      expected: session,
    );
    if (mounted && widget.current()) {
      setState(() {
        _rows = null;
        _selected = null;
        resetBoundary();
        confirm = false;
        lat.clear();
        lon.clear();
        notice = 'Coordenadas actualizadas. Carga de nuevo las parcelas.';
      });
    }
  });
  Future<void> loadBoundary() => run(() async {
    final p = _selected, session = widget.auth.session;
    if (p == null || session == null) return;
    final value = await widget.auth.farmPlotBoundary(
      widget.org,
      p.id,
      expected: session,
    );
    if (mounted && widget.current() && p.id == _selected?.id) {
      setState(() {
        boundary = value;
        boundaryLoaded = true;
        boundaryConfirm = false;
        boundaryText.text = value?.toText() ?? '';
      });
    }
  });
  Future<void> saveBoundary({bool clear = false}) => run(() async {
    final p = _selected, session = widget.auth.session;
    if (p == null ||
        session == null ||
        !boundaryLoaded ||
        !boundaryConfirm ||
        !widget.editable) {
      return;
    }
    final value = clear ? null : PlotBoundary.fromText(boundaryText.text);
    await widget.auth.setPlotBoundary(
      widget.org,
      p.id,
      value,
      revision: boundary?.revision,
      expected: session,
    );
    if (mounted && widget.current()) {
      setState(() {
        resetBoundary();
        notice = 'Límite actualizado. Carga de nuevo el polígono.';
      });
    }
  });
  Widget diagram(List<PlotMapPoint> rows) {
    final points = rows.where((p) => p.located).toList();
    if (points.isEmpty) {
      return const Text('No hay coordenadas registradas en esta página.');
    }
    final lats = points.map((p) => p.latitude!).toList(),
        lons = points.map((p) => p.longitude!).toList();
    final minLat = lats.reduce(math.min),
        maxLat = lats.reduce(math.max),
        minLon = lons.reduce(math.min),
        maxLon = lons.reduce(math.max);
    final dy = math.max(.0001, maxLat - minLat),
        dx = math.max(.0001, maxLon - minLon);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Norte arriba · esquema de posiciones registradas, sin escala ni límites catastrales.',
        ),
        Container(
          height: 270,
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.outline),
            borderRadius: BorderRadius.circular(12),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: LayoutBuilder(
              builder: (context, c) => InteractiveViewer(
                transformationController: transform,
                minScale: 1,
                maxScale: 5,
                child: Stack(
                  children: [
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Text(
                        'N ↑',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                    ),
                    for (final p in points)
                      Positioned(
                        left:
                            16 +
                            (c.maxWidth - 64) * ((p.longitude! - minLon) / dx),
                        top: 24 + 190 * (1 - (p.latitude! - minLat) / dy),
                        child: IconButton(
                          tooltip: p.label,
                          onPressed: ready ? () => select(p) : null,
                          icon: Icon(
                            Icons.location_on,
                            color: _selected?.id == p.id
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.tertiary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        OutlinedButton(
          onPressed: ready
              ? () => setState(
                  () =>
                      transform.value = transform.value.clone()..setIdentity(),
                )
              : null,
          child: const Text('Restablecer vista'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current()) return const SizedBox.shrink();
    final rows = _rows, p = _selected;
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
                  'Plano offline de parcelas',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const Text(
                'Coordenadas manuales privadas, sin envío externo. La vista muestra posiciones relativas de hasta 50 parcelas autorizadas. No mide distancias ni sustituye un mapa georreferenciado.',
              ),
              OutlinedButton(
                onPressed: ready ? () => load() : null,
                child: const Text('Cargar parcelas'),
              ),
              if (rows != null) ...[
                diagram(rows),
                for (final row in rows)
                  ListTile(
                    title: Text(row.label),
                    subtitle: Text(
                      row.located
                          ? '${row.latitude!.toStringAsFixed(6)}, ${row.longitude!.toStringAsFixed(6)}'
                          : 'Sin coordenadas',
                    ),
                    selected: p?.id == row.id,
                    onTap: ready ? () => select(row) : null,
                  ),
                if (rows.length == 50)
                  TextButton(
                    onPressed: ready ? () => load(after: rows.last.id) : null,
                    child: const Text('Siguiente página'),
                  ),
              ],
              if (p != null && libraryEnabled) ...[
                OutlinedButton(
                  onPressed: ready ? loadBoundary : null,
                  child: const Text('Cargar delimitación'),
                ),
                if (boundary != null) ...[
                  Semantics(
                    label: 'Polígono aproximado de la parcela',
                    image: true,
                    child: SizedBox(
                      height: 200,
                      child: CustomPaint(
                        painter: BoundaryPainter(
                          boundary!,
                          Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    'Área geográfica aproximada: ${boundary!.areaHa.toStringAsFixed(3)} ha. No sustituye un levantamiento topográfico.',
                  ),
                ],
                if (boundaryLoaded && boundary == null)
                  const Text('Sin delimitación registrada.'),
                if (boundaryLoaded && widget.editable) ...[
                  TextField(
                    controller: boundaryText,
                    enabled: ready,
                    maxLength: 10000,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText:
                          'Vértices: latitud longitud, una pareja por línea; punto decimal',
                    ),
                  ),
                  CheckboxListTile(
                    value: boundaryConfirm,
                    onChanged: ready
                        ? (v) => setState(() => boundaryConfirm = v == true)
                        : null,
                    title: const Text(
                      'Confirmo guardar o retirar el límite privado.',
                    ),
                  ),
                  FilledButton(
                    onPressed: ready && boundaryConfirm
                        ? () => saveBoundary()
                        : null,
                    child: const Text('Guardar polígono'),
                  ),
                  if (boundary != null)
                    TextButton(
                      onPressed: ready && boundaryConfirm
                          ? () => saveBoundary(clear: true)
                          : null,
                      child: const Text('Retirar polígono'),
                    ),
                ],
              ],
              if (p != null && p.located && desktopWorkerSupported)
                LocalRasterMap(
                  key: ValueKey('${p.id}:${p.revision}'),
                  point: p,
                  boundary: boundary,
                  enabled: ready,
                  current: widget.current,
                  reauthorize: () async {
                    final session = widget.auth.session;
                    if (session == null || !widget.current()) return false;
                    // Re-read this same page rather than allowing a cached marker after revocation.
                    final page = await widget.auth.farmPlotMap(
                      widget.org,
                      after: _rows == null || _rows!.isEmpty
                          ? null
                          : _mapPageAfter,
                    );
                    return widget.current() &&
                        identical(widget.auth.session, session) &&
                        page.any(
                          (row) =>
                              row.id == p.id &&
                              row.revision == p.revision &&
                              row.latitude == p.latitude &&
                              row.longitude == p.longitude,
                        );
                  },
                ),
              if (p != null && widget.editable) ...[
                Text('Parcela: ${p.label}'),
                if (locationSupported) ...[
                  CheckboxListTile(
                    value: locationConsent,
                    onChanged: ready
                        ? (v) => setState(() => locationConsent = v == true)
                        : null,
                    title: const Text(
                      'Autorizo una ubicación puntual, solo local. No se guardará automáticamente.',
                    ),
                  ),
                  OutlinedButton(
                    onPressed: ready && locationConsent
                        ? () => locate(permission: true)
                        : null,
                    child: const Text('Solicitar permiso de ubicación'),
                  ),
                  OutlinedButton(
                    onPressed: ready && locationConsent ? () => locate() : null,
                    child: const Text('Obtener posición actual'),
                  ),
                ],
                TextField(
                  controller: lat,
                  enabled: ready,
                  maxLength: 16,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Latitud (-90 a 90)',
                  ),
                ),
                TextField(
                  controller: lon,
                  enabled: ready,
                  maxLength: 16,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Longitud (-180 a 180)',
                  ),
                ),
                CheckboxListTile(
                  value: confirm,
                  onChanged: ready
                      ? (v) => setState(() => confirm = v == true)
                      : null,
                  title: const Text(
                    'Confirmo guardar o retirar estas coordenadas locales',
                  ),
                ),
                FilledButton(
                  onPressed: ready && confirm ? save : null,
                  child: const Text('Guardar coordenadas'),
                ),
                if (p.located)
                  TextButton(
                    onPressed: ready && confirm
                        ? () => save(clear: true)
                        : null,
                    child: const Text('Retirar coordenadas'),
                  ),
              ],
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

class BoundaryPainter extends CustomPainter {
  final PlotBoundary boundary;
  final Color color;
  BoundaryPainter(this.boundary, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final p = boundary.vertices,
        lats = p.map((v) => v.lat),
        lons = p.map((v) => v.lon);
    final minLat = lats.reduce(math.min),
        maxLat = lats.reduce(math.max),
        minLon = lons.reduce(math.min),
        maxLon = lons.reduce(math.max);
    final dx = maxLon - minLon, dy = maxLat - minLat;
    final ratio = math.cos((minLat + maxLat) * math.pi / 360);
    final scale = math.min(
      (size.width - 24) / (dx * ratio),
      (size.height - 24) / dy,
    );
    final path = Path();
    for (var i = 0; i < p.length; i++) {
      final x = 12 + (p[i].lon - minLon) * ratio * scale,
          y = 12 + (maxLat - p[i].lat) * scale;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color.withAlpha(45));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant BoundaryPainter oldDelegate) =>
      oldDelegate.boundary != boundary || oldDelegate.color != color;
}
