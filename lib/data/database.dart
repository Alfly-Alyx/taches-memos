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

  static const schemaVersion = 1;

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
        deleted INTEGER NOT NULL DEFAULT 0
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
        deleted INTEGER NOT NULL DEFAULT 0
      )''');
    batch.execute('''
      CREATE TABLE links (
        id TEXT PRIMARY KEY,
        a_id TEXT NOT NULL,
        b_id TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        updated_by TEXT NOT NULL,
        deleted INTEGER NOT NULL DEFAULT 0
      )''');
    batch.execute('CREATE INDEX idx_items_list ON items(list_id)');
    batch.execute('CREATE INDEX idx_links_a ON links(a_id)');
    batch.execute('CREATE INDEX idx_links_b ON links(b_id)');
    await batch.commit(noResult: true);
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

  Future<void> _upsert(String table, Map<String, Object?> row) =>
      _db.insert(table, row, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> close() => _db.close();
}
