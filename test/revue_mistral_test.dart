import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/sync_controller.dart';
import 'package:taches_memos/sync/sync_engine.dart';
import 'package:taches_memos/ui/app.dart';
import 'package:taches_memos/ui/item_detail.dart';

import 'helpers.dart';
import 'sync_test.dart' show Device;

/// Serveur de test dont certaines lectures échouent.
class FlakyBackend extends MemoryBackend {
  /// Chemins lus comme absents (null, comme un FTPS qui répond 450).
  final Set<String> readsNull = {};

  /// Chemins dont la prochaine lecture échoue (erreur d'accès au serveur).
  final Set<String> failOnce = {};

  @override
  Future<Uint8List?> read(String path) async {
    if (failOnce.remove(path)) throw StorageException('coupure');
    if (readsNull.contains(path)) return null;
    return super.read(path);
  }
}

/// Défauts relevés à la relecture du code avec Mistral (17/12/2026).
void main() {
  group('1. fiche ouverte', () {
    Future<(AppState, Item)> openDetail(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await initializeDateFormatting('fr_FR');
      final (state, sync) = (await tester.runAsync(newApp))!;
      final t = (await tester.runAsync(
        () => state.addItem(ItemKind.task, 'Ancien titre', body: 'Note A'),
      ))!;
      await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ancien titre'));
      await tester.pumpAndSettle();
      expect(find.byType(ItemDetail), findsOneWidget);
      return (state, t);
    }

    Future<void> close(WidgetTester tester) async {
      Navigator.of(tester.element(find.byType(ItemDetail))).pop();
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }

    testWidgets('un titre changé ailleurs (Reformuler, synchro) n\'est pas '
        'écrasé à la fermeture', (tester) async {
      final (state, t) = await openDetail(tester);
      await tester.runAsync(
        () => state.updateItem(t, (i) {
          i.title = 'Titre reformulé';
          i.body = 'Note B';
        }, origine: 'ia_acceptee'),
      );
      await tester.pumpAndSettle();
      // Le champ affiche le nouveau texte.
      expect(find.text('Titre reformulé'), findsWidgets);
      await close(tester);
      expect(state.itemById(t.id)!.title, 'Titre reformulé');
      expect(state.itemById(t.id)!.body, 'Note B');
    });

    testWidgets('saisie en cours : le texte tapé est gardé, l\'autre version '
        'reste récupérable', (tester) async {
      final (state, t) = await openDetail(tester);
      final titleField = find.byType(TextField).first;
      await tester.enterText(titleField, 'Titre tapé');
      // Modification reçue avant l'enregistrement de la saisie.
      await tester.runAsync(
        () => state.updateItem(t, (i) => i.title = 'Titre reçu'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Titre tapé'), findsOneWidget);
      expect(find.textContaining('modifié ailleurs'), findsOneWidget);
      await tester.tap(find.text('Autre version'));
      await tester.pumpAndSettle();
      await close(tester);
      expect(state.itemById(t.id)!.title, 'Titre reçu');
    });

    testWidgets('seul le champ modifié est enregistré', (tester) async {
      final (state, t) = await openDetail(tester);
      // La note change ailleurs, puis on tape un titre.
      await tester.runAsync(
        () => state.updateItem(t, (i) => i.body = 'Note reçue'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Titre tapé');
      await tester.pump(const Duration(milliseconds: 500));
      await close(tester);
      expect(state.itemById(t.id)!.title, 'Titre tapé');
      expect(state.itemById(t.id)!.body, 'Note reçue');
    });
  });

  group('2. fichier de synchronisation illisible', () {
    test('les autres fichiers sont lus, l\'envoi continue, le fichier est '
        'réessayé', () async {
      final backend = MemoryBackend();
      final a = await Device.create(backend);
      final b = await Device.create(backend);
      for (final t in ['Un', 'Deux', 'Trois']) {
        await a.state.addItem(ItemKind.task, t);
        await a.sync();
      }
      final bad = SyncEngine.journalPath(a.state.deviceId, 2);
      final good = Uint8List.fromList(backend.files[bad]!);
      final broken = Uint8List.fromList(good);
      broken[broken.length - 20] ^= 0xff;
      backend.files[bad] = broken;

      await b.state.addItem(ItemKind.task, 'Tâche de B');
      final r = await b.sync();
      expect(r.unreadable, [bad]);
      expect(b.state.openTasks.map((t) => t.title).toSet(), {
        'Un',
        'Trois',
        'Tâche de B',
      });
      expect(r.sent, 1);

      // Toujours illisible : signalé de nouveau, rien d'autre ne bloque.
      final r2 = await b.sync();
      expect(r2.unreadable, [bad]);

      // Le fichier redevient lisible : il est lu à l'essai suivant.
      backend.files[bad] = good;
      final r3 = await b.sync();
      expect(r3.unreadable, isEmpty);
      expect(r3.filesRead, 1);
      expect(b.state.openTasks.map((t) => t.title), contains('Deux'));
      final r4 = await b.sync();
      expect(r4.filesRead, 0);
    });
  });

  group('3. modifications de deux appareils sur la même tâche', () {
    test('l\'IA d\'un appareil n\'efface pas le titre changé hors ligne sur '
        'l\'autre', () async {
      var now = DateTime(2026, 12, 1, 9);
      final backend = MemoryBackend();
      final pc = await Device.create(backend, clock: () => now);
      final phone = await Device.create(backend, clock: () => now);
      final t = await pc.state.addItem(ItemKind.task, 'Original');
      await pc.sync();
      await phone.sync();

      // Téléphone hors ligne : titre changé à 10 h.
      now = DateTime(2026, 12, 1, 10);
      await phone.state.updateItem(
        phone.state.itemById(t.id)!,
        (i) => i.title = 'Titre du téléphone',
      );
      // PC : l'IA remplit la durée et l'importance à 11 h.
      now = DateTime(2026, 12, 1, 11);
      await pc.state.updateItem(pc.state.itemById(t.id)!, (i) {
        i.estimateMinutes = 30;
        i.importance = Importance.high;
      }, origine: 'ia');

      await pc.sync();
      await phone.sync();
      await pc.sync();
      for (final d in [pc, phone]) {
        final i = d.state.itemById(t.id)!;
        expect(i.title, 'Titre du téléphone');
        expect(i.estimateMinutes, 30);
        expect(i.importance, Importance.high);
      }
    });

    test('même champ changé des deux côtés : le plus récent l\'emporte, '
        'les autres champs sont gardés', () async {
      var now = DateTime(2026, 12, 1, 9);
      final backend = MemoryBackend();
      final a = await Device.create(backend, clock: () => now);
      final b = await Device.create(backend, clock: () => now);
      final t = await a.state.addItem(ItemKind.task, 'Original');
      await a.sync();
      await b.sync();

      now = DateTime(2026, 12, 1, 10);
      await a.state.updateItem(a.state.itemById(t.id)!, (i) {
        i.title = 'Titre A';
        i.body = 'Note A';
      });
      now = DateTime(2026, 12, 1, 11);
      await b.state.updateItem(
        b.state.itemById(t.id)!,
        (i) => i.title = 'Titre B',
      );
      // B reçoit avant d'envoyer, puis A reçoit.
      await a.sync();
      await b.sync();
      await a.sync();
      for (final d in [a, b]) {
        final i = d.state.itemById(t.id)!;
        expect(i.title, 'Titre B');
        expect(i.body, 'Note A');
      }
      // Plus rien ne circule ensuite.
      expect((await a.sync()).received, 0);
      expect((await b.sync()).received, 0);
    });
  });

  group('Relecture de la 0.3', () {
    test('une modification locale ne réécrit pas un champ reçu que la '
        'mémoire n\'a pas encore relu', () async {
      var now = DateTime(2026, 12, 1, 9);
      final backend = MemoryBackend();
      final pc = await Device.create(backend, clock: () => now);
      final phone = await Device.create(backend, clock: () => now);
      final t = await pc.state.addItem(ItemKind.task, 'O');
      await pc.sync();
      await phone.sync();
      now = DateTime(2026, 12, 1, 10);
      await phone.state.updateItem(
        phone.state.itemById(t.id)!,
        (i) => i.title = 'R',
      );
      await phone.sync();

      // Le PC fusionne en base, puis l'IA modifie la durée avant que la
      // mémoire soit relue.
      now = DateTime(2026, 12, 1, 11);
      await pc.engine.run();
      await pc.state.updateItem(
        pc.state.itemById(t.id)!,
        (i) => i.estimateMinutes = 30,
        origine: 'ia',
      );
      expect(pc.state.itemById(t.id)!.title, 'R');
      await pc.sync();
      await phone.sync();
      for (final d in [pc, phone]) {
        expect(d.state.itemById(t.id)!.title, 'R');
        expect(d.state.itemById(t.id)!.estimateMinutes, 30);
      }
    });

    test(
      'horloges décalées : la modification faite après l\'emporte',
      () async {
        final base = DateTime(2026, 12, 1, 9);
        // Le PC avance d'une heure.
        var pcNow = base.add(const Duration(hours: 1));
        var phoneNow = base;
        final backend = MemoryBackend();
        final pc = await Device.create(backend, clock: () => pcNow);
        final phone = await Device.create(backend, clock: () => phoneNow);
        final t = await pc.state.addItem(ItemKind.task, 'O');
        await pc.sync();
        await phone.sync();
        // Dix minutes plus tard (vraie heure), le téléphone renomme.
        phoneNow = base.add(const Duration(minutes: 10));
        pcNow = pcNow.add(const Duration(minutes: 10));
        await phone.state.updateItem(
          phone.state.itemById(t.id)!,
          (i) => i.title = 'Renommée',
        );
        await phone.sync();
        await pc.sync();
        expect(pc.state.itemById(t.id)!.title, 'Renommée');
        expect(phone.state.itemById(t.id)!.title, 'Renommée');
      },
    );

    test('fichier lu comme absent : réessayé, pas oublié', () async {
      final backend = FlakyBackend();
      final a = await Device.create(backend);
      final b = await Device.create(backend);
      await a.state.addItem(ItemKind.task, 'Un');
      await a.sync();
      await a.state.addItem(ItemKind.task, 'Deux');
      await a.sync();
      final first = SyncEngine.journalPath(a.state.deviceId, 1);
      backend.readsNull.add(first);
      final r = await b.sync();
      expect(r.unreadable, [first]);
      backend.readsNull.clear();
      await b.sync();
      expect(b.state.openTasks.map((t) => t.title).toSet(), {'Un', 'Deux'});
    });

    test('coupure après un fichier illisible : il reste à réessayer', () async {
      final backend = FlakyBackend();
      final a = await Device.create(backend);
      final b = await Device.create(backend);
      for (final t in ['Un', 'Deux']) {
        await a.state.addItem(ItemKind.task, t);
        await a.sync();
      }
      final bad = SyncEngine.journalPath(a.state.deviceId, 1);
      final good = Uint8List.fromList(backend.files[bad]!);
      final broken = Uint8List.fromList(good)..[good.length - 20] ^= 0xff;
      backend.files[bad] = broken;
      backend.failOnce.add(SyncEngine.journalPath(a.state.deviceId, 2));
      await expectLater(b.sync(), throwsA(isA<StorageException>()));
      backend.files[bad] = good;
      await b.sync();
      expect(b.state.openTasks.map((t) => t.title).toSet(), {'Un', 'Deux'});
    });
  });

  group('4. dépendance transformée en mémo', () {
    test('une tâche ne reste pas bloquée par un mémo', () async {
      final state = await newState();
      final a = await state.addItem(ItemKind.task, 'A');
      final b = await state.addItem(ItemKind.task, 'B');
      await state.addDependency(a, b);
      expect(state.isBlocked(a), isTrue);
      await state.transform(b);
      expect(state.isBlocked(a), isFalse);
      expect(state.blockersOf(a), isEmpty);
    });
  });

  group('5. modification pendant une synchronisation', () {
    test('elle déclenche une nouvelle synchronisation', () async {
      final dir = await Directory.systemTemp.createTemp('espace');
      addTearDown(() => dir.delete(recursive: true));
      final db = await newDb();
      final state = AppState(db);
      await state.load();
      final t = await state.addItem(ItemKind.task, 'T');
      final sync = SyncController(
        db: db,
        state: state,
        secrets: MemorySecretStore(),
        kdfParams: () => KdfParams.fastForTests(salt: randomBytes(16)),
      );
      addTearDown(sync.dispose);
      await sync.connect(
        AccountConfig(type: ConnectorType.localFolder, localDir: dir.path),
        const AccountSecrets(),
      );
      expect(sync.changeSyncPending, isFalse);

      // Modification faite pendant que la synchronisation tourne.
      var done = false;
      void edit() {
        if (done || sync.status != SyncStatus.syncing) return;
        done = true;
        state.updateItem(t, (i) => i.title = 'Modifiée pendant la synchro');
      }

      sync.addListener(edit);
      await sync.syncNow();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      sync.removeListener(edit);
      expect(done, isTrue);
      expect(sync.changeSyncPending, isTrue);
    });
  });
}
