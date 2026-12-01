import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Moteur de génération de texte local.
///
/// Aucune implémentation n'appelle de service en ligne : soit un
/// `llama-server` (llama.cpp) lancé par l'application sur cet ordinateur,
/// soit un serveur compatible déjà lancé sur le réseau local (par exemple le
/// PC, utilisé depuis le téléphone).
abstract class AiEngine {
  String get displayName;

  /// Envoie une demande et renvoie la réponse brute du modèle. Si
  /// [jsonSchema] est donné, la sortie est contrainte à ce schéma JSON.
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  });

  /// Vérifie que le moteur répond (le démarre au besoin).
  Future<void> check();

  /// Libère la mémoire (arrête le modèle s'il a été lancé par l'appli).
  Future<void> unload();
}

class AiException implements Exception {
  AiException(this.message, [this.cause]);
  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Adresse autorisée : boucle locale ou réseau privé uniquement, pour qu'aucune
/// donnée ne parte vers un service en ligne.
bool isLocalAddress(Uri uri) {
  final h = uri.host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local') || h.endsWith('.lan')) {
    return true;
  }
  final ip = InternetAddress.tryParse(h);
  if (ip == null) return false;
  if (ip.isLoopback || ip.isLinkLocal) return true;
  if (ip.type == InternetAddressType.IPv4) {
    final b = ip.rawAddress;
    return b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
        (b[0] == 192 && b[1] == 168);
  }
  // IPv6 : adresses uniques locales fc00::/7.
  return (ip.rawAddress[0] & 0xfe) == 0xfc;
}

/// Client d'un serveur compatible avec l'API de llama-server
/// (`/v1/chat/completions`, `/health`), sur la machine ou le réseau local.
class LocalServerEngine implements AiEngine {
  LocalServerEngine(this.baseUrl, {this.timeout = const Duration(minutes: 3)}) {
    if (!isLocalAddress(baseUrl)) {
      throw AiException(
        'Adresse refusée : ${baseUrl.host}. Seuls cet ordinateur et le '
        'réseau local sont autorisés.',
      );
    }
  }

  final Uri baseUrl;
  final Duration timeout;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 5);

  @override
  String get displayName => 'Serveur local (${baseUrl.host}:${baseUrl.port})';

  @override
  Future<void> check() async {
    try {
      final req = await _http.getUrl(baseUrl.resolve('/health'));
      final res = await req.close().timeout(const Duration(seconds: 5));
      await res.drain<void>();
      if (res.statusCode != 200) {
        throw AiException(
          'Le serveur d\'IA répond mais n\'est pas prêt '
          '(code ${res.statusCode}).',
        );
      }
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException('Serveur d\'IA injoignable à $baseUrl.', e);
    }
  }

  @override
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  }) async {
    final body = <String, Object?>{
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      'max_tokens': maxTokens,
      'temperature': temperature,
      'stream': false,
      if (jsonSchema != null)
        'response_format': {
          'type': 'json_schema',
          'json_schema': {'name': 'reponse', 'schema': jsonSchema},
        },
    };
    try {
      final req = await _http.postUrl(baseUrl.resolve('/v1/chat/completions'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode(body)));
      final res = await req.close().timeout(timeout);
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        throw AiException(
          'Erreur du serveur d\'IA (code ${res.statusCode}) : '
          '${text.length > 300 ? text.substring(0, 300) : text}',
        );
      }
      final j = jsonDecode(text) as Map<String, dynamic>;
      final choices = j['choices'] as List;
      final msg = (choices.first as Map)['message'] as Map;
      return (msg['content'] as String?) ?? '';
    } on AiException {
      rethrow;
    } on TimeoutException catch (e) {
      throw AiException('Le modèle met trop de temps à répondre.', e);
    } catch (e) {
      throw AiException('Échange avec le serveur d\'IA impossible : $e', e);
    }
  }

  @override
  Future<void> unload() async {}

  void close() => _http.close(force: true);
}

