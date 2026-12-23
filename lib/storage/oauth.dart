import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import 'storage_backend.dart';

/// Service OAuth 2.0 (Google, Microsoft) pour une application installée :
/// pas de secret côté serveur, échange protégé par PKCE.
class OAuthProvider {
  const OAuthProvider({
    required this.name,
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    required this.clientId,
    required this.scopes,
    this.clientSecret,
    this.extraAuthParams = const {},
  });

  final String name;
  final Uri authorizationEndpoint;
  final Uri tokenEndpoint;
  final String clientId;

  /// Google l'exige pour les applications de bureau, sans le considérer
  /// comme secret. Fourni à la compilation, jamais dans le dépôt.
  final String? clientSecret;
  final List<String> scopes;
  final Map<String, String> extraAuthParams;

  bool get isConfigured => clientId.isNotEmpty;
}

/// Identifiants d'application, fournis à la compilation :
///   flutter build windows --dart-define=ONEDRIVE_CLIENT_ID=…
///     --dart-define=GOOGLE_CLIENT_ID=… --dart-define=GOOGLE_CLIENT_SECRET=…
class OAuthProviders {
  static const _msClientId = String.fromEnvironment('ONEDRIVE_CLIENT_ID');
  static const _gClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
  static const _gClientSecret = String.fromEnvironment('GOOGLE_CLIENT_SECRET');

  /// Identifiants saisis dans l'appli : ils remplacent ceux de la
  /// compilation. Chacun peut ainsi utiliser sa propre application
  /// Microsoft ou Google.
  static String _msUser = '';
  static String _gUser = '';
  static String _gUserSecret = '';

  static const _msKey = 'oauth_microsoft_id';
  static const _gKey = 'oauth_google_id';
  static const _gSecretKey = 'oauth_google_secret';

  static Future<void> load(
    Future<String?> Function(String key) setting,
    Future<String?> Function(String key) secret,
  ) async {
    _msUser = await setting(_msKey) ?? '';
    _gUser = await setting(_gKey) ?? '';
    _gUserSecret = _gUser.isEmpty ? '' : await secret(_gSecretKey) ?? '';
  }

  static Future<void> setMicrosoft(
    String id,
    Future<void> Function(String key, String? value) setting,
  ) async {
    _msUser = id.trim();
    await setting(_msKey, _msUser.isEmpty ? null : _msUser);
  }

  static Future<void> setGoogle(
    String id,
    String clientSecret,
    Future<void> Function(String key, String? value) setting,
    Future<void> Function(String key, String? value) secret,
  ) async {
    _gUser = id.trim();
    _gUserSecret = clientSecret.trim();
    await setting(_gKey, _gUser.isEmpty ? null : _gUser);
    await secret(_gSecretKey, _gUserSecret.isEmpty ? null : _gUserSecret);
  }

  static String get _msId => _msUser.isNotEmpty ? _msUser : _msClientId;
  static String get _gId => _gUser.isNotEmpty ? _gUser : _gClientId;
  static String get _gSecret =>
      _gUser.isNotEmpty ? _gUserSecret : _gClientSecret;

