import 'ollama_config.dart';

/// No direct loopback inference on web. The agricultural rule engine remains available.
final class LocalOllama {
  final OllamaConfig config;
  LocalOllama(this.config);
  bool get supported => false;
  void cancel() {}
  Future<String> ask(
    String question, {
    required bool consent,
    required bool Function() current,
  }) async => throw UnsupportedError('Native local model unavailable');
}
