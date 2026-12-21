import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'ai.dart' show aiUrl;
import 'auth.dart';
import 'store.dart';

/// Requests to the admin pages of the MyManual server (ai-worker): the
/// login session goes along, and a session the server no longer takes is
/// renewed once. Answers are JSON; a failure is an [AuthException] with the
/// server's message.
class AdminApi {
  AdminApi(this.store, this.client, {Uri? base}) : _base = base ?? Uri.parse(aiUrl);

  final AppStore store;
  final http.Client client;
  final Uri _base;

  /// Sends [body] as JSON, or as is when it is bytes (a part of an upload).
  Future<Map<String, dynamic>> post(
    String path,
    Object body, {
    Map<String, String>? query,
    Duration timeout = const Duration(seconds: 25),
    bool renewed = false,
  }) async {
    final session = store.session;
    if (session == null) throw AuthException('login', 'Sesi berakhir. Silakan login kembali');
    final bytes = body is Uint8List;
    final http.Response response;
    try {
      response = await client
          .post(
            _base.resolve(path).replace(queryParameters: query),
            headers: {
              'content-type': bytes ? 'application/octet-stream' : 'application/json',
              sessionHeader: session.token,
            },
            body: bytes ? body : jsonEncode(body),
          )
          .timeout(timeout);
    } on Exception {
      throw AuthException('network', 'Koneksi terputus');
    }
    Map<String, dynamic>? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    } on FormatException {
      data = null;
    }
    // The server takes a session for a day; swap it and ask again.
    if (response.statusCode == 401 && !renewed && await store.renewSession() != null) {
      return post(path, body, query: query, timeout: timeout, renewed: true);
    }
    if (response.statusCode != 200 || data == null) {
      throw AuthException(
        data?['error'] as String? ?? 'server',
        data?['message'] as String? ?? 'Server sedang bermasalah (kode ${response.statusCode}).',
      );
    }
    return data;
  }
}
