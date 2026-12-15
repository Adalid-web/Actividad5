import 'dart:isolate';

typedef RevisionLote = ({int validos, int invalidos, int kilos});

const tamanoLote = 5000;
const intervaloLote = Duration(milliseconds: 240);

RevisionLote revisarLote() {
  var validos = 0;
  var invalidos = 0;
  var total = 0;
  for (var id = 1; id <= tamanoLote; id++) {
    final kilos = id % 100 == 0 ? -1 : 10 + id % 180;
    if (kilos <= 0) {
      invalidos++;
      continue;
    }
    validos++;
    total += kilos;
  }
  return (validos: validos, invalidos: invalidos, kilos: total);
}

typedef ProgresoLote = ({int enviados, int validos, int invalidos, int kilos});

Stream<ProgresoLote> procesarLote({
  Duration intervalo = intervaloLote,
}) async* {
  final revision = await Isolate.run(revisarLote);
  const tamanoBloque = 250;
  final cantidad = revision.validos;
  final bloques = (cantidad / tamanoBloque).ceil();
  // El temporizador del Stream se cancela al salir de la pantalla.
  yield* Stream<ProgresoLote>.periodic(intervalo, (indice) {
    final enviados = ((indice + 1) * tamanoBloque).clamp(0, cantidad);
    return (
      enviados: enviados,
      validos: cantidad,
      invalidos: revision.invalidos,
      kilos: revision.kilos
    );
  }).take(bloques);
}

Future<void> probarConexion({required bool forzarTimeout}) {
  final latencia = Duration(milliseconds: forzarTimeout ? 950 : 180);
  return Future<void>.delayed(latencia)
      .timeout(const Duration(milliseconds: 600));
}
