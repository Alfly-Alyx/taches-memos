import 'dart:convert';
import 'dart:math' as math;

import 'package:sqflite_common/sqlite_api.dart';
import 'package:uuid/uuid.dart';

import '../model/models.dart';

/// Accès à la base SQLite locale.
///
/// Les suppressions sont « logiques » (colonne `deleted`) : un élément
/// supprimé reste en base pour que la suppression puisse être propagée aux
/// autres appareils lors de la synchronisation.
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static const schemaVersion = 6;

  /// Tables synchronisées, dans l'ordre d'application.
  static const syncedTables = [
    'lists',
    'items',
    'links',
    'deps',
    'suggestions',
  ];

  static Future<AppDatabase> open(
    DatabaseFactory factory,
    String path, {
    bool singleInstance = true,
  }) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: singleInstance,
        onCreate: _create,
        onUpgrade: _upgrade,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _create(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )''');
    batch.execute('''
      CREATE TABLE lists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        position INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        updated_by TEXT NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 1
      )''');
    batch.execute('''
      CREATE TABLE items (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL CHECK (kind IN ('task', 'memo')),
        list_id TEXT,
        title TEXT NOT NULL,
        body TEXT NOT NULL DEFAULT '',
        done INTEGER NOT NULL DEFAULT 0,
        due_date TEXT,
        importance INTEGER NOT NULL DEFAULT 0,
        estimate_minutes INTEGER,
        position INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        updated_by TEXT NOT NULL,
        completed_at INTEGER,
        deleted INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 1,
        steps TEXT,
        field_times TEXT
      )''');
    batch.execute('''
      CREATE TABLE links (
        id TEXT PRIMARY KEY,
        a_id TEXT NOT NULL,
        b_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        updated_by TEXT NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 1
      )''');
    batch.execute('CREATE INDEX idx_items_list ON items(list_id)');
    batch.execute('CREATE INDEX idx_links_a ON links(a_id)');
    batch.execute('CREATE INDEX idx_links_b ON links(b_id)');
    await batch.commit(noResult: true);
    await _createDeps(db);
    await _createSuggestions(db);
  }

  /// Version 4 : suggestions d'IA (synchronisées entre appareils).
  static Future<void> _createSuggestions(Database db) => db.execute('''
      CREATE TABLE suggestions (
        id TEXT PRIMARY KEY,
        data TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        updated_by TEXT NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 1
      )''');

  /// Version 3 : dépendances entre tâches.
  static Future<void> _createDeps(Database db) async {
    await db.execute('''
      CREATE TABLE deps (
        id TEXT PRIMARY KEY,
        task_id TEXT NOT NULL,
        depends_on_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        updated_by TEXT NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0,
        dirty INTEGER NOT NULL DEFAULT 1
      )''');
    await db.execute('CREATE INDEX idx_deps_task ON deps(task_id)');
    await db.execute('CREATE INDEX idx_deps_on ON deps(depends_on_id)');
  }

  /// Version 2 : colonne `dirty` (modification locale pas encore envoyée).
  /// Les données existantes sont marquées à envoyer.
  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 2) {
      for (final t in ['lists', 'items', 'links']) {
        await db.execute(
          'ALTER TABLE $t ADD COLUMN dirty INTEGER NOT NULL DEFAULT 1',
        );
      }
    }
    if (from < 3) await _createDeps(db);
    if (from < 4) await _createSuggestions(db);
    // Version 5 : étapes des tâches (JSON), synchronisées avec la tâche.
    if (from < 5) await db.execute('ALTER TABLE items ADD COLUMN steps TEXT');
    // Version 6 : heure de dernière modification de chaque champ d'un
    // élément (JSON), pour fusionner champ par champ.
    if (from < 6) {
      await db.execute('ALTER TABLE items ADD COLUMN field_times TEXT');
    }
  }

  /// Identifiant de cet appareil, créé au premier lancement.
  Future<String> deviceId() async {
    final rows = await _db.query(
      'meta',
      where: 'key = ?',
      whereArgs: ['device_id'],
    );
    if (rows.isNotEmpty) return rows.first['value'] as String;
    final id = const Uuid().v4();
    await _db.insert('meta', {'key': 'device_id', 'value': id});
    return id;
  }

  Future<List<TaskList>> allLists() async => (await _db.query(
    'lists',
    orderBy: 'position, created_at',
  )).map(TaskList.fromMap).toList();

  Future<List<Item>> allItems() async => (await _db.query(
    'items',
    orderBy: 'position, created_at',
  )).map(Item.fromMap).toList();

  Future<List<Link>> allLinks() async =>
      (await _db.query('links')).map(Link.fromMap).toList();

  Future<void> saveList(TaskList l) => _upsert('lists', l.toMap());

  /// Champs d'un élément fusionnés séparément à la synchronisation (nom →
  /// colonnes). Deux appareils qui modifient des champs différents gardent
  /// chacun leur modification.
  static const itemFields = {
    'kind': ['kind'],
    'list': ['list_id'],
    'title': ['title'],
    'body': ['body'],
    'done': ['done', 'completed_at'],
    'due': ['due_date'],
    'importance': ['importance'],
    'estimate': ['estimate_minutes'],
    'position': ['position'],
    'deleted': ['deleted'],
    'steps': ['steps'],
  };

  static Map<String, int> _fieldTimes(Object? raw) {
    if (raw is! String || raw.isEmpty) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (e.value is int) e.key as String: e.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  /// Enregistre un élément modifié sur cet appareil et renvoie la ligne
  /// écrite (à reporter dans l'objet en mémoire).
  ///
  /// Seuls les champs changés depuis [before] (l'élément tel qu'il était
  /// avant la modification ; `null` pour un nouvel élément) sont écrits :
  /// les autres gardent la valeur en base, qui a pu être reçue d'un autre
  /// appareil après la dernière relecture de la mémoire. L'heure de la
  /// modification est au moins celle de la version en base plus 1 ms, pour
  /// qu'une horloge en retard ne fasse pas perdre la modification. Lecture
  /// et écriture dans une même transaction.
  Future<Map<String, Object?>> writeItem(
    Item item, {
    required Map<String, Object?>? before,
    required int now,
    required String device,
  }) => _db.transaction((txn) async {
    final after = item.toMap();
    final cur = await txn.query('items', where: 'id = ?', whereArgs: [item.id]);
    final Map<String, Object?> row;
    if (cur.isEmpty) {
      final at = math.max(now, item.updatedAt);
      row = {
        ...after,
        'updated_at': at,
        'updated_by': device,
        'field_times': jsonEncode({for (final f in itemFields.keys) f: at}),
      };
    } else {
      final c = cur.first;
      final ref = before ?? c;
      final changed = [
        for (final e in itemFields.entries)
          if (e.value.any((col) => after[col] != ref[col])) e.key,
      ];
      if (changed.isEmpty) return Map.of(c)..remove('dirty');
      final at = math.max(now, (c['updated_at'] as int) + 1);
      final times = _fieldTimes(c['field_times']);
      row = Map.of(c)..remove('dirty');
      for (final f in changed) {
        for (final col in itemFields[f]!) {
          row[col] = after[col];
        }
        times[f] = at;
      }
      row['updated_at'] = at;
      row['updated_by'] = device;
      row['field_times'] = jsonEncode(times);
    }
    await txn.insert('items', {
      ...row,
      'dirty': 1,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return row;
  });

  Future<void> saveLink(Link l) => _upsert('links', l.toMap());

  Future<List<Dependency>> allDeps() async =>
      (await _db.query('deps')).map(Dependency.fromMap).toList();

  Future<void> saveDep(Dependency d) => _upsert('deps', d.toMap());

  Future<List<StoredSuggestion>> allSuggestions() async =>
      (await _db.query('suggestions')).map(StoredSuggestion.fromMap).toList();

  Future<void> saveSuggestion(StoredSuggestion s) =>
      _upsert('suggestions', s.toMap());

  /// Écriture locale : l'enregistrement est marqué à envoyer.
  Future<void> _upsert(String table, Map<String, Object?> row) => _db.insert(
    table,
    {...row, 'dirty': 1},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  // ------------------------------------------------------ Synchronisation

  Future<String?> getMeta(String key) async {
    final rows = await _db.query('meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setMeta(String key, String? value) async {
    if (value == null) {
      await _db.delete('meta', where: 'key = ?', whereArgs: [key]);
    } else {
      await _db.insert('meta', {
        'key': key,
        'value': value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Oublie l'état de synchronisation (fichiers lus, numéro de journal) et
  /// marque toutes les données à envoyer : utilisé pour rejoindre un autre
  /// espace.
  Future<void> resetSyncState() async {
    await _db.delete('meta', where: "key LIKE 'sync\\_%' ESCAPE '\\'");
    for (final t in syncedTables) {
      await _db.update(t, {'dirty': 1});
    }
  }

  /// Nombre d'enregistrements pas encore envoyés.
  Future<int> pendingCount() async {
    var n = 0;
    for (final t in syncedTables) {
      final r = await _db.rawQuery(
        'SELECT COUNT(*) AS n FROM $t WHERE dirty = 1',
      );
      n += r.first['n'] as int;
    }
    return n;
  }

  /// Enregistrements modifiés localement et pas encore envoyés, par table.
  Future<Map<String, List<Map<String, Object?>>>> dirtyRecords() async {
    final result = <String, List<Map<String, Object?>>>{};
    for (final t in syncedTables) {
      final rows = await _db.query(t, where: 'dirty = 1');
      result[t] = [for (final r in rows) Map.of(r)..remove('dirty')];
    }
    return result;
  }

  /// Marque un enregistrement comme envoyé, sauf s'il a été modifié depuis
  /// (sa date de modification a changé pendant l'envoi).
  Future<void> clearDirty(String table, String id, int updatedAt) => _db.update(
    table,
    {'dirty': 0},
    where: 'id = ? AND updated_at = ?',
    whereArgs: [id, updatedAt],
  );

  /// Applique un enregistrement reçu d'un autre appareil si sa version est
  /// plus récente que la version locale (la plus récente l'emporte ;
  /// à égalité, l'identifiant d'appareil le plus grand départage).
  ///
  /// Renvoie `true` si l'enregistrement a été appliqué.
  Future<bool> mergeRemote(String table, Map<String, Object?> row) async {
    if (!syncedTables.contains(table)) return false;
    final known = await _columns(table);
    final unknown = row.keys.where((k) => !known.contains(k)).toList();
    if (unknown.isNotEmpty) throw NewerVersionException(table, unknown);
    final id = row['id'] as String;
    final local = await _db.query(
      table,
      columns: table == 'items' ? null : ['updated_at', 'updated_by'],
      where: 'id = ?',
      whereArgs: [id],
    );
    if (table == 'items' && local.isNotEmpty) {
      return _db.transaction((txn) async {
        final cur = await txn.query('items', where: 'id = ?', whereArgs: [id]);
        return _mergeItem(txn, cur.first, row);
      });
    }
    if (local.isNotEmpty) {
      final lAt = local.first['updated_at'] as int;
      final rAt = row['updated_at'] as int;
      if (rAt < lAt) return false;
      if (rAt == lAt &&
          (row['updated_by'] as String).compareTo(
                local.first['updated_by'] as String,
              ) <=
              0) {
        return false;
      }
    }
    await _db.insert(table, {
      ...row,
      'dirty': 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  }

  /// Fusion champ par champ d'un élément reçu avec la version locale :
  /// pour chaque champ, la modification la plus récente l'emporte (à
  /// égalité, celle de la version la plus récente de l'élément). Une
  /// modification locale pas encore envoyée le reste.
  static Future<bool> _mergeItem(
    DatabaseExecutor txn,
    Map<String, Object?> local,
    Map<String, Object?> remote,
  ) async {
    final lAt = local['updated_at'] as int;
    final rAt = remote['updated_at'] as int;
    final lBy = local['updated_by'] as String;
    final rBy = remote['updated_by'] as String;
    final remoteNewer = rAt > lAt || (rAt == lAt && rBy.compareTo(lBy) > 0);
    final lt = _fieldTimes(local['field_times']);
    final rt = _fieldTimes(remote['field_times']);
    final merged = Map<String, Object?>.of(local);
    final times = <String, int>{};
    var changed = false;
    itemFields.forEach((f, cols) {
      final tl = lt[f] ?? 0;
      final tr = rt[f] ?? 0;
      if (tr > tl || (tr == tl && remoteNewer)) {
        for (final c in cols) {
          if (merged[c] != remote[c]) {
            merged[c] = remote[c];
            changed = true;
          }
        }
        times[f] = tr;
      } else {
        times[f] = tl;
      }
    });
    if (remoteNewer) {
      merged['updated_at'] = rAt;
      merged['updated_by'] = rBy;
    }
    final newTimes = jsonEncode(times);
    if (!changed && !remoteNewer && newTimes == local['field_times']) {
      return false;
    }
    merged['field_times'] = newTimes;
    await txn.insert(
      'items',
      merged,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return changed;
  }

  /// Colonnes de chaque table, lues une fois.
  final _columnCache = <String, Set<String>>{};

  Future<Set<String>> _columns(String table) async => _columnCache[table] ??= {
    for (final r in await _db.rawQuery('PRAGMA table_info($table)'))
      r['name'] as String,
  };

  Future<void> close() => _db.close();
}

/// Un enregistrement reçu contient des colonnes que cette version ne
/// connaît pas : il vient d'un appareil qui a une version plus récente de
/// l'appli. Il n'est pas appliqué (rien n'est perdu ni tronqué) ; le
/// fichier est réessayé après la mise à jour.
class NewerVersionException implements Exception {
  NewerVersionException(this.table, this.columns);
  final String table;
  final List<String> columns;

  @override
  String toString() => 'NewerVersionException($table: ${columns.join(', ')})';
}
