import 'dart:async';
import 'dart:convert';
import '../intelligence/conversation_turn.dart';
import 'dart:io';

/// QA transport: standard TLS verification, no redirects, bounded responses.
/// Tokens exist only for the duration of an explicit foreground operation.
final class FarmSyncHttpError implements Exception {
  final int status;
  const FarmSyncHttpError(this.status);
}

final class FarmSyncTransport {
  final Uri origin;
  final bool Function() authorized;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..findProxy = ((_) => 'DIRECT');
  String? _token;
  FarmSyncTransport(String address, {required this.authorized})
    : origin = _origin(address);
  static Uri _origin(String address) {
    final u = Uri.tryParse(address.trim());
    if (u == null ||
        u.scheme != 'https' ||
        !const ['10.0.2.2', 'localhost', '127.0.0.1', '::1'].contains(u.host) ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/')) {
      throw const FormatException('Invalid HTTPS origin');
    }
    return Uri(scheme: 'https', host: u.host, port: u.hasPort ? u.port : null);
  }

  Future<Object?> _request(
    String method,
    String path, {
    Object? body,
    List<int>? image,
    bool revoking = false,
    int? responseSeconds,
  }) async {
    if (!revoking && !authorized()) throw const FarmSyncHttpError(403);
    final uri = origin.resolve(path);
    if (uri.origin != origin.origin) {
      throw const FormatException('Origin mismatch');
    }
    final req = await _client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 10));
    if (!revoking && !authorized()) {
      req.abort();
      throw const FarmSyncHttpError(403);
    }
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final token = _token;
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    if (image != null) {
      if (body != null || image.isEmpty || image.length > 2 * 1024 * 1024) {
        req.abort();
        throw const FormatException('Invalid image');
      }
      req.headers.contentType = ContentType('image', 'jpeg');
      req.headers.set('X-AgroSmart-Consent', 'plant-image-v1');
      req.contentLength = image.length;
      req.add(image);
    }
    final response = await req.close().timeout(
      Duration(seconds: responseSeconds ?? (image == null ? 10 : 50)),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw FarmSyncHttpError(response.statusCode);
    }
    if (response.statusCode == 204) return null;
    final bytes = <int>[];
    Future<void> read() async {
      await for (final chunk in response) {
        if (!revoking && !authorized()) throw const FarmSyncHttpError(403);
        if (bytes.length + chunk.length > 1024 * 1024) {
          throw const FormatException('Response too large');
        }
        bytes.addAll(chunk);
      }
    }

    await read().timeout(const Duration(seconds: 10));
    if (!revoking && !authorized()) throw const FarmSyncHttpError(403);
    return jsonDecode(utf8.decode(bytes));
  }

  Future<void> login(String user, String password) async {
    final h = await _request('GET', '/health');
    if (h is! Map || h['qa'] != true) {
      throw const FormatException('QA server required');
    }
    final r = await _request(
      'POST',
      '/v1/login',
      body: {'username': user, 'password': password},
    );
    if (r is! Map ||
        r['token'] is! String ||
        !RegExp(r'^[A-Fa-f0-9]{64}$').hasMatch(r['token'] as String)) {
      throw const FormatException('Invalid login response');
    }
    _token = r['token'] as String;
  }

  Future<List<Object?>> organizations() async {
    final r = await _request('GET', '/v1/organizations');
    if (r is! List || r.length > 100) {
      throw const FormatException('Invalid organizations');
    }
    return List<Object?>.from(r);
  }

  Future<Object?> identity(String org) =>
      _request('GET', '/v1/organizations/$org/sync-identity');
  Future<Object?> push(String org, Map<String, Object?> op) =>
      _request('POST', '/v1/organizations/$org/sync-operations', body: op);
  Future<Object?> pull(String org, int cursor) =>
      _request('GET', '/v1/organizations/$org/sync-changes?after=$cursor');
  Future<Object?> remoteRecord(String org, String kind, String entity) =>
      _request('GET', '/v1/organizations/$org/sync-records/$kind/$entity');
  Future<Object?> acceptRemoteProducer(
    String org,
    int after,
    int version,
    Map<String, Object?> envelope,
  ) => _request(
    'POST',
    '/v1/organizations/$org/sync-accept-remote-producer?after=$after&expectedVersion=$version',
    body: envelope,
  );
  Future<Object?> acceptRemotePlot(
    String org,
    int after,
    int version,
    Map<String, Object?> envelope,
  ) => _request(
    'POST',
    '/v1/organizations/$org/sync-accept-remote-plot?after=$after&expectedVersion=$version',
    body: envelope,
  );
  Future<Object?> compensationProof(
    String org,
    String entity,
    String operation,
  ) => _request(
    'GET',
    '/v1/organizations/$org/inventory-compensation/$entity?operation=$operation',
  );
  Future<Object?> inventoryDivergenceProof(
    String org,
    List<List<Map<String, Object?>>> batches,
  ) => _request(
    'POST',
    '/v1/organizations/$org/inventory-divergence-proof',
    body: batches,
  );
  Future<Object?> inventoryReceiptProof(
    String org,
    List<List<Map<String, Object?>>> batches,
  ) => _request(
    'POST',
    '/v1/organizations/$org/inventory-receipts-proof',
    body: batches,
  );
  Future<Object?> inventoryMetadataProof(
    String org,
    int after,
    List<Map<String, Object?>> edits,
  ) => _request(
    'POST',
    '/v1/organizations/$org/inventory-metadata-proof?after=$after',
    body: edits,
  );
  Future<Object?> inventoryPush(String org, List<Map<String, Object?>> batch) =>
      _request('POST', '/v1/organizations/$org/inventory-batches', body: batch);
  Future<Object?> inventoryPull(String org, int cursor) =>
      _request('GET', '/v1/organizations/$org/inventory-changes?after=$cursor');
  Future<Object?> analyzePlant(String org, List<int> image) async {
    final timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!authorized()) _client.close(force: true);
    });
    try {
      return await _request(
        'POST',
        '/v1/organizations/$org/plant-analysis',
        image: image,
      );
    } finally {
      timer.cancel();
    }
  }

  Future<Object?> generalAssistant(String org, String question) => _request(
    'POST',
    '/v1/organizations/$org/assistant',
    body: {'question': question, 'consent': true},
    responseSeconds: 100,
  );
  Future<Object?> weather(String org, double latitude, double longitude) =>
      _request(
        'POST',
        '/v1/organizations/$org/weather',
        body: {'latitude': latitude, 'longitude': longitude, 'consent': true},
      );
  Future<GeneralReply> streamAssistant(
    String org,
    String question,
    List<GeneralContextTurn> context,
    void Function(String) progress,
  ) async {
    if (!authorized() || _token == null || context.length > 2) {
      throw const FarmSyncHttpError(403);
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..findProxy = ((_) => 'DIRECT');
    final timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!authorized()) client.close(force: true);
    });
    Future<GeneralReply> run() async {
      final req = await client.postUrl(
        origin.resolve('/v1/organizations/$org/assistant-stream'),
      );
      if (!authorized()) {
        req.abort();
        throw const FarmSyncHttpError(403);
      }
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      req.headers.set(HttpHeaders.acceptHeader, 'application/x-ndjson');
      req.write(
        jsonEncode({
          'question': question,
          'consent': true,
          'context': context.map((t) => t.toJson()).toList(),
        }),
      );
      final res = await req.close();
      if (res.statusCode != 200) throw FarmSyncHttpError(res.statusCode);
      var pending = <int>[];
      var total = 0, frames = 0;
      var done = false;
      String? model;
      final out = StringBuffer();
      void accept() {
        if (!authorized() || done || pending.isEmpty || ++frames > 1024) {
          throw const FormatException('Invalid stream');
        }
        final row = jsonDecode(utf8.decode(pending));
        pending = <int>[];
        if (row is! Map ||
            row.length != 3 ||
            row['delta'] is! String ||
            row['model'] is! String ||
            row['done'] is! bool) {
          throw const FormatException('Invalid stream');
        }
        final name = row['model'] as String, text = row['delta'] as String;
        if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:/-]{0,119}$').hasMatch(name) ||
            model != null && model != name ||
            text.contains(
              RegExp(
                r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f\u202a-\u202e\u2066-\u2069]',
              ),
            )) {
          throw const FormatException('Invalid stream');
        }
        model = name;
        done = row['done'] as bool;
        if (done && text.isNotEmpty) {
          throw const FormatException('Invalid final frame');
        }
        out.write(text);
        if (out.length > 6000) throw const FormatException('Response too long');
        if (text.isNotEmpty) progress(out.toString());
      }

      await for (final chunk in res) {
        if (!authorized()) throw const FarmSyncHttpError(403);
        total += chunk.length;
        if (total > 65536) throw const FormatException('Response too large');
        for (final b in chunk) {
          if (b == 10) {
            accept();
          } else {
            pending.add(b);
            if (pending.length > 16384) {
              throw const FormatException('Response too large');
            }
          }
        }
      }
      if (pending.isNotEmpty) accept();
      if (!done ||
          model == null ||
          out.toString().trim().isEmpty ||
          !authorized()) {
        throw const FormatException('Incomplete stream');
      }
      return GeneralReply(out.toString().trim(), model!);
    }

    try {
      return await run().timeout(const Duration(seconds: 90));
    } finally {
      timer.cancel();
      client.close(force: true);
    }
  }

  Future<void> close() async {
    try {
      if (_token != null) await _request('POST', '/v1/logout', revoking: true);
    } catch (_) {
      /* Remote token expires; never persist it. */
    } finally {
      _token = null;
      _client.close(force: true);
    }
  }
}
