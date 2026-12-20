import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/space.dart';
import 'package:taches_memos/sync/sync_engine.dart';

const pass = 'une phrase secrète de test';

KdfParams fast() => KdfParams.fastForTests(salt: randomBytes(16));

/// Un appareil : sa base, son état et son moteur de synchronisation.
class Device {
  Device._(this.db, this.state, this.engine);

  final AppDatabase db;
  final AppState state;
  final SyncEngine engine;

  static Future<Device> create(
    StorageBackend backend, {
    DateTime Function()? clock,
  }) async {
    sqfliteFfiInit();
    final db = await AppDatabase.open(
      databaseFactoryFfiNoIsolate,
      inMemoryDatabasePath,
      singleInstance: false,
    );
    final state = AppState(db, clock: clock);
    await state.load();
    final space = await openOrCreateSpace(backend, pass, newParams: fast);
    final engine = SyncEngine(
      backend: backend,
      db: db,
      cipher: space.cipher,
      deviceId: state.deviceId,
    );
    return Device._(db, state, engine);
  }

  Future<SyncReport> sync() async {
    final r = await engine.run();
    await state.reload();
    return r;
  }
}

void main() {
  test('création puis réouverture d\'un espace, accès vérifié', () async {
    final backend = MemoryBackend();
    final a = await openOrCreateSpace(backend, pass, newParams: fast);
    expect(a.created, isTrue);
    final b = await openOrCreateSpace(backend, pass, newParams: fast);
    expect(b.created, isFalse);
    expect(b.descriptor.spaceId, a.descriptor.spaceId);
    expect(await b.cipher.keyBytes(), await a.cipher.keyBytes());
    // La clé n'apparaît pas en clair dans espace.json.
    final json = utf8.decode((await backend.read(SpaceDescriptor.path))!);
    expect(json, isNot(contains(base64Encode(await a.cipher.keyBytes()))));
    await expectLater(
      openOrCreateSpace(backend, 'autre mot de passe', newParams: fast),
      throwsA(
        isA<SpaceException>().having(
          (e) => e.message,
          'message',
          contains('Modifier le mot de passe'),
        ),
      ),
    );
  });

  test('mot de passe changé : la clé connue est reverrouillée', () async {
    final backend = MemoryBackend();
    final a = await openOrCreateSpace(backend, pass, newParams: fast);
    final key = await a.cipher.keyBytes();
    // Autre espace : la clé connue n'est pas utilisée.
    await expectLater(
      openOrCreateSpace(
        backend,
        'nouveau',
        newParams: fast,
        knownKey: key,
        knownSpaceId: 'autre',
      ),
      throwsA(isA<SpaceException>()),
    );
    final b = await openOrCreateSpace(
      backend,
      'nouveau',
      newParams: fast,
      knownKey: key,
      knownSpaceId: a.descriptor.spaceId,
    );
    expect(b.relocked, isTrue);
    expect(b.descriptor.spaceId, a.descriptor.spaceId);
    // Les autres appareils l'ouvrent avec le nouveau mot de passe seul.
    final c = await openOrCreateSpace(backend, 'nouveau', newParams: fast);
    expect(await c.cipher.keyBytes(), key);
    await expectLater(
      openOrCreateSpace(backend, pass, newParams: fast),
      throwsA(isA<SpaceException>()),
    );
  });

  test(
    'espace d\'une version d\'essai (phrase secrète) : message clair',
    () async {
      final backend = MemoryBackend();
      await backend.write(
        SpaceDescriptor.path,
        Uint8List.fromList(utf8.encode('{"format": 1, "space_id": "x"}')),
      );
      await expectLater(
        openOrCreateSpace(backend, pass, newParams: fast),
        throwsA(
          isA<SpaceException>().having(
            (e) => e.message,
            'message',
            contains('version d\'essai'),
          ),
        ),
      );
    },
  );

  test('les fichiers envoyés sont chiffrés', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    await a.state.addItem(ItemKind.task, 'Rendez-vous chez le médecin');
    await a.sync();
    final journals = backend.files.entries.where(
      (e) => e.key.startsWith('journaux/'),
    );
    expect(journals, hasLength(1));
    final text = latin1.decode(journals.single.value);
    expect(text, isNot(contains('médecin')));
    expect(text, isNot(contains('Rendez-vous')));
  });

  test('deux appareils : création, lien, modification, suppression', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    final b = await Device.create(backend);

    final list = await a.state.createList('Maison');
    final t = await a.state.addItem(ItemKind.task, 'Réparer la porte');
    final m = await a.state.addItem(ItemKind.memo, 'Référence des charnières');
    await a.state.link(t, m);
    final r1 = await a.sync();
    expect(r1.sent, 4); // 1 liste, 2 éléments, 1 lien

    final r2 = await b.sync();
    expect(r2.received, 4);
    expect(b.state.lists.single.name, 'Maison');
    final tb = b.state.itemById(t.id)!;
    expect(tb.listId, list.id);
    expect(b.state.linkedItems(tb).single.title, 'Référence des charnières');

    // B modifie, A reçoit.
    await b.state.updateItem(tb, (i) => i.importance = Importance.high);
    await b.state.toggleDone(tb);
    await b.sync();
    await a.sync();
    expect(a.state.itemById(t.id)!.importance, Importance.high);
    expect(a.state.itemById(t.id)!.done, isTrue);

    // A supprime le mémo, B le voit disparaître avec son lien.
    await a.state.deleteItem(a.state.itemById(m.id)!);
    await a.sync();
    await b.sync();
    expect(b.state.itemById(m.id), isNull);
    expect(b.state.linkCount(tb), 0);

    // Une deuxième synchronisation sans changement n'envoie ni ne reçoit rien.
    final idle = await b.sync();
    expect(idle.sent, 0);
    expect(idle.received, 0);
  });

  test('modifications simultanées : la plus récente l\'emporte', () async {
    var now = DateTime(2026, 12, 1, 9);
    final backend = MemoryBackend();
    final a = await Device.create(backend, clock: () => now);
    final b = await Device.create(backend, clock: () => now);

    final t = await a.state.addItem(ItemKind.task, 'Original');
    await a.sync();
    await b.sync();

    // Hors ligne : A modifie à 10 h, B à 11 h.
    now = DateTime(2026, 12, 1, 10);
    await a.state.updateItem(t, (i) => i.title = 'Version A');
    now = DateTime(2026, 12, 1, 11);
    await b.state.updateItem(
      b.state.itemById(t.id)!,
      (i) => i.title = 'Version B',
    );

    await a.sync();
    await b.sync(); // B ne doit pas reprendre la version A, plus ancienne
    await a.sync();
    expect(a.state.itemById(t.id)!.title, 'Version B');
    expect(b.state.itemById(t.id)!.title, 'Version B');
  });

  test('un nouvel appareil récupère tout l\'historique', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    for (var i = 0; i < 3; i++) {
      await a.state.addItem(ItemKind.task, 'Tâche $i');
      await a.sync();
    }
    final c = await Device.create(backend);
    final r = await c.sync();
    expect(r.filesRead, 3);
    expect(c.state.openTasks, hasLength(3));
  });

  test('un numéro de journal déjà publié n\'est jamais réécrit', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    await a.state.addItem(ItemKind.task, 'Un');
    await a.sync();
    // Simule la perte du compteur local après un envoi.
    await a.db.setMeta('sync_next_seq', null);
    await a.state.addItem(ItemKind.task, 'Deux');
    await a.sync();
    final own =
        backend.files.keys
            .where((k) => k.startsWith('journaux/${a.state.deviceId}/'))
            .toList()
          ..sort();
    expect(own, [
      SyncEngine.journalPath(a.state.deviceId, 1),
      SyncEngine.journalPath(a.state.deviceId, 2),
    ]);
  });

  test('un fichier altéré est rejeté', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    final b = await Device.create(backend);
    await a.state.addItem(ItemKind.task, 'T');
    await a.sync();
    final path = SyncEngine.journalPath(a.state.deviceId, 1);
    final data = Uint8List.fromList(backend.files[path]!);
    data[data.length - 20] ^= 0xff;
    backend.files[path] = data;
    // Le fichier est écarté (et signalé) sans bloquer la synchronisation.
    final r = await b.sync();
    expect(r.unreadable, [path]);
    expect(b.state.openTasks, isEmpty);
  });

  test('élément écrit par une version plus récente : « mettez à jour », '
      'réessayé, rien d\'autre bloqué', () async {
    final backend = MemoryBackend();
    final a = await Device.create(backend);
    final b = await Device.create(backend);
    await a.state.addItem(ItemKind.task, 'Nouvelle version');
    await a.sync();
    // Le journal de A reçoit une colonne que cette version ne connaît pas.
    final path = SyncEngine.journalPath(a.state.deviceId, 1);
    final payload = await a.engine.cipher.decryptJson(
      backend.files[path]!,
      path: path,
    ) as Map<String, dynamic>;
    final rows = (payload['records'] as Map)['items'] as List;
    (rows.first as Map)['colonne_future'] = 'x';
    backend.files[path] = await a.engine.cipher.encryptJson(
      payload,
      path: path,
    );
    await b.state.addItem(ItemKind.task, 'Locale');
    final r = await b.sync();
    expect(r.needsUpdate, isTrue);
    expect(r.unreadable, [path]);
    // Rien n'est appliqué à moitié ; l'envoi de B passe quand même.
    expect(b.state.openTasks.map((t) => t.title), ['Locale']);
    expect(r.sent, greaterThan(0));
    // Réessayé à la synchro suivante.
    expect((await b.sync()).needsUpdate, isTrue);
  });

  test('chiffrement : clé dérivée stable, chemin authentifié', () async {
    final params = fast();
    final c1 = await SpaceCipher.derive(pass, params);
    final c2 = SpaceCipher.fromKeyBytes(await c1.keyBytes());
    final enc = await c1.encrypt(utf8.encode('bonjour'), path: 'a.bin');
    expect(utf8.decode(await c2.decrypt(enc, path: 'a.bin')), 'bonjour');
    await expectLater(
      c2.decrypt(enc, path: 'b.bin'),
      throwsA(isA<DecryptionException>()),
    );
  });
}
