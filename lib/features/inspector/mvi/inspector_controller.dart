import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import 'inspector_intent.dart';
import 'inspector_state.dart';

/// Controller / Store MVI encargado de recibir Intents, coordinar permisos
/// nativos, cámara, micrófono y emitir nuevos estados inmutables.
class InspectorController extends ValueNotifier<InspectorState> {
  final ImagePicker _imagePicker;
  AudioRecorder? _audioRecorder;
  AudioPlayer? _audioPlayer;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  String? _rutaGrabacionEnCurso;
  bool _cerrado = false;
  bool _iniciandoGrabacion = false;

  @override
  set value(InspectorState nuevo) {
    if (!_cerrado) super.value = nuevo;
  }

  InspectorController({
    ImagePicker? imagePicker,
    AudioRecorder? audioRecorder,
    AudioPlayer? audioPlayer,
  })  : _imagePicker = imagePicker ?? ImagePicker(),
        _audioRecorder = audioRecorder,
        _audioPlayer = audioPlayer,
        super(const InspectorState()) {
    if (_audioPlayer != null) {
      _suscribirEstadoReproductor(_audioPlayer!);
    }
  }

  AudioRecorder _obtenerRecorder() => _audioRecorder ??= AudioRecorder();

  AudioPlayer _obtenerPlayer() {
    if (_audioPlayer != null) return _audioPlayer!;
    final player = AudioPlayer();
    _audioPlayer = player;
    _suscribirEstadoReproductor(player);
    return player;
  }

