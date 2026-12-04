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

  static const schemaVersion = 5;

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
        steps TEXT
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

  Future<void> saveItem(Item i) => _upsert('items', i.toMap());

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
    final id = row['id'] as String;
    final local = await _db.query(
      table,
      columns: ['updated_at', 'updated_by'],
      where: 'id = ?',
      whereArgs: [id],
    );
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

  Future<void> close() => _db.close();
}
