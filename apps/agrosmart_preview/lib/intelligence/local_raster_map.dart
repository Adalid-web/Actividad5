import 'dart:math' as math;
import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'desktop_worker.dart';
import 'local_file_browser.dart';
import 'plot_map_model.dart';
import 'plot_boundary.dart';

class LocalRasterMap extends StatefulWidget {
  final PlotMapPoint point;
  final PlotBoundary? boundary;
  final bool enabled;
  final bool Function() current;
  final Future<bool> Function() reauthorize;
  const LocalRasterMap({
    super.key,
    required this.point,
    required this.boundary,
    required this.enabled,
    required this.current,
    required this.reauthorize,
  });
  @override
  State<LocalRasterMap> createState() => _LocalRasterMapState();
}

class _LocalRasterMapState extends State<LocalRasterMap> {
  final path = TextEditingController(), rights = TextEditingController();
  final worker = LocalComputeWorker();
  bool consent = false, busy = false;
  int z = 13, x = 0, y = 0, epoch = 0;
  Uint8List? image;
  String? attribution, name, notice;
  bool positioned = false;
  static Offset project(double lat, double lon, int z) {
    final n = (1 << z).toDouble(),
        phi = lat.clamp(-85.05112878, 85.05112878) * math.pi / 180;
    return Offset(
      ((lon + 180) / 360 * n).clamp(0, n - 1e-8).toDouble(),
      ((1 - math.log(math.tan(phi) + 1 / math.cos(phi)) / math.pi) / 2 * n)
          .clamp(0, n - 1e-8)
          .toDouble(),
    );
  }

  void reset() {
    epoch++;
    worker.cancel();
    image = null;
    attribution = null;
    name = null;
    positioned = false;
  }

  @override
  void dispose() {
    epoch++;
    worker.cancel();
    path.clear();
    rights.clear();
    path.dispose();
    rights.dispose();
    super.dispose();
  }

  Future<void> load(int nz, int nx, int ny) async {
    if (busy ||
        !widget.enabled ||
        !widget.current() ||
        !consent ||
        rights.text.trim().isEmpty ||
        path.text.trim().isEmpty) {
      return;
    }
    final max = (1 << nz) - 1;
    nx = nx.clamp(0, max).toInt();
    ny = ny.clamp(0, max).toInt();
    final token = ++epoch;
    setState(() {
      busy = true;
      image = null;
      notice = null;
      attribution = null;
      name = null;
      positioned = false;
    });
    bool current() => mounted && widget.current() && epoch == token;
    try {
      if (!await widget.reauthorize() || !current()) {
        throw StateError('Permission');
      }
      final result = await worker.mapTile(
        path.text.trim(),
        nz,
        nx,
        ny,
        current: current,
      );
      if (!current() || !await widget.reauthorize() || !current()) return;
      final status = result['status'],
          a = result['attribution'],
          n = result['name'];
      if (!const ['tile', 'missing'].contains(status) ||
          a is! String ||
          a.isEmpty ||
          a.length > 500 ||
          n is! String ||
          n.isEmpty ||
          n.length > 500) {
        throw const FormatException();
      }
      Uint8List? data;
      if (status == 'tile') {
        final s = result['jpeg'];
        if (s is! String || s.length > 120000) throw const FormatException();
        data = base64Decode(s);
        if (data.length < 4 || data[0] != 255 || data[1] != 216) {
          throw const FormatException();
        }
      }
      setState(() {
        z = nz;
        x = nx;
        y = ny;
        image = data;
        name = n;
        attribution = a;
        positioned = true;
        notice = data == null
            ? 'No hay cartografía para esta tesela. El plano privado sigue disponible.'
            : null;
      });
    } catch (_) {
      if (current()) {
        setState(
          () => notice =
              'Mapa local no disponible. Revisa archivo, atribución, permiso y cobertura.',
        );
      }
    } finally {
      if (mounted && epoch == token) setState(() => busy = false);
    }
  }