  static OAuthProvider get oneDrive => OAuthProvider(
    name: tr('Microsoft'),
    authorizationEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
    ),
    tokenEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/token',
    ),
    clientId: _msId,
    // Dossier propre à l'application seulement (Applications/…).
    scopes: const ['Files.ReadWrite.AppFolder', 'offline_access'],
    extraAuthParams: const {'prompt': 'select_account'},
  );

  /// Microsoft To Do (synchronisation) : même application
  /// Microsoft que OneDrive.
  static OAuthProvider get microsoftTodo => OAuthProvider(
    name: tr('Microsoft'),
    authorizationEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
    ),
    tokenEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/token',
    ),
    clientId: _msId,
    scopes: const ['Tasks.ReadWrite', 'offline_access'],
    extraAuthParams: const {'prompt': 'select_account'},
  );

  /// Import depuis To Do : lecture seule.
  static OAuthProvider get microsoftTodoImport => OAuthProvider(
    name: microsoftTodo.name,
    authorizationEndpoint: microsoftTodo.authorizationEndpoint,
    tokenEndpoint: microsoftTodo.tokenEndpoint,
    clientId: _msId,
    scopes: const ['Tasks.Read', 'offline_access'],
    extraAuthParams: microsoftTodo.extraAuthParams,
  );

  static OAuthProvider get googleDrive => OAuthProvider(
    name: tr('Google'),
    authorizationEndpoint: Uri.parse(
      'https://accounts.google.com/o/oauth2/v2/auth',
    ),
    tokenEndpoint: Uri.parse('https://oauth2.googleapis.com/token'),
    clientId: _gId,
    clientSecret: _gSecret.isEmpty ? null : _gSecret,
    // Seulement les fichiers créés par l'application.
    scopes: const ['https://www.googleapis.com/auth/drive.file'],
    extraAuthParams: const {'access_type': 'offline', 'prompt': 'consent'},
  );
}

/// Jetons obtenus après connexion.
class OAuthTokens {
  OAuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
}

/// Connexion par le navigateur : ouvre la page du fournisseur, reçoit la
/// réponse sur un port local (127.0.0.1) et échange le code contre des
/// jetons.
///
/// [openBrowser] ouvre l'adresse dans le navigateur (url_launcher dans
/// l'application, simulé dans les tests).
Future<OAuthTokens> authorizeInBrowser(
  OAuthProvider p, {
  required Future<void> Function(Uri url) openBrowser,
  HttpClient? client,
  Duration timeout = const Duration(minutes: 5),
}) async {
  if (!p.isConfigured) {
    throw StorageException(
      tr(
        'Connexion {name} non configurée dans cette version de l\'application (identifiant d\'application manquant).',
        {'name': p.name},
      ),
    );
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  try {
    final redirect = 'http://127.0.0.1:${server.port}/';
    final verifier = _randomString(64);
    final challenge = base64Url
        .encode((await Sha256().hash(utf8.encode(verifier))).bytes)
        .replaceAll('=', '');
    final state = _randomString(24);
    final url = p.authorizationEndpoint.replace(
      queryParameters: {
        ...p.authorizationEndpoint.queryParameters,
        'client_id': p.clientId,
        'response_type': 'code',
        'redirect_uri': redirect,
        'scope': p.scopes.join(' '),
        'state': state,
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        ...p.extraAuthParams,
      },
    );
    await openBrowser(url);

    String? code;
    String? error;
    await for (final req in server.timeout(
      timeout,
      onTimeout: (sink) => sink.close(),
    )) {
      final q = req.uri.queryParameters;
      if (!q.containsKey('code') && !q.containsKey('error')) {
        // Autre requête du navigateur (icône…).
        req.response.statusCode = 404;
        await req.response.close();
        continue;
      }
      if (q['state'] != state) {
        error = tr('réponse inattendue');
      } else {
        code = q['code'];
        error = q['error_description'] ?? q['error'];
      }
      req.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html;
      req.response.write(
        '<!doctype html><meta charset="utf-8"><title>${tr('Tâches et mémos')}</title>'
        '<body style="font-family:sans-serif;padding:2em">${code != null ? tr("Connexion réussie. Vous pouvez revenir à l'application.") : tr("Connexion refusée. Revenez à l'application pour réessayer.")}</body>',
      );
      await req.response.close();
      break;
    }
    if (code == null) {
      throw StorageException(
        error == null
            ? tr('Connexion {name} non terminée (délai dépassé).', {
                'name': p.name,
              })
            : tr('Connexion {name} refusée : {error}', {
                'name': p.name,
                'error': error,
              }),
      );
    }
    return await _tokenRequest(p, {
      'grant_type': 'authorization_code',
      'code': code,
      'redirect_uri': redirect,
      'code_verifier': verifier,
    }, client: client);
  } finally {
    await server.close(force: true);
  }
}

Future<OAuthTokens> _tokenRequest(
  OAuthProvider p,
  Map<String, String> params, {
  HttpClient? client,
  String? previousRefreshToken,
}) async {
  final http = client ?? HttpClient();
  try {
    final req = await http.postUrl(p.tokenEndpoint);
    req.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
      charset: 'utf-8',
    );
    req.write(
      Uri(
        queryParameters: {
          ...params,
          'client_id': p.clientId,
          if (p.clientSecret != null) 'client_secret': p.clientSecret!,
        },
      ).query,
    );
    final res = await req.close().timeout(const Duration(seconds: 30));
    final body = await utf8.decodeStream(res);
    Map<String, dynamic> j;
    try {
      j = jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      j = const {};
    }
    if (res.statusCode != 200 || j['access_token'] is! String) {
      final err = j['error'];
      throw StorageException(
        err == 'invalid_grant'
            ? tr(
                'Autorisation {name} expirée ou retirée : reconnectez le compte.',
                {'name': p.name},
              )
            : tr('Connexion {name} impossible ({statusCode}{v}).', {
                'name': p.name,
                'statusCode': res.statusCode,
                'v': err == null ? '' : ', $err',
              }),
      );
    }
    final refresh = j['refresh_token'] as String? ?? previousRefreshToken;
    if (refresh == null) {
      throw StorageException(
        tr('{name} n\'a pas fourni de jeton durable : reconnectez le compte.', {
          'name': p.name,
        }),
      );
    }
    final expires = (j['expires_in'] as num?)?.toInt() ?? 3600;
    return OAuthTokens(
      accessToken: j['access_token'] as String,
      refreshToken: refresh,
      expiresAt: DateTime.now().add(Duration(seconds: expires - 60)),
    );
  } on SocketException catch (e) {
    throw StorageException(
      tr('{name} injoignable (pas de réseau ?).', {'name': p.name}),
      e,
    );
  } on TimeoutException catch (e) {
    throw StorageException(tr('{name} ne répond pas.', {'name': p.name}), e);
  } finally {
    if (client == null) http.close();
  }
}

