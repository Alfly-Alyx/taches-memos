import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/model_manager.dart';

/// Faux Hugging Face local : API de liste des fichiers, redirection vers un
/// « réseau de distribution », reprise par plage d'octets.
class FakeHub {
  FakeHub(this.data, {this.publishedSha});

  final Uint8List data;
  final String? publishedSha;
  late final HttpServer server;
  final ranges = <String?>[];

  /// Coupe la connexion après ce nombre d'octets (une fois).
  int? cutAfter;

  Uri get uri => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final path = req.uri.path;
      final res = req.response;
      if (path == '/api/models/${spec.repo}/tree/main') {
        res.headers.contentType = ContentType.json;
        res.write(
          jsonEncode([
            {'type': 'file', 'path': 'README.md', 'size': 10},
            {
              'type': 'file',
              'path': spec.file,
              'size': data.length,
              'lfs': {
                'oid': publishedSha ?? sha256.convert(data).toString(),
                'size': data.length,
              },
            },
          ]),
        );
      } else if (path == '/${spec.repo}/resolve/main/${spec.file}') {
        res.statusCode = HttpStatus.found;
        res.headers.set(HttpHeaders.locationHeader, '/cdn/blob');
      } else if (path == '/cdn/blob') {
        final range = req.headers.value(HttpHeaders.rangeHeader);
        ranges.add(range);
        var start = 0;
        if (range != null) {
          start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
          res.statusCode = HttpStatus.partialContent;
        }
        final cut = cutAfter;
        if (cut != null && start == 0) {
          cutAfter = null;
          // Longueur annoncée complète, mais seule une partie est envoyée :
          // le client voit la connexion se fermer en cours de route.
          res.contentLength = data.length;
          res.add(data.sublist(0, cut));
          try {
            await res.close();
          } catch (_) {}
          return;
        }
        res.contentLength = data.length - start;
        res.add(data.sublist(start));
      } else {
        res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });
  }

  static const spec = ModelSpec(
    label: 'Modèle de test',
    repo: 'test/modele',
    file: 'modele.gguf',
    approxBytes: 1000,
  );
}

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('modeles'));
  tearDown(() => dir.delete(recursive: true));

  final data = Uint8List.fromList(List.generate(300000, (i) => i * 7 % 251));

  test('premier lancement : téléchargement vérifié, puis prêt', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = ModelManager(directory: dir, spec: FakeHub.spec, hub: hub.uri);
    await m.init();
    expect(m.status, ModelStatus.absent);
    final seen = <ModelStatus>{};
    m.addListener(() => seen.add(m.status));
    await m.download();
    expect(m.status, ModelStatus.ready, reason: '${m.error}');
    expect(seen, containsAll([ModelStatus.downloading, ModelStatus.verifying]));
    expect(await File(m.path).readAsBytes(), data);
    expect(File('${m.path}.part').existsSync(), isFalse);
    expect(m.progress, 1);

    // Relance de l'appli : le modèle est déjà là.
    final again = ModelManager(
      directory: dir,
      spec: FakeHub.spec,
      hub: hub.uri,
    );
    await again.init();
    expect(again.isReady, isTrue);

    await again.delete();
    expect(again.status, ModelStatus.absent);
    expect(File(m.path).existsSync(), isFalse);
  });

  test('coupure : reprise là où le téléchargement s\'était arrêté', () async {
    final hub = FakeHub(data)..cutAfter = 120000;
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = ModelManager(directory: dir, spec: FakeHub.spec, hub: hub.uri);
    await m.init();
    await m.download();
    expect(m.status, ModelStatus.paused);
    expect(m.received, greaterThan(0));
    expect(m.received, lessThan(data.length));

    // Nouveau lancement : la partie déjà reçue est gardée.
    final next = ModelManager(directory: dir, spec: FakeHub.spec, hub: hub.uri);
    await next.init();
    expect(next.status, ModelStatus.paused);
    await next.download();
    expect(next.status, ModelStatus.ready, reason: '${next.error}');
    expect(hub.ranges.last, startsWith('bytes='));
    expect(await File(next.path).readAsBytes(), data);
  });

  test('fichier altéré : refusé et supprimé', () async {
    final hub = FakeHub(data, publishedSha: '0' * 64);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = ModelManager(directory: dir, spec: FakeHub.spec, hub: hub.uri);
    await m.init();
    await m.download();
    expect(m.status, ModelStatus.failed);
    expect(m.error, contains('altéré'));
    expect(File(m.path).existsSync(), isFalse);
    expect(File('${m.path}.part').existsSync(), isFalse);
  });

  test('pas de réseau : erreur claire, nouvel essai possible', () async {
    final m = ModelManager(
      directory: dir,
      spec: FakeHub.spec,
      hub: Uri.parse('http://127.0.0.1:1'),
    );
    await m.init();
    await m.download();
    expect(m.status, ModelStatus.failed);
    expect(m.error, contains('connexion'));
  });
}
