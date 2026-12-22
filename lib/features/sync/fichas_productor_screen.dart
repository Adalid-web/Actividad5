import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/widgets/dialogo.dart';

import '../../core/data/api_agrosmart.dart';
import '../../core/database/database.dart';
import 'repositorio_fichas.dart';

class FichasProductorScreen extends StatefulWidget {
  const FichasProductorScreen({super.key});

  @override
  State<FichasProductorScreen> createState() => _FichasProductorScreenState();
}

class _FichasProductorScreenState extends State<FichasProductorScreen> {
  static const _url = String.fromEnvironment('AGRO_LAB_URL',
      defaultValue: String.fromEnvironment('AGRO_API_URL'));
  static const _org = String.fromEnvironment('AGRO_LAB_ORG',
      defaultValue: '00000000-0000-4000-8000-000000000001');
  late final Future<RepositorioFichasLocal> _apertura = _abrir();
  bool _ocupado = false;
  String? _error;

  Future<RepositorioFichasLocal> _abrir() async {
    final ambito = sha256.convert(utf8.encode('$_url|$_org'));
    final repo = RepositorioFichasLocal(
      await AgroDatabase.openLocal(archivo: 'fichas_$ambito.sqlite'),
    );
    return repo;
  }

  late final Stream<List<FichaProductor>> _fichas =
      _apertura.asStream().asyncExpand((repo) {
    final stream = repo.cambios;
    unawaited(repo.abrir().catchError((Object error) {
      if (mounted) setState(() => _error = 'No se pudo abrir SQLite.');
    }));
    return stream;
  }).asBroadcastStream();