  void _suscribirEstadoReproductor(AudioPlayer player) {
    _playerStateSubscription?.cancel();
    _playerStateSubscription = player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed &&
          value.reproduciendoAudio) {
        player.stop();
        value = value.copyWith(reproduciendoAudio: false);
      }
    });
  }

  /// Punto único de entrada para todas las intenciones de la vista pasiva.
  Future<void> dispatch(InspectorIntent intent) async {
    if (_cerrado) return;
    switch (intent) {
      case VerificarEstadoPermisosIntent():
        await _verificarEstadoPermisos();
      case VerificarYSolicitarPermisosIntent():
        await _verificarYSolicitarPermisos();
      case AbrirAjustesSistemaIntent():
        await _abrirAjustesSistema();
      case CapturarFotoCampoIntent():
        await _capturarFotoCampo();
      case IniciarGrabacionVozIntent():
        await _iniciarGrabacionVoz();
      case DetenerGrabacionVozIntent():
        await _detenerGrabacionVoz();
      case ReproducirAudioIntent():
        await _reproducirODetenerAudio();
      case SeleccionarTipoHallazgoIntent(:final tipoHallazgo):
        value = value.copyWith(
          tipoHallazgo: tipoHallazgo,
          limpiarError: true,
        );
      case ActualizarObservacionIntent(:final texto):
        value = value.copyWith(
          observacionCampo: texto,
          limpiarError: true,
        );
      case LimpiarErrorIntent():
        value = value.copyWith(limpiarError: true);
      case LimpiarReporteIntent():
        await _limpiarReporte();
    }
  }

  EstadoPermiso _mapearPermiso(PermissionStatus status) {
    if (status.isGranted || status.isLimited) {
      return EstadoPermiso.concedido;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return EstadoPermiso.denegadoPermanente;
    }
    if (status.isDenied) {
      return EstadoPermiso.denegado;
    }
    return EstadoPermiso.desconocido;
  }

  Future<void> _verificarEstadoPermisos() async {
    try {
      final estadoCamara = await Permission.camera.status;
      final estadoMicrofono = await Permission.microphone.status;

      final camaraMapeada = _mapearPermiso(estadoCamara);
      final microfonoMapeado = _mapearPermiso(estadoMicrofono);

      // En Android, Permission.status devuelve 'denied' incluso cuando el
      // permiso fue denegado permanentemente; solo .request() detecta ese estado.
      final camaraFinal =
          value.permisoCamara == EstadoPermiso.denegadoPermanente &&
                  camaraMapeada == EstadoPermiso.denegado
              ? EstadoPermiso.denegadoPermanente
              : camaraMapeada;
      final microfonoFinal =
          value.permisoMicrofono == EstadoPermiso.denegadoPermanente &&
                  microfonoMapeado == EstadoPermiso.denegado
              ? EstadoPermiso.denegadoPermanente
              : microfonoMapeado;

      value = value.copyWith(
        permisoCamara: camaraFinal,
        permisoMicrofono: microfonoFinal,
        limpiarError: camaraFinal == EstadoPermiso.concedido &&
            microfonoFinal == EstadoPermiso.concedido,
      );
    } catch (_) {
      value = value.copyWith(
        mensajeError: 'No se pudo consultar el estado de permisos.',
      );
    }
  }

  Future<void> _verificarYSolicitarPermisos() async {
    try {
      final estadoCamaraActual = await Permission.camera.status;
      final estadoMicrofonoActual = await Permission.microphone.status;

      final permisosPorSolicitar = <Permission>[
        if (!estadoCamaraActual.isGranted) Permission.camera,
        if (!estadoMicrofonoActual.isGranted) Permission.microphone,
      ];

      if (permisosPorSolicitar.isEmpty) {
        value = value.copyWith(
          permisoCamara: EstadoPermiso.concedido,
          permisoMicrofono: EstadoPermiso.concedido,
          limpiarError: true,
        );
        return;
      }

      final resultados = await permisosPorSolicitar.request();
      final camaraFinal = resultados[Permission.camera] ?? estadoCamaraActual;
      final microfonoFinal =
          resultados[Permission.microphone] ?? estadoMicrofonoActual;

      final permisoCamara = _mapearPermiso(camaraFinal);
      final permisoMicrofono = _mapearPermiso(microfonoFinal);

      String? error;
      if (permisoCamara == EstadoPermiso.denegadoPermanente ||
          permisoMicrofono == EstadoPermiso.denegadoPermanente) {
        error =
            'Uno o más permisos fueron denegados permanentemente. Usa "Ir a Ajustes del Teléfono" para habilitarlos.';
      } else if (permisoCamara != EstadoPermiso.concedido ||
          permisoMicrofono != EstadoPermiso.concedido) {
        error =
            'Algunos permisos fueron denegados temporalmente. Puedes volver a solicitarlos cuando los necesites.';
      }

      value = value.copyWith(
        permisoCamara: permisoCamara,
        permisoMicrofono: permisoMicrofono,
        mensajeError: error,
        limpiarError: error == null,
      );
    } catch (_) {
      value = value.copyWith(
        mensajeError: 'Error al solicitar permisos nativos.',
      );
    }
  }

  Future<void> _abrirAjustesSistema() async {
    try {
      final abierto = await openAppSettings();
      if (!abierto) {
        value = value.copyWith(
          mensajeError:
              'No se pudo abrir la pantalla de Ajustes del sistema automáticamente.',
        );
        return;
      }
      await _verificarEstadoPermisos();
    } catch (_) {
      value = value.copyWith(
        mensajeError: 'Error al abrir Ajustes del sistema.',
      );
    }
  }

  Future<bool> _asegurarPermisoCamara() async {
    var estado = await Permission.camera.status;
    if (!estado.isGranted) {
      estado = await Permission.camera.request();
    }

    final mapeado = _mapearPermiso(estado);
    if (mapeado == EstadoPermiso.concedido) {
      value = value.copyWith(
        permisoCamara: EstadoPermiso.concedido,
        limpiarError: true,
      );
      return true;
    }

    value = value.copyWith(
      permisoCamara: mapeado,
      mensajeError: mapeado == EstadoPermiso.denegadoPermanente
          ? 'Permiso de cámara denegado permanentemente. Habilítalo desde Ajustes del teléfono.'
          : 'Se requiere permiso de cámara para tomar la fotografía de evidencia.',
    );
    return false;
  }

  Future<bool> _asegurarPermisoMicrofono() async {
    var estado = await Permission.microphone.status;
    if (!estado.isGranted) {
      estado = await Permission.microphone.request();
    }

    final mapeado = _mapearPermiso(estado);
    if (mapeado == EstadoPermiso.concedido) {
      value = value.copyWith(
        permisoMicrofono: EstadoPermiso.concedido,
        limpiarError: true,
      );
      return true;
    }

    value = value.copyWith(
      permisoMicrofono: mapeado,
      mensajeError: mapeado == EstadoPermiso.denegadoPermanente
          ? 'Permiso de micrófono denegado permanentemente. Habilítalo desde Ajustes del teléfono.'
          : 'Se requiere permiso de micrófono para grabar la nota de voz técnica.',
    );
    return false;
  }

  Future<void> _capturarFotoCampo() async {
    try {
      final autorizado = await _asegurarPermisoCamara();
      if (_cerrado || !autorizado) return;

      final XFile? foto = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 75,
      );

      if (foto == null) {
        // El usuario canceló la captura en la cámara nativa; no es un error crítico.
        value = value.copyWith(limpiarError: true);
        return;
      }

      value = value.copyWith(
        rutaFoto: foto.path,
        limpiarError: true,
      );
    } catch (_) {
      value = value.copyWith(
        mensajeError: 'No se pudo capturar la fotografía desde la cámara.',
      );
    }
  }

  Future<void> _iniciarGrabacionVoz() async {
    if (_iniciandoGrabacion || value.grabandoAudio) return;
    _iniciandoGrabacion = true;
    try {
      final autorizado = await _asegurarPermisoMicrofono();
      if (_cerrado || !autorizado) return;

      if (value.reproduciendoAudio && _audioPlayer != null) {
        await _audioPlayer!.stop();
        value = value.copyWith(reproduciendoAudio: false);
      }

      final directorioPrivado = await getApplicationDocumentsDirectory();
      if (_cerrado) return;
      final marcaTiempo = DateTime.now().millisecondsSinceEpoch;
      final rutaArchivo =
          '${directorioPrivado.path}${Platform.pathSeparator}nota_campo_$marcaTiempo.m4a';

      _rutaGrabacionEnCurso = rutaArchivo;
      await _obtenerRecorder().start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: rutaArchivo,
      );

      value = value.copyWith(
        grabandoAudio: true,
        limpiarError: true,
      );
    } catch (_) {
      _rutaGrabacionEnCurso = null;
      value = value.copyWith(
        grabandoAudio: false,
        mensajeError: 'No se pudo iniciar la grabación de audio.',
      );
    } finally {
      _iniciandoGrabacion = false;
    }
  }

  Future<void> _detenerGrabacionVoz() async {
    if (!value.grabandoAudio) return;

    try {
      final rutaFinal = await _audioRecorder?.stop();
      final rutaGuardada = rutaFinal ?? _rutaGrabacionEnCurso;
      _rutaGrabacionEnCurso = null;

      value = value.copyWith(
        grabandoAudio: false,
        rutaAudio: rutaGuardada,
        limpiarError: true,
      );
    } catch (_) {
      _rutaGrabacionEnCurso = null;
      value = value.copyWith(
        grabandoAudio: false,
        mensajeError: 'Error al detener la grabación de voz.',
      );
    }
  }

  Future<void> _reproducirODetenerAudio() async {
    if (value.grabandoAudio) {
      value = value.copyWith(
        mensajeError: 'Detén la grabación antes de reproducir la nota de voz.',
      );
      return;
    }

    if (value.reproduciendoAudio) {
      try {
        await _audioPlayer?.stop();
        value = value.copyWith(reproduciendoAudio: false, limpiarError: true);
      } catch (_) {
        value = value.copyWith(
          reproduciendoAudio: false,
          mensajeError: 'No se pudo detener la reproducción.',
        );
      }
      return;
    }

    final ruta = value.rutaAudio;
    if (ruta == null || ruta.isEmpty || !File(ruta).existsSync()) {
      value = value.copyWith(
        mensajeError: 'No hay una nota de voz válida grabada para reproducir.',
      );
      return;
    }

    try {
      final player = _obtenerPlayer();
      await player.setFilePath(ruta);
      if (_cerrado) return;
      value = value.copyWith(
        reproduciendoAudio: true,
        limpiarError: true,
      );
      await player.play();
      if (value.reproduciendoAudio) {
        value = value.copyWith(reproduciendoAudio: false);
      }
    } catch (_) {
      value = value.copyWith(
        reproduciendoAudio: false,
        mensajeError: 'Error al reproducir la nota de voz.',
      );
    }
  }

  Future<void> _limpiarReporte() async {
    try {
      if (value.grabandoAudio && _audioRecorder != null) {
        await _audioRecorder!.stop();
      }
      if (value.reproduciendoAudio && _audioPlayer != null) {
        await _audioPlayer!.stop();
      }
    } catch (_) {
      // Ignoramos errores secundarios al limpiar estado de hardware.
    }

    _rutaGrabacionEnCurso = null;
    value = value.copyWith(
      grabandoAudio: false,
      reproduciendoAudio: false,
      tipoHallazgo: 'Plaga / Enfermedad',
      observacionCampo: '',
      limpiarFoto: true,
      limpiarAudio: true,
      limpiarError: true,
    );
  }

  @override
  void dispose() {
    _cerrado = true;
    _playerStateSubscription?.cancel();
    _audioRecorder?.dispose();
    _audioPlayer?.dispose();
    super.dispose();
  }
}
