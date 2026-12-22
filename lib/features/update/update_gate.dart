import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/update/update_service.dart';

class UpdateGate extends StatefulWidget {
  const UpdateGate(
      {required this.child, required this.navigatorKey, super.key});
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> with WidgetsBindingObserver {
  Timer? _timer;
  DateTime? _ultima;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    if (!UpdateService.habilitado) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _buscar());
    _timer = Timer.periodic(const Duration(hours: 6), (_) => _buscar());
  }

  Future<void> _buscar() async {
    if (!mounted ||
        _ocupado ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (_ultima != null &&
        DateTime.now().difference(_ultima!) < const Duration(hours: 6)) {
      return;
    }
    _ultima = DateTime.now();
    _ocupado = true;
    try {
      final context = widget.navigatorKey.currentState?.overlay?.context;
      if (context != null && context.mounted) {
        await buscarActualizacion(context);
      }
    } finally {
      _ocupado = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _buscar();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class BuscarActualizaciones extends StatelessWidget {
  const BuscarActualizaciones({super.key});
  @override
  Widget build(BuildContext context) => TextButton.icon(
        icon: const Icon(Icons.system_update),
        label: const Text('Buscar actualizaciones'),
        onPressed: UpdateService.habilitado
            ? () => buscarActualizacion(context, manual: true)
            : null,
      );
}

bool _busquedaActiva = false;

Future<void> buscarActualizacion(BuildContext context,
    {bool manual = false}) async {
  if (_busquedaActiva) return;
  _busquedaActiva = true;
  final servicio = UpdateService();
  try {
    final version = await servicio.buscar();
    if (!context.mounted) return;
    if (version == null) {
      if (manual) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Estás al día.')));
      }
      return;
    }
    final instalada = await servicio.versionInstalada();
    if (!context.mounted) return;
    await showDialog<void>(
        context: context,
        barrierDismissible: !version.exigeActualizar(instalada),
        builder: (_) => _DialogoActualizacion(
            servicio: servicio,
            version: version,
            obligatoria: version.exigeActualizar(instalada)));
  } catch (_) {
    if (manual && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No pudimos conectar. Inténtalo de nuevo.')));
    }
  } finally {
    _busquedaActiva = false;
  }
}

class _DialogoActualizacion extends StatefulWidget {
  const _DialogoActualizacion(
      {required this.servicio,
      required this.version,
      required this.obligatoria});
  final UpdateService servicio;
  final VersionAgro version;
  final bool obligatoria;

  @override
  State<_DialogoActualizacion> createState() => _DialogoActualizacionState();
}

class _DialogoActualizacionState extends State<_DialogoActualizacion> {
  bool _descargando = false;
  double _avance = 0;
  String? _mensaje;

  Future<void> _actualizar() async {
    setState(() {
      _descargando = true;
      _mensaje = null;
      _avance = 0;
    });
    try {
      final instalado =
          await widget.servicio.descargarEInstalar(widget.version, (valor) {
        if (mounted) setState(() => _avance = valor);
      });
      if (!mounted) return;
      setState(() {
        _mensaje = instalado
            ? 'Confirma la actualización en el instalador de Android.'
            : 'Autoriza instalar aplicaciones desconocidas y vuelve a intentarlo.';
      });
    } catch (_) {
      if (mounted) {
        setState(() =>
            _mensaje = 'No pudimos verificar la descarga. Inténtalo de nuevo.');
      }
    } finally {
      if (mounted) setState(() => _descargando = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !widget.obligatoria && !_descargando,
        child: AlertDialog(
            title: const Text('Actualización disponible'),
            scrollable: true,
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Versión ${widget.version.nombre}'),
                  const SizedBox(height: 8),
                  Text(widget.version.notas),
                  if (_descargando) LinearProgressIndicator(value: _avance),
                  if (_mensaje != null) Text(_mensaje!)
                ]),
            actions: [
              if (!widget.obligatoria)
                TextButton(
                    onPressed:
                        _descargando ? null : () => Navigator.pop(context),
                    child: const Text('Más tarde')),
              FilledButton(
                  onPressed: _descargando ? null : _actualizar,
                  child: const Text('Actualizar ahora')),
            ]),
      );
}
