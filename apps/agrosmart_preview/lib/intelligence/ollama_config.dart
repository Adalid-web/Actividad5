final class OllamaConfig {
  final String model, digest;
  final int port, maxModelBytes;
  OllamaConfig({
    required this.model,
    required this.digest,
    this.port = 11434,
    this.maxModelBytes = 4294967296,
  }) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,119}$').hasMatch(model) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        port < 1 ||
        port > 65535 ||
        maxModelBytes < 1 ||
        maxModelBytes > 17179869184) {
      throw const FormatException('Invalid reviewed model configuration');
    }
  }
}
