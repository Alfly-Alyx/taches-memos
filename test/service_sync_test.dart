import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/services/task_service.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/supports.dart';
import 'package:taches_memos/sync/sync_controller.dart';

import 'helpers.dart';
import 'fake_task_service.dart';

/// Appareil relié à un ou plusieurs services simulés.
Future<(AppState, SyncController)> device(
  Map<ServiceType, FakeAccount> on,
) async {
  final (state, sync) = await newApp();
  sync.supports.serviceBuilder = (c, secret, _) =>
      FakeTaskService(on[c.service]!);
  for (final t in on.keys) {
    await sync.addService(t, 'jeton');
  }
  return (state, sync);
}

Item only(AppState s) =>
    s.everyItem.where((i) => !i.deleted && i.isTask).single;
List<String> titles(AppState s) => [
  for (final i in s.everyItem)
    if (!i.deleted) i.title,
]..sort();

void main() {
  const todoist = ServiceType.todoist;
  const vikunja = ServiceType.vikunja;

  test(
    'un seul service : les tâches vont et viennent, champ par champ',
    () async {
      final a = FakeAccount();
      a.add('Déjà là', list: 'Courses', due: '2027-01-05');
      final (state, sync) = await device({todoist: a});
      expect(titles(state), ['Déjà là']);
      expect(state.lists.single.name, 'Courses');

      final item = await state.addItem(ItemKind.task, 'Nouvelle');
      await state.addStep(item, 'Une étape');
      await sync.syncNow();
      final r = a.byTitle('Nouvelle');
      expect(r.steps.single.title, 'Une étape');

      // Deux champs différents changés chacun d'un côté.
      a.edit('Nouvelle', (d) => d.copyWith(due: () => '2027-02-01'));
      await state.updateItem(item, (i) => i.importance = Importance.high);
      await sync.syncNow();
      expect(item.dueDate, '2027-02-01');
      expect(item.importance, Importance.high);
      expect(a.byTitle('Nouvelle').importance, Importance.high);
      expect(a.byTitle('Nouvelle').due, '2027-02-01');

      // Cochée dans l'appli, étape cochée sur le service.
      await state.toggleDone(item);
      a.edit(
        'Nouvelle',
        (d) => d.copyWith(steps: [d.steps.single.copyWith(done: true)]),
      );
      await sync.syncNow();
      expect(a.byTitle('Nouvelle').done, isTrue);
      expect(item.steps.single.done, isTrue);

      // Rien de neuf : rien n'est envoyé.
      final n = a.writes;
      await sync.syncNow();
      expect(a.writes, n);
    },
  );

  test('suppressions dans les deux sens, et annulation', () async {
    final a = FakeAccount()
      ..add('Un')
      ..add('Deux');
    final (state, sync) = await device({todoist: a});
    a.remove('Un');
    await sync.syncNow();
    expect(titles(state), ['Deux']);

    final batch = await state.deleteItem(only(state));
    await sync.syncNow();
    expect(a.tasks, isEmpty);
    await state.undoDelete(batch);
    await sync.syncNow();
    expect(a.byTitle('Deux').done, isFalse);
    await sync.syncNow();
    expect(titles(state), ['Deux']);
    expect(a.tasks, hasLength(1));
  });

  test(
    'un compte vidé d\'un coup ne vide pas l\'appli sans confirmation',
    () async {
      final a = FakeAccount();
      for (var i = 0; i < 15; i++) {
        a.add('Tâche $i');
      }
      final (state, sync) = await device({todoist: a});
      a.tasks.clear();
      await sync.syncNow();
      expect(titles(state), hasLength(15));
      final s = sync.supports.supports.single;
      expect(s.heldDeletions, 15);
      expect(sync.status, SyncStatus.error);
      await sync.confirmDeletions(s);
      expect(titles(state), isEmpty);
      expect(sync.status, SyncStatus.idle);
    },
  );

  test(
    'mode cloné : les tâches de chaque support arrivent dans l\'autre',
    () async {
      final a = FakeAccount()
        ..add('De Todoist')
        ..add('Commune', due: '2027-01-01');
      final b = FakeAccount()
        ..add('De Vikunja')
        ..add('Commune');
      final (state, sync) = await newApp();
      sync.supports.serviceBuilder = (c, _, _) =>
          FakeTaskService(c.service == todoist ? a : b);
      await sync.addService(todoist, 'x');
      await sync.supports.setMode(SyncMode.cloned);
      await sync.addService(vikunja, 'x');
      await sync.syncNow();
      const all = ['Commune', 'De Todoist', 'De Vikunja'];
      expect(titles(state), all);
      expect(a.titles, all);
      expect(b.titles, all);
      // Même titre des deux côtés : une seule tâche, complétée.
      expect(b.byTitle('Commune').due, '2027-01-01');

      await state.addItem(ItemKind.task, 'Neuve');
      await sync.syncNow();
      expect(a.titles, contains('Neuve'));
      expect(b.titles, contains('Neuve'));

      // Cochée puis supprimée sur l'un : pareil sur l'autre.
      a.edit('Neuve', (d) => d.copyWith(done: true));
      await sync.syncNow();
      expect(b.byTitle('Neuve').done, isTrue);
      b.remove('De Todoist');
      await sync.syncNow();
      await sync.syncNow();
      expect(a.titles, isNot(contains('De Todoist')));
    },
  );

  test(
    'mode combiné : une liste commune, chaque tâche dans son support',
    () async {
      final a = FakeAccount()..add('De Todoist');
      final b = FakeAccount()..add('De Vikunja');
      final (state, sync) = await device({todoist: a, vikunja: b});
      expect(titles(state), ['De Todoist', 'De Vikunja']);
      expect(a.titles, ['De Todoist']);
      expect(b.titles, ['De Vikunja']);

      final kv = sync.supports.supports[1].key;
      await sync.setDefaultSupport(kv);
      final item = await state.addItem(ItemKind.task, 'Au choix');
      await sync.syncNow();
      expect(a.titles, ['De Todoist']);
      expect(b.titles, contains('Au choix'));

      // Déplacée vers l'autre support.
      await sync.supports.move(item, sync.supports.supports[0].key);
      await sync.syncNow();
      expect(a.titles, contains('Au choix'));
      expect(b.titles, isNot(contains('Au choix')));
      await sync.syncNow();
      expect(titles(state), ['Au choix', 'De Todoist', 'De Vikunja']);
    },
  );

  test('un support en panne n\'empêche pas l\'autre', () async {
    final a = FakeAccount(), b = FakeAccount();
    final (state, sync) = await device({todoist: a, vikunja: b});
    await sync.setSyncMode(SyncMode.cloned);
    a.down = true;
    await state.addItem(ItemKind.task, 'Passe');
    await sync.syncNow();
    expect(b.titles, ['Passe']);
    expect(sync.status, SyncStatus.error);
    expect(sync.lastError, contains('Todoist'));
    a.down = false;
    await sync.syncNow();
    expect(a.titles, ['Passe']);
    expect(sync.status, SyncStatus.idle);
  });

  group('deux appareils, un stockage commun et le même service', () {
    late MemorySpace space;
    late FakeAccount account;
    setUp(() {
      space = MemorySpace();
      account = FakeAccount();
    });

    Future<(AppState, SyncController)> linked() async {
      final (state, sync) = await newApp();
      sync.supports.serviceBuilder = (_, _, _) => FakeTaskService(account);
      await sync.connect(
        AccountConfig(
          type: ConnectorType.localFolder,
          localDir: space.path,
          pseudo: 'Léa',
        ),
        const AccountSecrets(),
      );
      await sync.supports.setMode(SyncMode.cloned);
      await sync.addService(todoist, 'x');
      return (state, sync);
    }

    tearDown(() => space.delete());

    test('aucun doublon, quel que soit l\'ordre', () async {
      account.add('Du service');
      final (s1, c1) = await linked();
      await s1.addItem(ItemKind.task, 'Créée avant');
      final (s2, c2) = await linked();
      // Chacun ajoute une tâche avant de voir l'autre.
      await s1.addItem(ItemKind.task, 'Du premier');
      await s2.addItem(ItemKind.task, 'Du second');
      for (var i = 0; i < 3; i++) {
        await c1.syncNow();
        await c2.syncNow();
      }
      const all = ['Créée avant', 'Du premier', 'Du second', 'Du service'];
      expect(titles(s1), all);
      expect(titles(s2), all);
      expect(account.titles, all);
    });

    test('un troisième appareil sans le service : ses tâches y arrivent une '
        'seule fois', () async {
      final (s1, c1) = await linked();
      final (s2, c2) = await linked();
      final (s3, c3) = await newApp();
      await c3.connect(
        AccountConfig(
          type: ConnectorType.localFolder,
          localDir: space.path,
          pseudo: 'Léa',
        ),
        const AccountSecrets(),
      );
      await s3.addItem(ItemKind.task, 'Du troisième');
      await c3.syncNow();
      for (var i = 0; i < 3; i++) {
        await c1.syncNow();
        await c2.syncNow();
      }
      expect(account.titles, ['Du troisième']);
      account.edit('Du troisième', (d) => d.copyWith(done: true));
      await c2.syncNow();
      await c3.syncNow();
      expect(only(s3).done, isTrue);
      await s3.deleteItem(only(s3));
      await c3.syncNow();
      await c1.syncNow();
      await c2.syncNow();
      expect(account.tasks, isEmpty);
      expect(titles(s1), isEmpty);
      expect(titles(s2), isEmpty);
    });
  });

  group('stockage supplémentaire', () {
    late MemorySpace main, extra;
    setUp(() {
      main = MemorySpace();
      extra = MemorySpace();
    });
    tearDown(() {
      main.delete();
      extra.delete();
    });
    AccountConfig folder(MemorySpace s) => AccountConfig(
      type: ConnectorType.localFolder,
      localDir: s.path,
      pseudo: 'Léa',
    );

    Future<(AppState, SyncController)> two(SyncMode mode) async {
      final (state, sync) = await newApp();
      await sync.addStorage(folder(main), const AccountSecrets());
      await sync.supports.setMode(mode);
      await sync.addStorage(folder(extra), const AccountSecrets());
      return (state, sync);
    }

    Future<(AppState, SyncController)> alone(MemorySpace s) async {
      final (state, sync) = await newApp();
      await sync.connect(folder(s), const AccountSecrets());
      return (state, sync);
    }

    test('cloné : chaque stockage a tout, dans les deux sens', () async {
      final (sa, ca) = await two(SyncMode.cloned);
      await sa.addItem(ItemKind.task, 'De A');
      await ca.syncNow();
      final (sm, cm) = await alone(main);
      final (se, ce) = await alone(extra);
      expect(titles(sm), ['De A']);
      expect(titles(se), ['De A']);
      await se.updateItem(only(se), (i) => i.dueDate = '2027-03-01');
      await se.addItem(ItemKind.memo, 'Mémo de E');
      await ce.syncNow();
      await ca.syncNow();
      await cm.syncNow();
      expect(only(sm).dueDate, '2027-03-01');
      expect(titles(sm), ['De A', 'Mémo de E']);
      expect(ca.lastReport!.sent, isNot(0));
      await ca.syncNow();
      expect(ca.lastReport!.sent, 0);
    });

    test('combiné : le stockage choisi seulement ; déplacer', () async {
      final (se0, ce0) = await alone(extra);
      await se0.addItem(ItemKind.task, 'De E');
      await ce0.syncNow();
      final (sa, ca) = await two(SyncMode.combined);
      expect(titles(sa), ['De E']);
      await sa.addItem(ItemKind.task, 'Du principal');
      final key = ca.supports.supports.single.key;
      await ca.setDefaultSupport(key);
      final item = await sa.addItem(ItemKind.task, 'Pour E');
      await ca.syncNow();
      await ce0.syncNow();
      expect(titles(se0), ['De E', 'Pour E']);
      await ca.supports.move(item, null);
      await ca.syncNow();
      await ce0.syncNow();
      expect(titles(se0), ['De E']);
      expect(titles(sa), ['De E', 'Du principal', 'Pour E']);
      // Le retrait dans E n'a pas supprimé la copie restée dans l'appli.
      await ca.syncNow();
      expect(titles(sa), ['De E', 'Du principal', 'Pour E']);
    });
  });

  test('déconnecter un service garde les tâches des deux côtés', () async {
    final a = FakeAccount()..add('Reste');
    final (state, sync) = await device({todoist: a});
    await sync.removeSupport(sync.supports.supports.single);
    expect(sync.status, SyncStatus.notConfigured);
    expect(titles(state), ['Reste']);
    expect(a.titles, ['Reste']);
    // Reconnecté : pas de doublon.
    await sync.addService(todoist, 'x');
    await sync.syncNow();
    expect(titles(state), ['Reste']);
    expect(a.titles, ['Reste']);
    expect(
      () => sync.addService(todoist, 'x'),
      throwsA(isA<StorageException>()),
    );
  });
}
