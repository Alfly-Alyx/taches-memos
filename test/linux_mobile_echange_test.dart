// Échange entre cette appli et l'appli Linux mobile (linux-mobile/, Qt),
// dans les deux sens, par le même dossier distant.
//
// Ignoré si LINUX_MOBILE_OUTIL (chemin de `outil-synchro`, compilé par
// linux-mobile/CMakeLists.txt) n'est pas défini. Avec les variables
// SFTP_TEST_HOST, _PORT, _USER et _PASSWORD, l'échange passe aussi par un
// vrai serveur SFTP.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/local_folder_backend.dart';
import 'package:taches_memos/storage/sftp_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/storage/subfolder_backend.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/space.dart';
import 'package:taches_memos/sync/sync_engine.dart';

final env = Platform.environment;
final outil = env['LINUX_MOBILE_OUTIL'];

/// L'appli Linux mobile : une commande, puis une synchronisation.
class Mobile {
  Mobile(this.dossier, Map<String, Object?> compte) {
    File('$dossier/compte.json').writeAsStringSync(jsonEncode(compte));
  }
  final String dossier;

  Future<Map<String, dynamic>> call([List<String> commande = const []]) async {
    final r = await Process.run(
      outil!,
      ['$dossier/compte.json', '$dossier/mobile.db', ...commande],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    expect(r.exitCode, 0, reason: '${r.stderr}');
    final j = jsonDecode(r.stdout as String) as Map<String, dynamic>;
    expect(j['illisibles'], 0);
    return j;
  }

  static Map<String, dynamic> element(Map<String, dynamic> r, String titre) =>
      (r['elements'] as List).cast<Map<String, dynamic>>().singleWhere(
        (e) => e['title'] == titre,
      );
}

Future<void> echange(
  StorageBackend backend,
  String acces,
  Mobile mobile,
) async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(
    databaseFactoryFfiNoIsolate,
    inMemoryDatabasePath,
    singleInstance: false,
  );
  final state = AppState(db);
  await state.load();

  // L'espace est créé par l'appli Linux mobile, ouvert par celle-ci.
  var r = await mobile(['ajouter', 'Élément « Qt » 🌱']);
  expect(r['cree'], isTrue);
  final espace = await openOrCreateSpace(backend, acces);
  expect(espace.created, isFalse);
  final moteur = SyncEngine(
    backend: backend,
    db: db,
    cipher: espace.cipher,
    deviceId: state.deviceId,
  );
  Future<void> synchro() async {
    final b = await moteur.run();
    expect(b.unreadable, isEmpty);
    expect(b.needsUpdate, isFalse);
    await state.reload();
  }

  // Tâches faites comprises.
  Item item(String titre) =>
      state.everyItem.singleWhere((i) => i.title == titre);

  await synchro();
  final a = item('Élément « Qt » 🌱');
  expect(a.isTask, isTrue);

  // D'ici vers Linux mobile : tous les champs.
  final maison = await state.createList('Maison');
  final pain = await state.addItem(ItemKind.task, 'Pain');
  final code = await state.addItem(ItemKind.memo, 'Code', body: 'é\n4821');
  await state.updateItem(pain, (i) {
    i.dueDate = '2027-01-15';
    i.importance = Importance.high;
    i.estimateMinutes = 45;
    i.steps = [TaskStep(id: 'e1', title: 'Sac', done: true)];
    i.reminders = const ReminderPlan(rules: [ReminderRule(1)]);
  });
  await state.link(pain, code);
  expect(await state.addDependency(a, pain), isTrue);
  await synchro();
  r = await mobile();
  final p = Mobile.element(r, 'Pain');
  expect(p['due_date'], '2027-01-15');
  expect(p['importance'], Importance.high.value);
  expect(p['estimate_minutes'], 45);
  expect(p['list_id'], maison.id);
  expect(p['liens'], 1);
  expect(jsonDecode(p['steps'] as String)[0]['t'], 'Sac');
  expect(Mobile.element(r, 'Code')['body'], 'é\n4821');

  // Modifications des deux côtés sans se voir : aucune n'est perdue.
  await mobile(['note', 'Pain', 'Complet']);
  await state.updateItem(item('Pain'), (i) => i.title = 'Pain complet');
  await synchro();
  await mobile();
  await mobile(['etape', 'Pain complet', 'Monnaie']);
  await mobile(['echeance', 'Pain complet', '2027-02-01']);
  await mobile(['faite', 'Élément « Qt » 🌱']);
  await synchro();
  final fin = item('Pain complet');
  expect(fin.body, 'Complet');
  expect(fin.dueDate, '2027-02-01');
  expect(fin.importance, Importance.high);
  expect([for (final s in fin.steps) s.title], ['Sac', 'Monnaie']);
  expect(fin.steps.first.done, isTrue);
  // Les rappels, inconnus de l'écran Linux mobile, sont conservés.
  expect(fin.reminders?.rules.length, 1);
  expect(item('Élément « Qt » 🌱').done, isTrue);
  expect(state.linkedItems(fin).map((i) => i.title), ['Code']);

  // Suppressions, dans les deux sens.
  await mobile(['supprimer', 'Code']);
  await synchro();
  expect([
    for (final i in state.everyItem.where((i) => !i.deleted)) i.title,
  ], isNot(contains('Code')));
  await state.deleteItem(item('Pain complet'));
  await synchro();
  r = await mobile();
  expect(
    [for (final e in r['elements'] as List) e['title']],
    ['Élément « Qt » 🌱'],
  );
}

void main() {
  final skip = outil == null ? 'LINUX_MOBILE_OUTIL non défini' : null;
  late Directory d;
  setUp(() => d = Directory.systemTemp.createTempSync('tm-echange'));
  tearDown(() => d.deleteSync(recursive: true));

  test('échange par un dossier', skip: skip, () async {
    final distant = Directory('${d.path}/distant')..createSync();
    await echange(
      SubfolderBackend(
        LocalFolderBackend(distant.path),
        pseudoSpaceFolder('Léa B.'),
      ),
      accessSecret(
        AccountConfig(type: ConnectorType.localFolder),
        const AccountSecrets(),
      ),
      Mobile(d.path, {'type': 3, 'adresse': distant.path, 'pseudo': 'Léa B.'}),
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  test(
    'échange par un serveur SFTP',
    skip: skip ?? (env['SFTP_TEST_HOST'] == null ? 'pas de serveur' : null),
    () async {
      final config = AccountConfig(
        type: ConnectorType.sftp,
        host: env['SFTP_TEST_HOST']!,
        port: int.parse(env['SFTP_TEST_PORT'] ?? '22'),
        username: env['SFTP_TEST_USER']!,
        pseudo: 'essai-${DateTime.now().millisecondsSinceEpoch}',
      );
      final secrets = AccountSecrets(password: env['SFTP_TEST_PASSWORD']);
      final sftp = SftpBackend(
        SftpSettings(
          host: config.host,
          port: config.port,
          username: config.username,
          remoteDir: config.remoteDir,
          password: secrets.password,
        ),
      );
      addTearDown(sftp.close);
      await echange(
        SubfolderBackend(sftp, pseudoSpaceFolder(config.pseudo)),
        accessSecret(config, secrets),
        Mobile(d.path, {
          'type': 0,
          'hote': config.host,
          'port': config.port,
          'identifiant': config.username,
          'pseudo': config.pseudo,
          'motDePasse': secrets.password,
        }),
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
