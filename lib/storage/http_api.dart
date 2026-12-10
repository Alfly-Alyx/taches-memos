import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'oauth.dart';
import 'storage_backend.dart';

/// Réponse HTTP lue entièrement.
class ApiResponse {
  ApiResponse(this.status, this.body, this.headers);
  final int status;
  final Uint8List body;
  final HttpHeaders headers;

  bool get ok => status >= 200 && status < 300;

  Map<String, dynamic> get json =>
      jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
}

/// Client des API en ligne (Microsoft Graph, Google Drive) : jeton d'accès,
/// nouvel essai après un jeton expiré ou une limite de débit, messages
/// d'erreur lisibles.
class ApiClient {
  ApiClient(this.service, this.tokens, {HttpClient? client})
    : _http = client ?? HttpClient() {
    _http.connectionTimeout = const Duration(seconds: 15);
  }

  final String service;
  final AccessTokenSource tokens;
  final HttpClient _http;

  Future<ApiResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    bool followRedirects = true,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final r = await _once(method, url, headers, body, followRedirects);
      if (r.status == 401 && attempt == 0) {
        tokens.invalidate();
        continue;
      }
      if ((r.status == 429 || r.status == 503) && attempt < 3) {
        final wait = int.tryParse(r.headers.value('retry-after') ?? '') ?? 2;
        await Future<void>.delayed(Duration(seconds: wait.clamp(1, 30)));
        continue;
      }
      return r;
    }
  }

  Future<ApiResponse> _once(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
    bool followRedirects,
  ) async {
    final token = await tokens.accessToken();
    try {
      final req = await _http.openUrl(method, url);
      req.followRedirects = followRedirects;
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      headers.forEach(req.headers.set);
      if (body != null) {
        req.contentLength = body.length;
        req.add(body);
      } else if (method != 'GET' && method != 'DELETE') {
        req.contentLength = 0;
      }
      final res = await req.close().timeout(const Duration(minutes: 2));
      final bytes = await res.fold<BytesBuilder>(
        BytesBuilder(copy: false),
        (b, d) => b..add(d),
      );
      return ApiResponse(res.statusCode, bytes.takeBytes(), res.headers);
    } on SocketException catch (e) {
      throw StorageException(
        tr('{service} injoignable (pas de réseau ?).', {'service': service}),
        e,
      );
    } on HandshakeException catch (e) {
      throw StorageException(
        tr('Connexion sécurisée à {service} refusée.', {'service': service}),
        e,
      );
    } on TimeoutException catch (e) {
      throw StorageException(
        tr('{service} ne répond pas.', {'service': service}),
        e,
      );
    }
  }

  /// Lève une [StorageException] lisible si la réponse est une erreur.
  void check(ApiResponse r, String what, {List<int> ok = const []}) {
    if (r.ok || ok.contains(r.status)) return;
    throw StorageException(switch (r.status) {
      401 => tr('Autorisation {service} expirée : reconnectez le compte.', {
        'service': service,
      }),
      403 => tr('Accès refusé par {service} ({what}).', {
        'service': service,
        'what': what,
      }),
      404 => tr('Introuvable sur {service} ({what}).', {
        'service': service,
        'what': what,
      }),
      507 || 413 => tr('Espace {service} plein.', {'service': service}),
      _ => tr('Erreur {service} ({status}) : {what}.', {
        'service': service,
        'status': r.status,
        'what': what,
      }),
    });
  }

  void close() => _http.close(force: true);
}
