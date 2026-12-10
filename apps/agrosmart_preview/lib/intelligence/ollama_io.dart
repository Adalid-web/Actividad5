import 'dart:convert';
import 'dart:io';
import 'ollama_config.dart';

/// Opt-in general guidance only; no database context or history is sent.
/// A trusted local daemon must already exist; no download or remote fallback.
final class LocalOllama {
  final OllamaConfig config;
  HttpClient? _active;
  int _epoch = 0;
  LocalOllama(this.config);
  bool get supported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  void cancel() {
    _epoch++;
    _active?.close(force: true);
    _active = null;
  }

  Future<String> ask(
    String question, {
    required bool consent,
    required bool Function() current,
  }) async {
    if (!supported ||
        !consent ||
        !current() ||
        question.trim().isEmpty ||
        question.length > 1000) {
      throw StateError('Local model unavailable');
    }
    if (_active != null) throw StateError('Already processing');
    final epoch = ++_epoch;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..findProxy = ((_) => 'DIRECT');
    _active = client;
    void check() {
      if (epoch != _epoch || !current()) throw StateError('Cancelled');
    }

    Future<String> request(String method, String path, {Object? body}) async {
      check();
      final uri = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: config.port,
        path: path,
      );
      final req = await client.openUrl(method, uri);
      check();
      req.followRedirects = false;
      req.headers.set(
        HttpHeaders.acceptHeader,
        'application/json, application/x-ndjson',
      );
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final response = await req.close();
      check();
      if (response.statusCode != 200) {
        throw StateError('Local model request denied');
      }
      final bytes = <int>[];
      await for (final part in response) {
        check();
        if (bytes.length + part.length > 65536) {
          throw StateError('Response too large');
        }
        bytes.addAll(part);
      }
      check();
      return utf8.decode(bytes);
    }

    Future<String> run() async {
      final catalog = jsonDecode(await request('GET', '/api/tags'));
      if (catalog is! Map || catalog['models'] is! List) {
        throw const FormatException('Invalid catalog');
      }
      final models = catalog['models'] as List;
      if (models.length > 100) throw const FormatException('Invalid catalog');
      final matches = models
          .where((m) => m is Map && m['name'] == config.model)
          .toList();
      if (matches.length != 1) throw StateError('Model unavailable');
      final model = matches.single as Map;
      if (model['digest'] != config.digest ||
          model['size'] is! int ||
          (model['size'] as int) <= 0 ||
          (model['size'] as int) > config.maxModelBytes) {
        throw StateError('Model not reviewed or too large');
      }
      final raw = await request(
        'POST',
        '/api/chat',
        body: {
          'model': config.model,
          'stream': true,
          'keep_alive': 0,
          'options': {'num_ctx': 2048, 'num_predict': 384, 'temperature': 0.2},
          'messages': [
            {
              'role': 'system',
              'content':
                  'Responde en español sobre agricultura general. No tienes acceso a registros, herramientas ni imágenes. No inventes diagnósticos ni dosis. Indica incertidumbre.',
            },
            {'role': 'user', 'content': question},
          ],
        },
      );
      var done = false;
      final out = StringBuffer();
      for (final line in const LineSplitter().convert(raw)) {
        check();
        final row = jsonDecode(line);
        if (done ||
            row is! Map ||
            row['model'] != config.model ||
            row['error'] != null ||
            row['done'] is! bool) {
          throw const FormatException('Invalid stream');
        }
        final message = row['message'];
        if (message is! Map ||
            message['role'] != 'assistant' ||
            message['tool_calls'] != null ||
            message['content'] is! String) {
          throw const FormatException('Invalid response');
        }
        out.write(message['content']);
        if (out.length > 6000) throw StateError('Response too long');
        done = row['done'] as bool;
      }
      if (!done || out.toString().trim().isEmpty) {
        throw StateError('Incomplete model response');
      }
      check();
      return out.toString();
    }

    try {
      return await run().timeout(const Duration(seconds: 45));
    } finally {
      client.close(force: true);
      if (identical(_active, client)) _active = null;
    }
  }
}
