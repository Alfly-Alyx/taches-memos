import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:taches_memos/diag/usage_journal.dart';
import 'package:taches_memos/update/update_controller.dart';
import 'package:taches_memos/update/version.dart';

/// Faux GitHub : liste des publications, fichiers et SHA256SUMS.txt.
class _FakeGitHub {
  late HttpServer server;
  final files = <String, List<int>>{};
  List<Map<String, dynamic>> releases = [];
  final requests = <String>[];

  /// Code de la liste des versions (404 : dépôt privé).
  int releasesStatus = HttpStatus.ok;

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests.add(req.uri.path);
      final path = req.uri.path;
      if (path == '/repos/$updateRepository/releases' &&
          releasesStatus != HttpStatus.ok) {
        req.response.statusCode = releasesStatus;
      } else if (path == '/repos/$updateRepository/releases') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(releases));
      } else if (path.startsWith('/redirige/')) {
        // Comme GitHub : le fichier est servi après une redirection.
        req.response.statusCode = HttpStatus.found;
        req.response.headers.set(
          HttpHeaders.locationHeader,
          '/fichiers/${path.substring('/redirige/'.length)}',
        );
      } else if (path.startsWith('/fichiers/') &&
          files.containsKey(path.substring('/fichiers/'.length))) {
        req.response.add(files[path.substring('/fichiers/'.length)]!);
      } else {
        req.response.statusCode = HttpStatus.notFound;
      }
      await req.response.close();
    });
  }

  /// Ajoute une publication avec ses fichiers (et l'empreinte publiée).
  void release(
    String tag,
    Map<String, List<int>> assets, {
    bool draft = false,
    Map<String, String>? wrongSums,
  }) {
    final sums = StringBuffer();
    final list = <Map<String, dynamic>>[];
    assets.forEach((name, bytes) {
      final key = '$tag/$name';
      files[key] = bytes;
      final sha = wrongSums?[name] ?? sha256.convert(bytes).toString();
      sums.writeln('$sha  $name');
      list.add({
        'name': name,
        'size': bytes.length,
        'browser_download_url': '$base/redirige/$key',
      });
    });
    files['$tag/SHA256SUMS.txt'] = utf8.encode(sums.toString());
    list.add({
      'name': 'SHA256SUMS.txt',
      'size': 0,
      'browser_download_url': '$base/fichiers/$tag/SHA256SUMS.txt',
    });
    releases.add({
      'tag_name': tag,
      'name': '$tag (version de test)',
      'draft': draft,
      'prerelease': tag.contains('-'),
      'html_url': 'https://github.com/$updateRepository/releases/tag/$tag',
      'assets': list,
    });
  }
}

