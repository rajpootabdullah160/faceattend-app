import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/app_error.dart';
import '../domain/register.dart';

typedef Exchange = Future<Json> Function(String endpoint, String token, String op, Json args);

/// The campus HTTPS client. No cookies, redirects, cleartext or custom certificates.
class Campus {
  /// Returns the bare origin, or an empty string for "no campus".
  static String validate(String origin) {
    if (origin.isEmpty) return '';
    const refused = AppError('Use the campus HTTPS origin without a path.', 'denied');
    final u = Uri.tryParse(origin);
    if (u == null || u.scheme != 'https' || u.host.isEmpty || u.userInfo.isNotEmpty || u.hasQuery || u.hasFragment ||
        (u.path.isNotEmpty && u.path != '/') || u.port > 65535) {
      throw refused;
    }
    return 'https://${u.authority}';
  }

  static Future<Json> exchange(String endpoint, String token, String op, Json args) {
    final base = validate(endpoint);
    if (base.isEmpty) throw const SocketException('No campus');
    return post(Uri.parse('$base/api'), token, op, args);
  }

  static HttpClient? _client;
  static int _used = 0;

  /// One client keeps its connections open between requests, which saves most of the waiting.
  /// A change gets a new connection after a pause, so it never goes into one that has just died.
  static HttpClient _open({required bool reading}) {
    final now = DateTime.now().millisecondsSinceEpoch, idle = now - _used;
    if (idle > (reading ? 25000 : 4000)) reset();
    _used = now;
    return _client ??= HttpClient()
      ..connectionTimeout = const Duration(seconds: 9)
      ..idleTimeout = const Duration(seconds: 25)
      ..maxConnectionsPerHost = 8;
  }

  /// Forgets open connections. Requests that are still running may finish.
  static void reset() {
    _client?.close();
    _client = null;
  }

  /// Requests that change nothing. They may run side by side and be repeated.
  static bool reads(String op, Json args) =>
      const ['home', 'watch', 'inspect', 'mine', 'students'].contains(op) ||
      op == 'directory' && const ['catalog', 'list', 'lookup', 'status', 'headcount', 'pending', 'checkFace'].contains(args['cmd']);

  static Future<Json> post(Uri url, String token, String op, Json args) async {
    final reading = reads(op, args);
    try {
      return await _send(url, token, op, args, reading);
    } on IOException catch (e) {
      reset();
      final dropped = e is SocketException || e is HttpException && e.message.startsWith('Connection');
      if (!reading || !dropped) rethrow;
      return _send(url, token, op, args, reading);
    } catch (_) {
      reset();
      rethrow;
    }
  }

  static Future<Json> _send(Uri url, String token, String op, Json args, bool reading) async {
    const patience = Duration(seconds: 28);
    final body = utf8.encode(jsonEncode({'op': op, 'args': args}));
    final request = await _open(reading: reading).postUrl(url)
      ..followRedirects = false
      ..contentLength = body.length;
    try {
      request.headers.set('Content-Type', 'application/json; charset=utf-8');
      if (token.isNotEmpty) request.headers.set('Authorization', 'Bearer $token');
      request.add(body);
      final response = await request.close().timeout(patience);
      if (response.statusCode != 200) throw const HttpException('Unexpected reply');
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(patience)) {
        if (bytes.length + chunk.length > 32000000) throw const HttpException('Reply too large');
        bytes.add(chunk);
      }
      final reply = jsonDecode(utf8.decode(bytes.takeBytes())) as Json;
      if (!reply.containsKey('ok')) throw const HttpException('Unexpected reply');
      return reply;
    } catch (_) {
      request.abort();
      rethrow;
    }
  }
}
