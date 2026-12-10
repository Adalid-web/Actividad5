import 'package:material_ui/material_ui.dart';
import 'domain_checks.dart';
import 'phase1/persistence_probe_card.dart';
import 'package:flutter/foundation.dart' as foundation;

class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key});
  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  List<({String name, bool passed})> _results = [];
  String? _error;
  static const _names = <String, String>{
    'model relations': 'Relaciones entre los seis modelos',
    'defaults': 'Valores iniciales y cantidad',
    'authorized': 'Acceso permitido por la política',
    'anonymous denied': 'Acceso anónimo rechazado',
    'other organization denied': 'Otra organización rechazada',
    'missing permission denied': 'Permiso inexistente rechazado',
    'unassigned denied': 'Recurso no asignado rechazado',
    'expired denied': 'Contexto expirado rechazado',
    'offline privileged denied': 'Operación privilegiada offline rechazada',
  };
  void _run() {
    try {
      final results = validateDomain();
      setState(() {
        _results = results;
        _error = null;
      });
    } catch (_) {
      setState(() {
        _results = [];
        _error =
            'No se pudo completar la comprobación. Revisa el código de prueba.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final passed = _results.where((r) => r.passed).length;
    return Scaffold(
      appBar: AppBar(title: const Text('AgroSmart AI'), centerTitle: false),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Validación en Android',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Prototipo técnico · Datos sintéticos · Sin cuentas ni sesión real.',
            ),
            const SizedBox(height: 16),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.agriculture, size: 36),
                    SizedBox(height: 8),
                    Text(
                      'Dominio agrícola',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 8),
                    Text('Productor → Parcela → Lote → Actividad'),
                    Text('Actividad + Insumo → Uso de insumo'),
                    SizedBox(height: 8),
                    Text(
                      'Seis modelos Dart existentes. Las comprobaciones se ejecutan en este dispositivo.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _run,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Ejecutar comprobaciones'),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_results.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                '$passed/${_results.length} comprobaciones correctas',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                ),
              ),
              LinearProgressIndicator(value: passed / _results.length),
              for (final result in _results)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    result.passed ? Icons.check_circle : Icons.error_outline,
                    color: result.passed
                        ? Colors.green.shade700
                        : Theme.of(context).colorScheme.error,
                  ),
                  title: Text(_names[result.name] ?? result.name),
                  subtitle: Text(result.passed ? 'Correcto' : 'Falló'),
                ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Las nueve pruebas anteriores corresponden al dominio en memoria.',
            ),
            if (foundation.kDebugMode) const PersistenceProbeCard(),
            const Text(
              'Sin autenticación ni sincronización real. No utilizar datos personales.',
            ),
          ],
        ),
      ),
    );
  }
}