/// `llama-server` lancé et arrêté par l'application, sur cet ordinateur
/// uniquement (adresse 127.0.0.1).
///
/// Réglages pensés pour un portable sans carte graphique dédiée (PC cible :
/// Dell Latitude E5490, processeur Intel « U » de 15 W, 8 Go) : calcul sur
/// le processeur seul, un fil par cœur physique, une seule requête à la
/// fois, contexte de 4096 jetons (environ 150 Mo de mémoire pour un modèle
/// 3B). Les textes importés longs sont envoyés par morceaux.
class ManagedLlamaEngine implements AiEngine {
  ManagedLlamaEngine({
    required this.serverPath,
    required this.modelPath,
    this.threads,
    this.contextSize = 4096,
    this.startTimeout = const Duration(minutes: 2),
  });

  final String serverPath;
  final String modelPath;
  final int? threads;
  final int contextSize;
  final Duration startTimeout;

  Process? _process;
  LocalServerEngine? _client;
  Future<LocalServerEngine>? _starting;
  final _log = StringBuffer();

  bool get isRunning => _process != null;

  @override
  String get displayName =>
      'llama.cpp (${modelPath.split(RegExp(r'[\\/]')).last})';

  Future<LocalServerEngine> _ensureStarted() {
    if (_client != null) return Future.value(_client);
    return _starting ??= _start().whenComplete(() => _starting = null);
  }

  Future<LocalServerEngine> _start() async {
    if (!File(serverPath).existsSync()) {
      throw AiException('Programme llama-server introuvable : $serverPath');
    }
    if (!File(modelPath).existsSync()) {
      throw AiException('Modèle introuvable : $modelPath');
    }
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    final t = threads ?? defaultThreads(Platform.numberOfProcessors);
    final p = await Process.start(serverPath, [
      '-m', modelPath, //
      '--host', '127.0.0.1',
      '--port', '$port',
      '-c', '$contextSize',
      '-t', '$t',
      '-tb', '$t',
      // Processeur seul : la puce graphique intégrée (UHD 620) n'accélère
      // pas, et l'utiliser consomme davantage.
      '-ngl', '0',
      '--parallel', '1',
      '--no-webui',
    ]);
    _log.clear();
    void keep(String s) {
      _log.write(s);
      if (_log.length > 8000) {
        final tail = _log.toString().substring(_log.length - 4000);
        _log
          ..clear()
          ..write(tail);
      }
    }

    p.stdout.transform(utf8.decoder).listen(keep);
    p.stderr.transform(utf8.decoder).listen(keep);
    var exited = false;
    unawaited(
      p.exitCode.then((_) {
        exited = true;
        if (identical(_process, p)) {
          _process = null;
          _client = null;
        }
      }),
    );
    _process = p;

    // Sur processeur, une longue réponse (analyse d'un texte importé) peut
    // prendre plusieurs minutes.
    final client = LocalServerEngine(
      Uri.parse('http://127.0.0.1:$port'),
      timeout: const Duration(minutes: 10),
    );
    final deadline = DateTime.now().add(startTimeout);
    while (true) {
      if (exited) {
        throw AiException(
          'llama-server s\'est arrêté au démarrage :\n'
          '${_tail(_log.toString())}',
        );
      }
      try {
        await client.check();
        break;
      } catch (_) {
        if (DateTime.now().isAfter(deadline)) {
          await unload();
          throw AiException('Le modèle ne démarre pas (délai dépassé).');
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    _client = client;
    return client;
  }

  /// Un fil par cœur physique (les processeurs Intel en ont deux logiques
  /// par cœur) : au-delà, le calcul ne va pas plus vite et chauffe
  /// davantage. Au moins 1, au plus 8.
  static int defaultThreads(int logicalProcessors) =>
      (logicalProcessors ~/ 2).clamp(1, 8);

  static String _tail(String s) =>
      s.length > 1500 ? s.substring(s.length - 1500) : s;

  @override
  Future<void> check() async => _ensureStarted();

  @override
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  }) async {
    final c = await _ensureStarted();
    return c.complete(
      system: system,
      user: user,
      jsonSchema: jsonSchema,
      maxTokens: maxTokens,
      temperature: temperature,
    );
  }

  @override
  Future<void> unload() async {
    final p = _process;
    _process = null;
    _client?.close();
    _client = null;
    if (p != null) {
      p.kill();
      await p.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          p.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
    }
  }
}
