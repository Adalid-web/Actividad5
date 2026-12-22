/// Estados posibles de un permiso nativo en Android para AgroCampo Inspector.
enum EstadoPermiso {
  desconocido,
  concedido,
  denegado,
  denegadoPermanente,
}

/// Estado único e inmutable (Model) de la arquitectura MVI.
class InspectorState {
  final EstadoPermiso permisoCamara;
  final EstadoPermiso permisoMicrofono;
  final bool grabandoAudio;
  final bool reproduciendoAudio;
  final String? rutaFoto;
  final String? rutaAudio;
  final String tipoHallazgo;
  final String observacionCampo;
  final String? mensajeError;

  const InspectorState({
    this.permisoCamara = EstadoPermiso.desconocido,
    this.permisoMicrofono = EstadoPermiso.desconocido,
    this.grabandoAudio = false,
    this.reproduciendoAudio = false,
    this.rutaFoto,
    this.rutaAudio,
    this.tipoHallazgo = 'Plaga / Enfermedad',
    this.observacionCampo = '',
    this.mensajeError,
  });

  bool get tienePermisoDenegadoPermanente =>
      permisoCamara == EstadoPermiso.denegadoPermanente ||
      permisoMicrofono == EstadoPermiso.denegadoPermanente;

  bool get todosPermisosConcedidos =>
      permisoCamara == EstadoPermiso.concedido &&
      permisoMicrofono == EstadoPermiso.concedido;

  InspectorState copyWith({
    EstadoPermiso? permisoCamara,
    EstadoPermiso? permisoMicrofono,
    bool? grabandoAudio,
    bool? reproduciendoAudio,
    String? rutaFoto,
    String? rutaAudio,
    String? tipoHallazgo,
    String? observacionCampo,
    String? mensajeError,
    bool limpiarError = false,
    bool limpiarFoto = false,
    bool limpiarAudio = false,
  }) {
    return InspectorState(
      permisoCamara: permisoCamara ?? this.permisoCamara,
      permisoMicrofono: permisoMicrofono ?? this.permisoMicrofono,
      grabandoAudio: grabandoAudio ?? this.grabandoAudio,
      reproduciendoAudio: reproduciendoAudio ?? this.reproduciendoAudio,
      rutaFoto: limpiarFoto ? null : (rutaFoto ?? this.rutaFoto),
      rutaAudio: limpiarAudio ? null : (rutaAudio ?? this.rutaAudio),
      tipoHallazgo: tipoHallazgo ?? this.tipoHallazgo,
      observacionCampo: observacionCampo ?? this.observacionCampo,
      mensajeError: limpiarError ? null : (mensajeError ?? this.mensajeError),
    );
  }
}