  Future<void> center(int zoom) async {
    final p = project(widget.point.latitude!, widget.point.longitude!, zoom);
    await load(zoom, p.dx.floor(), p.dy.floor());
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.current() || !widget.point.located || !desktopWorkerSupported) {
      return const SizedBox.shrink();
    }
    final ready = widget.enabled && !busy;
    final p = project(widget.point.latitude!, widget.point.longitude!, z),
        visible = positioned && p.dx.floor() == x && p.dy.floor() == y;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cartografía raster local',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Selecciona un archivo MBTiles raster obtenido con autorización. No se envían coordenadas ni se descargan mapas. La licencia del archivo debe permitir este uso.',
        ),
        LocalFileBrowser(
          extensions: const {'mbtiles'},
          current: widget.current,
          enabled: ready,
          selected: (value) => setState(() {
            reset();
            path.text = value;
            consent = false;
          }),
        ),
        TextField(
          controller: path,
          enabled: ready,
          maxLength: 1024,
          onChanged: (_) => setState(() {
            reset();
            consent = false;
          }),
          decoration: const InputDecoration(
            labelText: 'Ruta de archivo MBTiles autorizado',
          ),
        ),
        TextField(
          controller: rights,
          enabled: ready,
          maxLength: 500,
          onChanged: (_) => setState(() {
            reset();
            consent = false;
          }),
          decoration: const InputDecoration(
            labelText: 'Licencia y procedencia de las teselas',
          ),
        ),
        CheckboxListTile(
          value: consent,
          onChanged: ready
              ? (v) => setState(() {
                  consent = v == true;
                  if (!consent) reset();
                })
              : null,
          title: const Text(
            'Autorizo leer este mapa local y declaro sus derechos de uso.',
          ),
        ),
        FilledButton(
          onPressed: ready && consent ? () => center(z) : null,
          child: const Text('Centrar en parcela'),
        ),
        if (positioned) ...[
          Text('$name · nivel $z'),
          AspectRatio(
            aspectRatio: 1,
            child: ClipRect(
              child: LayoutBuilder(
                builder: (context, c) => Stack(
                  fit: StackFit.expand,
                  children: [
                    if (image != null)
                      Image.memory(
                        image!,
                        fit: BoxFit.fill,
                        gaplessPlayback: false,
                      )
                    else
                      const Center(child: Text('Sin tesela')),
                    if (widget.boundary != null)
                      CustomPaint(
                        painter: _LocalBoundaryOverlay(
                          widget.boundary!,
                          z,
                          x,
                          y,
                          Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    if (visible)
                      Positioned(
                        left: (p.dx - x) * c.maxWidth - 12,
                        top: (p.dy - y) * c.maxHeight - 24,
                        child: Semantics(
                          label: 'Parcela seleccionada',
                          child: const Icon(
                            Icons.location_on,
                            color: Colors.deepOrange,
                            size: 24,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Text(attribution ?? '', style: Theme.of(context).textTheme.bodySmall),
          Text('Derechos declarados: ${rights.text}'),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              IconButton(
                tooltip: 'Norte',
                onPressed: ready && y > 0 ? () => load(z, x, y - 1) : null,
                icon: const Icon(Icons.keyboard_arrow_up),
              ),
              IconButton(
                tooltip: 'Sur',
                onPressed: ready && y < (1 << z) - 1
                    ? () => load(z, x, y + 1)
                    : null,
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
              IconButton(
                tooltip: 'Oeste',
                onPressed: ready && x > 0 ? () => load(z, x - 1, y) : null,
                icon: const Icon(Icons.keyboard_arrow_left),
              ),
              IconButton(
                tooltip: 'Este',
                onPressed: ready && x < (1 << z) - 1
                    ? () => load(z, x + 1, y)
                    : null,
                icon: const Icon(Icons.keyboard_arrow_right),
              ),
              IconButton(
                tooltip: 'Acercar',
                onPressed: ready && z < 18 ? () => center(z + 1) : null,
                icon: const Icon(Icons.add),
              ),
              IconButton(
                tooltip: 'Alejar',
                onPressed: ready && z > 0 ? () => center(z - 1) : null,
                icon: const Icon(Icons.remove),
              ),
            ],
          ),
        ],
        if (busy) ...[
          const LinearProgressIndicator(),
          TextButton(
            onPressed: () => setState(() {
              reset();
              busy = false;
            }),
            child: const Text('Cancelar carga'),
          ),
        ],
        if (notice != null) Semantics(liveRegion: true, child: Text(notice!)),
      ],
    );
  }
}

class _LocalBoundaryOverlay extends CustomPainter {
  final PlotBoundary polygon;
  final int z, x, y;
  final Color color;
  _LocalBoundaryOverlay(this.polygon, this.z, this.x, this.y, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    for (var k = 0; k < polygon.vertices.length; k++) {
      final v = polygon.vertices[k],
          p = _LocalRasterMapState.project(v.lat, v.lon, z),
          a = (p.dx - x) * size.width,
          b = (p.dy - y) * size.height;
      if (k == 0) {
        path.moveTo(a, b);
      } else {
        path.lineTo(a, b);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color.withAlpha(50));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _LocalBoundaryOverlay old) =>
      old.polygon != polygon ||
      old.z != z ||
      old.x != x ||
      old.y != y ||
      old.color != color;
}
