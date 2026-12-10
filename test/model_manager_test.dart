import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:taches_memos/ai/model_manager.dart';

/// Faux Hugging Face local : API de liste des fichiers, redirection vers un
/// « réseau de distribution », plages d'octets.
class FakeHub {
  FakeHub(this.data, {this.publishedSha});

  final Uint8List data;
  final String? publishedSha;
  late final HttpServer server;

  /// Plages demandées au réseau de distribution.
  final ranges = <String?>[];

  /// Coupe la connexion après ce nombre d'octets (une fois, morceau 0).
  int? cutAfter;

  /// Morceau qui commence à cet octet : la première fois, une partie est
  /// envoyée puis plus rien (connexion bloquée).
  int? stallAt;

  /// Morceau qui commence à cet octet : la première fois, envoyé au
  /// compte-gouttes (connexion bridée, mais jamais silencieuse).
  int? throttleAt;

  /// Réseau de distribution en panne (erreur 503).
  bool down = false;

  /// Tombe en panne après ce nombre de morceaux servis.
  int? downAfter;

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
        if (downAfter != null && ranges.length > downAfter!) down = true;
        if (down) {
          res.statusCode = HttpStatus.serviceUnavailable;
          await res.close();
          return;
        }
        var start = 0;
        var end = data.length - 1;
        if (range != null) {
          final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range)!;
          start = int.parse(m[1]!);
          if (m[2]!.isNotEmpty) end = min(int.parse(m[2]!), data.length - 1);
          res.statusCode = HttpStatus.partialContent;
          res.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/${data.length}',
          );
        }
        final body = data.sublist(start, end + 1);
        res.contentLength = body.length;
        final cut = cutAfter;
        if (cut != null && start == 0) {
          cutAfter = null;
          // Longueur annoncée complète, mais seule une partie est envoyée :
          // le client voit la connexion se fermer en cours de route.
          res.add(body.sublist(0, cut));
          try {
            await res.close();
          } catch (_) {}
          return;
        }
        if (throttleAt == start) {
          throttleAt = null;
          try {
            for (var o = 0; o < body.length; o += 1024) {
              res.add(body.sublist(o, min(o + 1024, body.length)));
              await res.flush();
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
            await res.close();
          } catch (_) {}
          return;
        }
        if (stallAt == start) {
          stallAt = null;
          res.add(body.sublist(0, body.length ~/ 2));
          try {
            await res.flush();
            await Future<void>.delayed(const Duration(seconds: 3));
            res.add(body.sublist(body.length ~/ 2));
            await res.close();
          } catch (_) {}
          return;
        }
        res.add(body);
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

ModelManager manager(Directory dir, FakeHub hub) => ModelManager(
  directory: dir,
  spec: FakeHub.spec,
  hub: hub.uri,
  pieceSize: 64 * 1024,
  connections: 3,
  slowAfter: const Duration(seconds: 1),
  idleTimeout: const Duration(seconds: 1),
);

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('modeles'));
  tearDown(() => dir.delete(recursive: true));

  final data = Uint8List.fromList(List.generate(300000, (i) => i * 7 % 251));

  test('nouveau modèle en place : l\'ancien est supprimé', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final old = File(p.join(dir.path, 'qwen2.5-3b-instruct-q4_k_m.gguf'))
      ..writeAsBytesSync([1, 2, 3]);
    final oldPart = File(p.join(dir.path, 'autre.gguf.part'))
      ..writeAsBytesSync([4]);
    final keep = File(p.join(dir.path, 'notes.txt'))..writeAsStringSync('x');
    final sub = Directory(p.join(dir.path, 'banc'))..createSync();
    final subModel = File(p.join(sub.path, 'essai.gguf'))
      ..writeAsBytesSync([5]);
    final m = manager(dir, hub);
    await m.init();
    // Tant que le nouveau n'est pas prêt, l'ancien reste.
    expect(old.existsSync(), isTrue);
    await m.download();
    expect(m.status, ModelStatus.ready, reason: '${m.error}');
    expect(old.existsSync(), isFalse);
    expect(oldPart.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
    expect(subModel.existsSync(), isTrue);
    expect(File(m.path).existsSync(), isTrue);

    // Lancement suivant, modèle prêt : les restes (autre .gguf, modèles des
    // mesures dans « banc ») sont supprimés.
    final stray = File(p.join(dir.path, 'gemma.gguf'))..writeAsBytesSync([6]);
    await manager(dir, hub).init();
    expect(stray.existsSync(), isFalse);
    expect(sub.existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
    expect(File(m.path).existsSync(), isTrue);
  });

  test('premier lancement : téléchargement vérifié, puis prêt', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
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
    final again = manager(dir, hub);
    await again.init();
    expect(again.isReady, isTrue);

    await again.delete();
    expect(again.status, ModelStatus.absent);
    expect(File(m.path).existsSync(), isFalse);
  });

  test(
    'morceaux en parallèle ; coupure ou blocage : morceau recommencé',
    () async {
      final hub = FakeHub(data)
        ..cutAfter = 30000
        ..stallAt = 2 * 64 * 1024;
      await hub.start();
      addTearDown(() => hub.server.close(force: true));
      final m = manager(dir, hub);
      await m.init();
      await m.download();
      expect(m.status, ModelStatus.ready, reason: '${m.error}');
      expect(await File(m.path).readAsBytes(), data);
      // 5 morceaux de 64 Ko, plus les deux recommencés.
      expect(hub.ranges, hasLength(7));
      expect(hub.ranges, everyElement(matches(RegExp(r'^bytes=\d+-\d+$'))));
      expect(File('${m.path}.part.json').existsSync(), isFalse);
    },
  );

  test('connexion bridée : morceau recommencé ailleurs', () async {
    final hub = FakeHub(data)..throttleAt = 64 * 1024;
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
    await m.init();
    final sw = Stopwatch()..start();
    await m.download();
    expect(m.status, ModelStatus.ready, reason: '${m.error}');
    expect(await File(m.path).readAsBytes(), data);
    expect(hub.ranges, hasLength(6));
    // Bridé jusqu'au bout, le morceau aurait pris 13 s.
    expect(sw.elapsed, lessThan(const Duration(seconds: 6)));
  });

  test('panne : pause, puis reprise des seuls morceaux manquants', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
    await m.init();
    hub.downAfter = 2;
    await m.download();
    expect(m.status, ModelStatus.paused);
    expect(m.error, contains('reprendra'));
    expect(m.received, greaterThan(0));
    expect(m.received, lessThan(data.length));
    final state = jsonDecode(
      File('${m.path}.part.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final done = (state['done'] as List).cast<int>();
    expect(done, isNotEmpty);

    // Nouveau lancement : les morceaux reçus sont gardés.
    hub
      ..down = false
      ..downAfter = null
      ..ranges.clear();
    final next = manager(dir, hub);
    await next.init();
    expect(next.status, ModelStatus.paused);
    expect(next.received, done.length * 64 * 1024);
    await next.download();
    expect(next.status, ModelStatus.ready, reason: '${next.error}');
    expect(hub.ranges, hasLength(5 - done.length));
    for (final i in done) {
      expect(hub.ranges, isNot(contains(startsWith('bytes=${i * 65536}-'))));
    }
    expect(await File(next.path).readAsBytes(), data);
  });

  test(
    '.part d\'une version précédente (d\'un seul tenant) : repris',
    () async {
      final hub = FakeHub(data);
      await hub.start();
      addTearDown(() => hub.server.close(force: true));
      final m = manager(dir, hub);
      await File('${m.path}.part').writeAsBytes(data.sublist(0, 150000));
      await m.init();
      expect(m.status, ModelStatus.paused);
      await m.download();
      expect(m.status, ModelStatus.ready, reason: '${m.error}');
      // 150 000 octets = 2 morceaux entiers de 64 Ko gardés, 3 demandés.
      expect(hub.ranges, hasLength(3));
      expect(await File(m.path).readAsBytes(), data);
    },
  );

  test('fichier altéré : refusé et supprimé', () async {
    final hub = FakeHub(data, publishedSha: '0' * 64);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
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
