import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/backend/agro_backend.dart';
import '../../core/widgets/dialogo.dart';

class TeamScreen extends StatefulWidget {
  const TeamScreen(
      {super.key,
      required this.organizacion,
      required this.remoto,
      required this.conectado,
      required this.onSalir});
  final String? organizacion;
  final bool remoto, conectado;
  final VoidCallback onSalir;

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  static const _roles = {
    'propietario': 'Propietario',
    'administrador': 'Administrador',
    'tecnico': 'Técnico de campo',
    'productor': 'Productor',
  };
  List<Map<String, dynamic>> _miembros = [];
  bool _cargando = false;
  String? _error;

  AgroBackend get _backend => AgroBackend.instancia!;
  bool get _habilitado =>
      widget.remoto &&
      widget.conectado &&
      widget.organizacion != null &&
      AgroBackend.instancia?.usuario != null;
  String? get _rol {
    for (final m in _miembros) {
      if (m['id'] == AgroBackend.instancia?.usuario?.id) {
        return m['rol'] as String?;
      }
    }
    return null;
  }

  bool get _admin => _rol == 'propietario' || _rol == 'administrador';

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant TeamScreen anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.organizacion != widget.organizacion ||
        anterior.conectado != widget.conectado ||
        anterior.remoto != widget.remoto) {
      _miembros = [];
      _cargar();
    }
  }

  Future<void> _cargar() async {
    if (!_habilitado || _cargando) return;
    final org = widget.organizacion!;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final resultado = await _backend.equipo(org);
      if (mounted && widget.organizacion == org && _habilitado) {
        setState(() => _miembros = resultado);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _miembros = [];
          _error = 'No se pudo consultar el equipo. Actualiza para reintentar.';
        });
      }
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _aviso(String texto) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(texto)));
    }
  }

  Future<String?> _texto(String titulo, String etiqueta,
      {bool secreto = false}) async {
    final controlador = TextEditingController();
    try {
      return await mostrarDialogoCompleto<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(titulo),
          content: TextField(
              controller: controlador,
              obscureText: secreto,
              autocorrect: false,
              decoration: InputDecoration(labelText: etiqueta)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                onPressed: () => Navigator.pop(context,
                    secreto ? controlador.text : controlador.text.trim()),
                child: const Text('Continuar')),
          ],
        ),
      );
    } finally {
      controlador.dispose();
    }
  }

  Future<void> _invitar() async {
    final correo = TextEditingController();
    String rol = 'productor';
    try {
      final confirmar = await mostrarDialogoCompleto<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, actualizar) => AlertDialog(
                  title: const Text('Invitar usuario'),
                  scrollable: true,
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    TextField(
                        controller: correo,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                            labelText: 'Correo (opcional)')),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                        initialValue: rol,
                        decoration: const InputDecoration(
                            labelText: 'Rol del nuevo integrante'),
                        items: [
                          for (final r in _roles.entries
                              .where((r) => r.key != 'propietario'))
                            DropdownMenuItem(value: r.key, child: Text(r.value))
                        ],
                        onChanged: (r) => actualizar(() => rol = r!)),
                    const SizedBox(height: 12),
                    const Text(
                        'El código permite un solo ingreso. Compártelo únicamente con la persona invitada.'),
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancelar')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Generar código')),
                  ],
                )),
      );
      if (confirmar != true || !mounted || !_habilitado) return;
      final resultado =
          await _backend.invitar(widget.organizacion!, rol, correo.text);
      if (!mounted) return;
      final codigo = resultado['codigo'].toString();
      await mostrarDialogoCompleto<void>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('Invitación creada'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText(codigo,
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  Text('Expira: ${resultado['expira_en']}'),
                ]),
                actions: [
                  TextButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: codigo));
                        if (context.mounted) Navigator.pop(context);
                      },
                      child: const Text('Copiar código')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cerrar')),
                ],
              ));
    } catch (_) {
      _aviso(
          'No se pudo generar la invitación. Verifica la conexión y permisos.');
    } finally {
      correo.dispose();
    }
  }

  Future<void> _aceptar() async {
    final codigo =
        await _texto('Unirme a otra organización', 'Código de invitación');
    if (codigo == null || codigo.isEmpty || !mounted || !_habilitado) return;
    try {
      await _backend.aceptarInvitacion(codigo);
      if (!mounted) return;
      await _backend.invalidarAccesoOffline();
      if (!mounted) return;
      _aviso('Invitación aceptada. Inicia sesión para elegir organización.');
      widget.onSalir();
    } catch (_) {
      _aviso('Invitación inválida, vencida o ya utilizada.');
    }
  }

  Future<void> _cambiar(Map<String, dynamic> integrante) async {
    String? rol = await mostrarDialogoCompleto<String>(
      context: context,
      builder: (context) =>
          SimpleDialog(title: const Text('Cambiar rol'), children: [
        for (final r in _roles.entries.where((r) => r.key != 'propietario'))
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, r.key),
              child: Text(r.value)),
      ]),
    );
    if (rol == null || !mounted || !_habilitado) return;
    try {
      await _backend.cambiarRol(
          widget.organizacion!, integrante['miembro_id'] as String, rol);
      await _cargar();
    } catch (_) {
      _aviso('No tienes permisos para realizar este cambio.');
    }
  }

  Future<void> _vincular(Map<String, dynamic> integrante) async {
    try {
      final fichas = await _backend.fichasEquipo(widget.organizacion!);
      if (!mounted) return;
      final ficha = await mostrarDialogoCompleto<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Vincular ficha de productor'),
          children: [
            if (fichas.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No hay productores registrados.')),
            for (final f in fichas)
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, f['id'] as String),
                  child: Text(f['nombre_completo'] as String)),
          ],
        ),
      );
      if (ficha == null || !mounted || !_habilitado) return;
      await _backend.vincularProductor(
          widget.organizacion!, ficha, integrante['id'] as String);
      _aviso('Ficha vinculada.');
    } catch (_) {
      _aviso('No se pudo vincular la ficha. Verifica permisos.');
    }
  }

  Future<void> _transferir(Map<String, dynamic> integrante) async {
    final clave = await _texto('Transferir propiedad a ${integrante['nombre']}',
        'Tu contraseña actual',
        secreto: true);
    if (clave == null || clave.isEmpty || !mounted || !_habilitado) return;
    try {
      await _backend.transferirPropiedad(
          widget.organizacion!, integrante['miembro_id'] as String, clave);
      await _backend.invalidarAccesoOffline();
      if (mounted) {
        _aviso('Propiedad transferida. Vuelve a iniciar sesión.');
        widget.onSalir();
      }
    } catch (_) {
      _aviso(
          'No fue posible transferir la propiedad. Verifica tus credenciales y permisos.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Usuarios y roles', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('Integrantes y permisos de tu organización.'),
      const SizedBox(height: 16),
      if (!widget.remoto)
        const Text('Inicia sesión con tu cuenta para gestionar el equipo.'),
      if (widget.remoto && !_habilitado)
        const Text(
            'Conéctate a Internet para consultar y administrar accesos.'),
      if (_habilitado) ...[
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (_admin)
            FilledButton.icon(
                onPressed: _cargando ? null : _invitar,
                icon: const Icon(Icons.person_add),
                label: const Text('Invitar usuario')),
          OutlinedButton.icon(
              onPressed: _cargando ? null : _aceptar,
              icon: const Icon(Icons.group_add),
              label: const Text('Ingresar código')),
          IconButton(
              tooltip: 'Actualizar equipo',
              onPressed: _cargando ? null : _cargar,
              icon: const Icon(Icons.refresh)),
        ]),
        if (_cargando) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        for (final m in _miembros)
          Card(
              child: ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(m['nombre']?.toString() ??
                m['username']?.toString() ??
                'Integrante'),
            subtitle: Text([
              m['username']?.toString(),
              m['correo']?.toString(),
              _roles[m['rol']] ?? m['rol']?.toString(),
              m['estado']?.toString(),
            ].whereType<String>().join(' · ')),
            trailing: _admin &&
                    m['rol'] != 'propietario' &&
                    m['id'] != _backend.usuario?.id
                ? PopupMenuButton<String>(
                    tooltip: 'Gestionar permisos',
                    onSelected: (op) {
                      if (op == 'rol') {
                        _cambiar(m);
                      } else if (op == 'vincular') {
                        _vincular(m);
                      } else {
                        _transferir(m);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                          value: 'rol', child: Text('Cambiar rol')),
                      if (m['rol'] == 'productor')
                        const PopupMenuItem(
                            value: 'vincular', child: Text('Vincular ficha')),
                      if (_rol == 'propietario')
                        const PopupMenuItem(
                            value: 'transferir',
                            child: Text('Transferir propiedad')),
                    ],
                  )
                : null,
          )),
      ],
    ]);
  }
}