void main() {
  group('versions', () {
    test('lecture de la partie numérique', () {
      expect(parseVersion('v0.2.1-test'), [0, 2, 1]);
      expect(parseVersion('1.10.0'), [1, 10, 0]);
      expect(parseVersion('nightly'), isNull);
    });

    test('comparaison', () {
      expect(isNewer('v0.1.1', '0.1.0'), isTrue);
      expect(isNewer('v0.10.0', '0.9.9'), isTrue);
      expect(isNewer('v1.0.0-test', '0.9.0'), isTrue);
      expect(isNewer('v0.1.0-test', '0.1.0'), isFalse);
      expect(isNewer('v0.0.9', '0.1.0'), isFalse);
      expect(isNewer('autre', '0.1.0'), isFalse);
    });

    test('la version par défaut est celle de pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final m = RegExp(
        r'^version:\s*(\d+\.\d+\.\d+)',
        multiLine: true,
      ).firstMatch(pubspec);
      expect(m, isNotNull);
      expect(appVersion, m![1]);
    });
  });

  group('UpdateController', () {
    late _FakeGitHub gh;
    late Directory dir;

    setUp(() async {
      gh = _FakeGitHub();
      await gh.start();
      dir = await Directory.systemTemp.createTemp('maj_test');
    });

    tearDown(() async {
      await gh.server.close(force: true);
      await dir.delete(recursive: true);
    });

    final exe = List<int>.generate(5000, (i) => i % 251);
    final apk = List<int>.generate(3000, (i) => (i * 7) % 256);

    UpdateController controller(String platform, {List<String>? installed}) =>
        UpdateController(
          directory: Directory(p.join(dir.path, 'maj')),
          currentVersion: '0.1.0',
          api: gh.base,
          platform: platform,
          installerOverride: (path) async => installed?.add(path),
        );

    test(
      'Windows : la plus récente est trouvée, téléchargée et vérifiée',
      () async {
        gh.release('v0.1.0-test', {
          'taches-memos-0.1.0-windows-installation.exe': exe,
        });
        gh.release('v0.3.0-test', {
          'taches-memos-0.3.0-windows-installation.exe': exe,
          'taches-memos-android.apk': apk,
        });
        gh.release('v0.2.0', {
          'taches-memos-0.2.0-windows-installation.exe': exe,
        });
        gh.release('v0.9.0', {
          'taches-memos-0.9.0-windows-installation.exe': exe,
        }, draft: true);
        final installed = <String>[];
        final c = controller('windows', installed: installed);
        await c.check();
        expect(c.update?.version, '0.3.0');
        expect(
          c.update?.assetName,
          'taches-memos-0.3.0-windows-installation.exe',
        );
        expect(c.update?.sha256, sha256.convert(exe).toString());
        // Windows : téléchargement automatique.
        expect(c.status, UpdateStatus.ready);
        final file = File(
          p.join(
            dir.path,
            'maj',
            'taches-memos-0.3.0-windows-installation.exe',
          ),
        );
        expect(await file.readAsBytes(), exe);
        await c.install();
        expect(installed, [file.path]);
        c.dispose();
      },
    );

    test('échec de recherche : la cause est notée dans le journal', () async {
      final j = await UsageJournal.open(
        Directory('${dir.path}/journal'),
        version: '0.2.7',
      );
      final c = UpdateController(
        directory: Directory(p.join(dir.path, 'maj')),
        currentVersion: '0.1.0',
        // Port fermé : connexion refusée.
        api: Uri.parse('http://127.0.0.1:1'),
        platform: 'android',
      );
      await c.check();
      expect(c.status, UpdateStatus.idle);
      await j.flush();
      final ligne = j.file
          .readAsLinesSync()
          .map((l) => jsonDecode(l) as Map<String, dynamic>)
          .singleWhere((l) => l['e'] == 'maj');
      expect(ligne['resultat'], 'echec');
      expect(ligne['erreur'], isNotEmpty);
      expect(ligne['detail'], isNotEmpty);
      c.dispose();
      await UsageJournal.closeCurrent();
    });

    test(
      'dépôt privé (404) : pas une erreur, nouvel essai le lendemain',
      () async {
        gh.releasesStatus = HttpStatus.notFound;
        final j = await UsageJournal.open(
          Directory('${dir.path}/journal'),
          version: '0.2.9',
        );
        var now = DateTime(2026, 12, 12, 22);
        final c = UpdateController(
          directory: Directory(p.join(dir.path, 'maj')),
          currentVersion: '0.1.0',
          api: gh.base,
          platform: 'android',
          clock: () => now,
        );
        int checks() => gh.requests
            .where((r) => r == '/repos/$updateRepository/releases')
            .length;
        await c.check();
        expect(c.unavailable, isTrue);
        expect(c.status, UpdateStatus.idle);
        expect(c.error, 'mises à jour non publiées');
        // Une heure plus tard : pas de nouvel essai.
        now = now.add(const Duration(hours: 2));
        await c.checkIfDue();
        expect(checks(), 1);
        // Le lendemain : nouvel essai ; le dépôt est redevenu public.
        gh.releasesStatus = HttpStatus.ok;
        now = now.add(const Duration(hours: 23));
        await c.checkIfDue();
        expect(checks(), 2);
        expect(c.unavailable, isFalse);
        expect(c.status, UpdateStatus.upToDate);
        await j.flush();
        final maj = j.file
            .readAsLinesSync()
            .map((l) => jsonDecode(l) as Map<String, dynamic>)
            .where((l) => l['e'] == 'maj')
            .toList();
        expect(maj.first['resultat'], 'indisponible');
        expect(maj.first['code'], 404);
        c.dispose();
        await UsageJournal.closeCurrent();
      },
    );

    test('Android : rien n\'est téléchargé avant « Mettre à jour »', () async {
      gh.release('v0.2.0', {
        'taches-memos-0.2.0-windows-installation.exe': exe,
        'taches-memos-android.apk': apk,
      });
      final installed = <String>[];
      final c = controller('android', installed: installed);
      await c.check();
      expect(c.status, UpdateStatus.available);
      expect(c.update?.assetName, 'taches-memos-android.apk');
      expect(gh.requests.where((r) => r.contains('.apk')), isEmpty);
      await c.install();
      expect(c.status, UpdateStatus.installing);
      expect(installed.single, endsWith('taches-memos-android.apk'));
      expect(await File(installed.single).readAsBytes(), apk);
      c.dispose();
    });

    test('Android : recherche quand l\'appli est affichée, au plus une fois par heure', () async {
      gh.release('v0.1.0-test', {'taches-memos-android.apk': apk});
      var now = DateTime(2026, 12, 11, 16);
      final c = UpdateController(
        directory: Directory(p.join(dir.path, 'maj')),
        currentVersion: '0.1.0',
        api: gh.base,
        platform: 'android',
        clock: () => now,
      );
      int checks() => gh.requests
          .where((r) => r == '/repos/$updateRepository/releases')
          .length;
      Future<void> settle() =>
          Future<void>.delayed(const Duration(milliseconds: 300));
      // Avant le délai de lancement, revenir au premier plan ne cherche
      // pas encore.
      c.setVisible(true);
      await settle();
      expect(checks(), 0);
      // Lancement : première recherche.
      c.start(delay: Duration.zero);
      await settle();
      expect(checks(), 1);
      // Retour au premier plan 10 min plus tard : rien.
      now = now.add(const Duration(minutes: 10));
      c.setVisible(false);
      c.setVisible(true);
      await settle();
      expect(checks(), 1);
      // Appli en arrière-plan depuis 2 h : rien tant qu'elle n'est pas
      // affichée (minuterie de fond comprise).
      c.setVisible(false);
      now = now.add(const Duration(hours: 2));
      await c.checkIfDue();
      expect(checks(), 1);
      // De nouveau affichée, plus d'une heure après : nouvelle recherche.
      c.setVisible(true);
      await settle();
      expect(checks(), 2);
      // Toujours affichée : la minuterie ne cherche qu'une heure après.
      now = now.add(const Duration(minutes: 59));
      await c.checkIfDue();
      expect(checks(), 2);
      now = now.add(const Duration(minutes: 2));
      await c.checkIfDue();
      expect(checks(), 3);
      expect(c.status, UpdateStatus.upToDate);
      c.dispose();
    });

    test('Windows : pas de limite liée à l\'affichage', () async {
      final c = controller('windows');
      expect(c.checksWhenVisible, isFalse);
      final android = controller('android');
      expect(android.checksWhenVisible, isTrue);
      c.dispose();
      android.dispose();
    });

    test('déjà à jour', () async {
      gh.release('v0.1.0-test', {
        'taches-memos-0.1.0-windows-installation.exe': exe,
      });
      final c = controller('windows');
      await c.check();
      expect(c.status, UpdateStatus.upToDate);
      expect(c.update, isNull);
      c.dispose();
    });

    test('publication sans fichier pour cette plateforme : ignorée', () async {
      gh.release('v0.2.0', {'taches-memos-android.apk': apk});
      final c = controller('windows');
      await c.check();
      expect(c.status, UpdateStatus.upToDate);
      c.dispose();
    });

    test('empreinte différente : fichier supprimé, échec signalé', () async {
      gh.release(
        'v0.2.0',
        {'taches-memos-0.2.0-windows-installation.exe': exe},
        wrongSums: {'taches-memos-0.2.0-windows-installation.exe': '0' * 64},
      );
      final installed = <String>[];
      final c = controller('windows', installed: installed);
      await c.check();
      expect(c.status, UpdateStatus.failed);
      expect(c.error, contains('empreinte'));
      expect(
        File('${dir.path}/maj/taches-memos-0.2.0-windows-installation.exe')
            .existsSync(),
        isFalse,
      );
      await c.install();
      expect(installed, isEmpty);
      c.dispose();
    });

    test('GitHub injoignable : pas d\'erreur bloquante', () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final api = Uri.parse('http://127.0.0.1:${closed.port}');
      await closed.close(force: true);
      final c = UpdateController(
        directory: Directory(p.join(dir.path, 'maj')),
        currentVersion: '0.1.0',
        api: api,
        platform: 'windows',
      );
      await c.check();
      expect(c.status, UpdateStatus.idle);
      expect(c.error, isNotNull);
      c.dispose();
    });

    test('anciens fichiers téléchargés supprimés', () async {
      final old = File(
        '${dir.path}/maj/taches-memos-0.0.9-windows-installation.exe',
      );
      await old.create(recursive: true);
      gh.release('v0.2.0', {
        'taches-memos-0.2.0-windows-installation.exe': exe,
      });
      final c = controller('windows');
      await c.check();
      expect(c.status, UpdateStatus.ready);
      expect(old.existsSync(), isFalse);
      c.dispose();
    });

    test('Linux ou autre : aucune recherche', () async {
      final c = controller('linux');
      await c.check();
      expect(c.status, UpdateStatus.idle);
      expect(gh.requests, isEmpty);
      c.dispose();
    });
  });
}