/// Fournit un jeton d'accès valide, renouvelé avec le jeton durable.
abstract class AccessTokenSource {
  Future<String> accessToken();

  /// Le jeton a été refusé (401) : le prochain appel en demande un neuf.
  void invalidate();
}

class OAuthSession implements AccessTokenSource {
  OAuthSession(
    this.provider,
    this._refreshToken, {
    this.onRefreshTokenChanged,
    HttpClient? client,
  }) : _client = client; // ignore: prefer_initializing_formals

  final OAuthProvider provider;
  String _refreshToken;

  /// Appelé quand le fournisseur remplace le jeton durable (Microsoft le
  /// fait régulièrement) : il faut l'enregistrer.
  final Future<void> Function(String refreshToken)? onRefreshTokenChanged;
  final HttpClient? _client;
  String? _access;
  DateTime _expires = DateTime(2000);
  Future<String>? _pending;

  String get refreshToken => _refreshToken;

  @override
  Future<String> accessToken() {
    if (_access != null && DateTime.now().isBefore(_expires)) {
      return Future.value(_access);
    }
    return _pending ??= _refresh().whenComplete(() => _pending = null);
  }

  Future<String> _refresh() async {
    final t = await _tokenRequest(
      provider,
      {'grant_type': 'refresh_token', 'refresh_token': _refreshToken},
      client: _client,
      previousRefreshToken: _refreshToken,
    );
    _access = t.accessToken;
    _expires = t.expiresAt;
    if (t.refreshToken != _refreshToken) {
      _refreshToken = t.refreshToken;
      await onRefreshTokenChanged?.call(_refreshToken);
    }
    return _access!;
  }

  @override
  void invalidate() => _access = null;
}

String _randomString(int length) {
  const chars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final r = Random.secure();
  return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
}