  Future<void> _editar([FichaProductor? ficha]) async {
    final nombre = TextEditingController(text: ficha?.nombre);
    final comunidad = TextEditingController(text: ficha?.comunidad);
    final campos = GlobalKey<FormState>();
    String? validar(String? valor) {
      final n = valor?.trim().length ?? 0;
      return n < 1 || n > 120 ? 'Ingresa entre 1 y 120 caracteres.' : null;
    }

    final guardar = await mostrarDialogoCompleto<bool>(
        context: context,
        builder: (dialogo) => AlertDialog(
                scrollable: true,
                title: Text(ficha == null ? 'Nueva ficha' : 'Editar ficha'),
                content: Form(
                    key: campos,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextFormField(
                          controller: nombre,
                          textInputAction: TextInputAction.next,
                          decoration:
                              const InputDecoration(labelText: 'Nombre'),
                          validator: validar),
                      TextFormField(
                          controller: comunidad,
                          decoration:
                              const InputDecoration(labelText: 'Comunidad'),
                          validator: validar),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogo, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () {
                        if (campos.currentState!.validate()) {
                          Navigator.pop(dialogo, true);
                        }
                      },
                      child: const Text('Guardar localmente')),
                ]));
    final valores = (nombre.text, comunidad.text);
    // El diálogo puede seguir animando el cierre cuando se completa su Future.
    nombre.dispose();
    comunidad.dispose();
    if (guardar == true && mounted) {
      await _conservar(() async {
        await (await _apertura)
            .guardar(valores.$1, valores.$2, anterior: ficha);
      });
    }
  }

  Future<void> _eliminar(FichaProductor ficha) async {
    final aceptar = await showDialog<bool>(
        context: context,
        builder: (dialogo) => AlertDialog(
                title: const Text('Dar de baja la ficha'),
                content: Text(ficha.nombre),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogo, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogo, true),
                      child: const Text('Dar de baja')),
                ]));
    if (aceptar == true && mounted) {
      await _conservar(() async {
        await (await _apertura).guardar(ficha.nombre, ficha.comunidad,
            anterior: ficha, eliminar: true);
      });
    }
  }

  Future<void> _conservar(Future<void> Function() operacion) async {
    try {
      await operacion();
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo guardar la ficha.');
    }
  }

  Future<void> _sincronizar() async {
    if (_url.isEmpty) {
      setState(() => _error = 'No pudimos conectar. Inténtalo de nuevo.');
      return;
    }
    final correo = TextEditingController();
    final clave = TextEditingController();
    final credenciales =
        await mostrarDialogoCompleto<({String correo, String clave})>(
            context: context,
            builder: (dialogo) => AlertDialog(
                    scrollable: true,
                    title: const Text('Acceso a la cuenta'),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      TextField(
                          controller: correo,
                          textInputAction: TextInputAction.next,
                          keyboardType: TextInputType.emailAddress,
                          decoration:
                              const InputDecoration(labelText: 'Correo')),
                      TextField(
                          controller: clave,
                          obscureText: true,
                          decoration:
                              const InputDecoration(labelText: 'Contraseña')),
                    ]),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogo),
                          child: const Text('Cancelar')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialogo,
                              (correo: correo.text.trim(), clave: clave.text)),
                          child: const Text('Conectar')),
                    ]));
    correo.dispose();
    clave.dispose();
    if (credenciales == null || !mounted) return;
    setState(() {
      _ocupado = true;
      _error = null;
    });
    ApiAgroSmart? api;
    try {
      final cliente = ApiAgroSmart(_url, permitirLaboratorioLocal: kDebugMode);
      api = cliente;
      final login = await cliente.solicitar('POST', '/api/acceso', {
        'correo': credenciales.correo,
        'contrasena': credenciales.clave,
      }).timeout(const Duration(seconds: 6)) as Map<String, dynamic>;
      cliente.token = login['token'] as String;
      final repositorio = await _apertura;
      await repositorio.sincronizar((metodo, ruta, [datos]) => cliente
          .solicitar(
              metodo, '/api/organizaciones/$_org/fichas-productor$ruta', datos)
          .timeout(const Duration(seconds: 6)));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('PUSH y PULL completados.')));
      }
    } on ErrorApiRemota {
      if (mounted) {
        setState(() =>
            _error = 'No pudimos conectar. Los cambios siguen guardados.');
      }
    } on TimeoutException {
      if (mounted) {
        setState(() =>
            _error = 'No pudimos conectar. Los cambios siguen guardados.');
      }
    } catch (error) {
      debugPrint(
          'Actividad 7: fallo de sincronización (${error.runtimeType}).');
      if (mounted) {
        setState(() => _error =
            'No se pudo sincronizar. Los cambios sin confirmar siguen en SQLite.');
      }
    } finally {
      api?.cerrar();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  void dispose() {
    unawaited(_apertura.then((repo) => repo.cerrar(), onError: (Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar:
            AppBar(title: const Text('Actividad 7 · Fichas de productores')),
        body: StreamBuilder<List<FichaProductor>>(
            stream: _fichas,
            builder: (context, estado) {
              final fichas = estado.data ?? const <FichaProductor>[];
              return ListView(padding: const EdgeInsets.all(16), children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  FilledButton(
                      onPressed:
                          estado.hasData && !_ocupado ? () => _editar() : null,
                      child: const Text('Nueva ficha')),
                  OutlinedButton(
                      onPressed:
                          estado.hasData && !_ocupado ? _sincronizar : null,
                      child: const Text('Sincronizar con Windows')),
                ]),
                if (_ocupado) const LinearProgressIndicator(),
                if (_error != null) Text(_error!),
                if (estado.hasData && fichas.isEmpty)
                  const Text('Todavía no hay fichas activas.'),
                for (final ficha in fichas)
                  Card(
                      child: ListTile(
                    title: Text(ficha.nombre),
                    subtitle: Text(
                        '${ficha.comunidad} · ${ficha.pendiente ? "Pendiente" : "Sincronizado"}'),
                    leading: Icon(ficha.pendiente
                        ? Icons.schedule
                        : Icons.cloud_done_outlined),
                    trailing: IconButton(
                        tooltip: 'Dar de baja',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _ocupado ? null : () => _eliminar(ficha)),
                    onTap: _ocupado ? null : () => _editar(ficha),
                  )),
              ]);
            }),
      );
}
