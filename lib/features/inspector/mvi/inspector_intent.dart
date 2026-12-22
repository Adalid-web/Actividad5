/// Intenciones del usuario (Intents) modeladas con sealed class de Dart 3.
sealed class InspectorIntent {}

class VerificarEstadoPermisosIntent extends InspectorIntent {}

class VerificarYSolicitarPermisosIntent extends InspectorIntent {}

class AbrirAjustesSistemaIntent extends InspectorIntent {}

class CapturarFotoCampoIntent extends InspectorIntent {}

class IniciarGrabacionVozIntent extends InspectorIntent {}

class DetenerGrabacionVozIntent extends InspectorIntent {}

class ReproducirAudioIntent extends InspectorIntent {}

class SeleccionarTipoHallazgoIntent extends InspectorIntent {
  final String tipoHallazgo;
  SeleccionarTipoHallazgoIntent(this.tipoHallazgo);
}

class ActualizarObservacionIntent extends InspectorIntent {
  final String texto;
  ActualizarObservacionIntent(this.texto);
}

class LimpiarErrorIntent extends InspectorIntent {}

class LimpiarReporteIntent extends InspectorIntent {}
