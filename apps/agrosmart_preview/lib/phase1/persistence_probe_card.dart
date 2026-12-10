import 'package:material_ui/material_ui.dart';

import 'persistence_probe.dart';
import '../auth/identity_database.dart' show verifyNativeEncryptedFixture;

class PersistenceProbeCard extends StatefulWidget {
  const PersistenceProbeCard({super.key});
  @override
  State<PersistenceProbeCard> createState() => _PersistenceProbeCardState();
}

class _PersistenceProbeCardState extends State<PersistenceProbeCard> {
  final _probe = PersistenceProbe();
  List<String> _results = const [];
  bool _busy = false;
  bool _failed = false;
  int _completed = 0;
  String _detail = '';
  Map<String, Object?>? _nativeReport;

  Future<void> _run() async {
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
      _completed = 0;
      _detail = '';
      _results = const [];
      _nativeReport = null;
    });
    try {
      if (PersistenceProbe.nativeQaAvailable) {
        final report = await verifyNativeEncryptedFixture();
        if (mounted) {
          setState(() => _nativeReport = report);
        }
      } else {
        final results = await _probe.run();
        if (mounted) {
          setState(() => _results = results);
        }
      }
    } on ProbeFailure catch (failure) {
      if (mounted) {
        setState(() {
          _failed = true;
          _completed = failure.completed;
          _detail = failure.detail;
          _results = failure.passed;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _detail = 'Comprobación interrumpida (${error.runtimeType}).';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Fase 1 · Persistencia protegida',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Prueba de ingeniería con datos sintéticos. Todavía no permite registrar cuentas ni datos personales.',
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _run,
            child: const Text('Comprobar almacenamiento protegido'),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_failed) ...[
            Text(
              'No se completó la verificación ($_completed/10). El almacenamiento permanece bloqueado. No borres datos ni claves.',
            ),
            if (_detail.isNotEmpty) Text(_detail),
          ],
          if (_nativeReport != null) ...[
            Text(
              'Motor cifrado: ${_nativeReport!['cipherProbeChecks']}/10 comprobaciones; esquema sintético v${_nativeReport!['schema']} y copia verificados.',
            ),
            Text(
              _nativeReport!['fts5'] == true
                  ? 'FTS5 comprobado en tabla temporal.'
                  : 'FTS5 no comprobado; se conserva BM25.',
            ),
            const Text(
              'Solo fixture QA de esta plataforma. La identidad de usuario real sigue bloqueada.',
            ),
          ],
          if (_results.isNotEmpty) ...[
            Text(
              '${_results.length}/10 comprobaciones correctas',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            for (final result in _results)
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: Text(result),
              ),
            const Text(
              'Resultado técnico del dispositivo; no certifica la seguridad del producto.',
            ),
          ],
        ],
      ),
    ),
  );
}
