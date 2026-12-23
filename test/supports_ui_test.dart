import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/services/task_service.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/supports.dart';
import 'package:taches_memos/ui/app.dart';

import 'fake_task_service.dart';
import 'helpers.dart';

void main() {
  /// Opération réelle (base, réseau simulé) puis affichage.
  Future<void> real(WidgetTester t, Future<void> Function() f) async {
    await t.runAsync(f);
    await t.pumpAndSettle();
  }

  /// Laisse finir ce qu'un appui a lancé.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 40; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    await t.pumpAndSettle();
  }

  for (final (name, size) in [
    ('PC', const Size(1400, 1300)),
    ('téléphone', const Size(412, 1500)),
  ]) {
    testWidgets('$name : ajouter un service, choisir le support, cloner', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await initializeDateFormatting('fr_FR');
      final phone = size.width < 840;
      final space = MemorySpace();
      addTearDown(space.delete);
      final todoist = FakeAccount()..add('Depuis Todoist');
      final (state, sync) = (await tester.runAsync(newApp))!;
      sync.supports.serviceBuilder = (_, _, _) => FakeTaskService(todoist);
      await tester.runAsync(() async {
        await state.addItem(ItemKind.task, 'Déjà là');
        await sync.connect(
          AccountConfig(
            type: ConnectorType.localFolder,
            localDir: space.path,
            pseudo: 'Léa',
          ),
          const AccountSecrets(),
        );
      });
      await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
      await tester.pumpAndSettle();
      // Un seul support : rien de plus à l'écran.
      expect(find.byKey(const ValueKey('add-support-choice')), findsNothing);

      Future<void> openAccount() async {
        if (phone) {
          await tester.tap(find.byTooltip('Ouvrir le menu de navigation'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Paramètres'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Compte et synchronisation'));
        await tester.pumpAndSettle();
      }

      Future<void> back() async {
        while (find.byType(BackButton).evaluate().isNotEmpty) {
          await tester.tap(find.byType(BackButton).last);
          await tester.pumpAndSettle();
        }
        if (phone && find.byType(Drawer).evaluate().isNotEmpty) {
          await tester.tapAt(Offset(size.width - 5, 700));
          await tester.pumpAndSettle();
        }
      }

      await openAccount();
      await tester.tap(find.byKey(const ValueKey('add-support')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('support-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todoist (test)').last, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pseudo')), findsNothing);
      expect(find.textContaining('Le service peut lire'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('password')), 'jeton');
      await tester.tap(find.text('Connecter'));
      await settle(tester);
      expect(find.text('Ajouter un support'), findsOneWidget); // revenu
      expect(find.byKey(const ValueKey('sync-mode')), findsOneWidget);
      expect(find.textContaining('Tâches lisibles'), findsOneWidget);
      // Combiné par défaut : rien n'est envoyé au service.
      expect(todoist.titles, ['Depuis Todoist']);

      await back();
      expect(find.text('Depuis Todoist'), findsOneWidget);
      expect(find.text('Déjà là'), findsOneWidget);

      // Choix du support au bout du champ, puis ajout.
      await tester.tap(find.byKey(const ValueKey('add-support-choice')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todoist').last, warnIfMissed: false);
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('add-task')), 'Neuve');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      await real(tester, sync.syncNow);
      expect(todoist.titles, ['Depuis Todoist', 'Neuve']);

      // Déplacer « Déjà là » depuis sa fiche.
      await tester.tap(find.text('Déjà là'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('detail-support')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Todoist').last, warnIfMissed: false);
      await settle(tester);
      await real(tester, sync.syncNow);
      expect(todoist.titles, ['Depuis Todoist', 'Déjà là', 'Neuve']);
      if (phone) await back();

      // Mode cloné, après confirmation.
      await tester.runAsync(() async {
        await sync.setDefaultSupport(null);
        await state.addItem(ItemKind.task, 'Principale');
        await sync.syncNow();
      });
      expect(todoist.titles, isNot(contains('Principale')));
      await openAccount();
      await tester.tap(find.text('Cloné'));
      await tester.pumpAndSettle();
      expect(sync.supports.mode, SyncMode.combined);
      await tester.tap(find.byKey(const ValueKey('clone-confirm')));
      await settle(tester);
      expect(sync.supports.mode, SyncMode.cloned);
      expect(todoist.titles, contains('Principale'));
      await back();
      expect(find.byKey(const ValueKey('add-support-choice')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }

  test('stockage principal déconnecté en mode combiné : le service restant '
      'ne reçoit pas toutes les tâches', () async {
    final space = MemorySpace();
    addTearDown(space.delete);
    final account = FakeAccount();
    final (state, sync) = await newApp();
    sync.supports.serviceBuilder = (_, _, _) => FakeTaskService(account);
    await state.addItem(ItemKind.task, 'Privée');
    await sync.connect(
      AccountConfig(
        type: ConnectorType.localFolder,
        localDir: space.path,
        pseudo: 'Léa',
      ),
      const AccountSecrets(),
    );
    await sync.addService(ServiceType.todoist, 'x');
    await sync.disconnect();
    await sync.syncNow();
    expect(account.titles, isEmpty);
    expect(sync.supports.choosable, isTrue);
    // Demandé explicitement : toutes y vont.
    await sync.setAloneChosen(false);
    expect(account.titles, ['Privée']);
  });

  test('nouvel accès : même compte accepté, autre compte refusé', () async {
    var account = FakeAccount()..add('A');
    final (_, sync) = await newApp();
    sync.supports.serviceBuilder = (_, _, _) => FakeTaskService(account);
    await sync.addService(ServiceType.todoist, 'x');
    final s = sync.supports.supports.single;
    await sync.updateSupportSecrets(s, const AccountSecrets(password: 'y'));
    expect(s.lastError, isNull);
    expect(s.service, isNotNull);
    account = FakeAccount();
    await expectLater(
      sync.updateSupportSecrets(s, const AccountSecrets(password: 'z')),
      throwsA(anything),
    );
    expect(s.service, isNotNull);
  });

  test('retour à la 0.3.8 puis remise à niveau : la base se rouvre', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('base');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/a.db';
    var db = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    var state = AppState(db);
    await state.load();
    final item = await state.addItem(ItemKind.task, 'Gardée');
    await state.setRef('todoist:x', item.id, RefState.live, remoteId: '1');
    await db.close();
    // La 0.3.8 rouvre la base : elle remet son numéro de schéma et laisse
    // les tables qu'elle ne connaît pas.
    final raw = await databaseFactoryFfiNoIsolate.openDatabase(path);
    await raw.setVersion(6);
    await raw.close();

    db = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    state = AppState(db);
    await state.load();
    expect(state.supportsOf(item.id), ['todoist:x']);
    await db.close();
  });

  test('base de la 0.3.8 (schéma 6) : ouverte et complétée', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('base');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/a.db';
    var db = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    var state = AppState(db);
    await state.load();
    await state.addItem(ItemKind.task, 'Gardée');
    await db.close();
    // Remise au schéma précédent, qui n'avait pas ces tables.
    final raw = await databaseFactoryFfiNoIsolate.openDatabase(path);
    for (final t in ['refs', 'remote_state', 'sent_rows']) {
      await raw.execute('DROP TABLE $t');
    }
    await raw.setVersion(6);
    await raw.close();

    db = await AppDatabase.open(databaseFactoryFfiNoIsolate, path);
    state = AppState(db);
    await state.load();
    final item = state.everyItem.single;
    expect(item.title, 'Gardée');
    await state.setRef('todoist:x', item.id, RefState.claim);
    expect(state.supportsOf(item.id), ['todoist:x']);
    await db.close();
  });
}
