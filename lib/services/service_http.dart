import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:taches_memos/l10n/tr.dart';

import '../storage/storage_backend.dart';
import '../storage/tls_trust.dart';

class ServiceResponse {
  ServiceResponse(this.status, this.body, this.headers);
  final int status;
  final Uint8List body;
  final HttpHeaders headers;

  bool get ok => status >= 200 && status < 300;
  String get text => utf8.decode(body, allowMalformed: true);
  Object? get json => jsonDecode(text);
}

/// Client HTTP des services de tâches : identification fixe (Basic ou
/// jeton), certificat auto-signé accepté par l'utilisateur, attente quand
/// le service limite le débit, messages d'erreur lisibles.
class ServiceHttp {
  ServiceHttp(
    this.service,
    this.authorization, {
    String? trustedCertificate,
    HttpClient? client,
  }) : _http = client ?? HttpClient(),
       _pin = CertificatePin(trustedCertificate) {
    _http.connectionTimeout = const Duration(seconds: 15);
    _http.badCertificateCallback = (cert, host, port) => _pin.accept(cert);
  }

  static String basic(String user, String password) =>
      'Basic ${base64Encode(utf8.encode('$user:$password'))}';

  final String service;
  final String authorization;
  final HttpClient _http;
  final CertificatePin _pin;

  Future<ServiceResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Object? json,
    List<int>? body,
  }) async {
    final data = json == null ? body : utf8.encode(jsonEncode(json));
    for (var attempt = 0; ; attempt++) {
      final r = await _once(method, url, {
        if (json != null) 'Content-Type': 'application/json',
        ...headers,
      }, data);
      if ((r.status == 429 || r.status == 503) && attempt < 3) {
        final wait = int.tryParse(r.headers.value('retry-after') ?? '') ?? 2;
        // Attente longue demandée : ce sera pour la prochaine synchro.
        if (wait <= 30) {
          await Future<void>.delayed(Duration(seconds: wait < 1 ? 1 : wait));
          continue;
        }
      }
      return r;
    }
  }

  Future<ServiceResponse> _once(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
  ) async {
    _pin.rejected = null;
    try {
      final req = await _http.openUrl(method, url);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.authorizationHeader, authorization);
      headers.forEach(req.headers.set);
      req.contentLength = body?.length ?? 0;
      if (body != null) req.add(body);
      final res = await req.close().timeout(const Duration(minutes: 1));
      final bytes = await res
          .fold<BytesBuilder>(BytesBuilder(copy: false), (b, d) => b..add(d))
          .timeout(const Duration(minutes: 2));
      return ServiceResponse(res.statusCode, bytes.takeBytes(), res.headers);
    } on SocketException catch (e) {
      throw StorageException(
        tr('{service} injoignable (pas de réseau ?).', {'service': service}),
        e,
      );
    } on TlsException catch (e) {
      throw _pin.handshakeError(url.host, e);
    } on HttpException catch (e) {
      throw StorageException(
        tr('{service} injoignable (pas de réseau ?).', {'service': service}),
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
  void check(ServiceResponse r, String what, {List<int> ok = const []}) {
    if (r.ok || ok.contains(r.status)) return;
    throw StorageException(switch (r.status) {
      401 => tr('Identifiant, mot de passe ou jeton refusé par {service}.', {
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
      _ => tr('Erreur {service} ({status}) : {what}.', {
        'service': service,
        'status': r.status,
        'what': what,
      }),
    });
  }

  void close() => _http.close(force: true);
}

/// Adresse saisie à la main : « https:// » ajouté s'il manque.
Uri parseServerUrl(String input) {
  var s = input.trim();
  if (!s.contains('://')) s = 'https://$s';
  if (!s.endsWith('/')) s = '$s/';
  final u = Uri.tryParse(s);
  if (u == null || u.host.isEmpty) {
    throw StorageException(tr('Adresse du serveur incorrecte.'));
  }
  return u;
}
