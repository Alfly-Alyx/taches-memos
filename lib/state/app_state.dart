import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/database.dart';
import '../import/text_import.dart';
import '../model/models.dart';
import 'priority.dart';

/// Ordre d'affichage des tâches.
enum TaskSort {
  priority('Priorité'),
  manual('Ordre de création');

  const TaskSort(this.label);
  final String label;
}

/// État de l'application, chargé en mémoire et écrit en base à chaque
/// modification.
///
/// Toutes les écritures passent par [_touch], qui met à jour la date de
/// modification et l'appareil auteur, données nécessaires à la
/// synchronisation.
class AppState extends ChangeNotifier {
  AppState(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;
  final _uuid = const Uuid();

  late String deviceId;
  final Map<String, TaskList> _lists = {};
  final Map<String, Item> _items = {};
  final Map<String, Link> _links = {};

  /// Liste affichée. `null` signifie « Tout ».
  String? selectedListId;
  TaskSort taskSort = TaskSort.priority;
  bool showCompleted = false;

  Future<void> load() async {
    deviceId = await _db.deviceId();
    await reload();
  }

  /// Relit la base (par exemple après une synchronisation).
  ///
  /// Les objets déjà en mémoire sont mis à jour sur place, pour que les
  /// écrans ouverts continuent de pointer sur les bons éléments.
  Future<void> reload() async {
    for (final l in await _db.allLists()) {
      final cur = _lists[l.id];
      cur == null ? _lists[l.id] = l : cur.copyFrom(l);
    }
    for (final i in await _db.allItems()) {
      final cur = _items[i.id];
      cur == null ? _items[i.id] = i : cur.copyFrom(i);
    }
    for (final l in await _db.allLinks()) {
      final cur = _links[l.id];
      cur == null ? _links[l.id] = l : cur.copyFrom(l);
    }
    if (selectedListId != null && listById(selectedListId) == null) {
      selectedListId = null;
    }
    notifyListeners();
  }

  int _now() => _clock().millisecondsSinceEpoch;

  // ---------------------------------------------------------------- Listes

  List<TaskList> get lists {
    final result = _lists.values.where((l) => !l.deleted).toList()
      ..sort((a, b) {
        final p = a.position.compareTo(b.position);
        return p != 0 ? p : a.createdAt.compareTo(b.createdAt);
      });
    return result;
  }

  TaskList? listById(String? id) {
    final l = id == null ? null : _lists[id];
    return (l == null || l.deleted) ? null : l;
  }

  String get selectedListName => listById(selectedListId)?.name ?? 'Tout';

  void selectList(String? id) {
    selectedListId = listById(id)?.id;
    notifyListeners();
  }

  Future<TaskList> createList(String name) async {
    final now = _now();
    final position = lists.isEmpty
        ? 0
        : lists.map((l) => l.position).reduce(_max) + 1;
    final list = TaskList(
      id: _uuid.v4(),
      name: name.trim(),
      position: position,
      createdAt: now,
      updatedAt: now,
      updatedBy: deviceId,
    );
    _lists[list.id] = list;
    await _db.saveList(list);
    selectedListId = list.id;
    notifyListeners();
    return list;
  }

  Future<void> renameList(String id, String name) async {
    final list = listById(id);
    if (list == null || name.trim().isEmpty) return;
    list.name = name.trim();
    _touch(list);
    await _db.saveList(list);
    notifyListeners();
  }

  /// Supprime une liste ainsi que ses tâches et mémos.
  Future<void> deleteList(String id) async {
    final list = listById(id);
    if (list == null) return;
    list.deleted = true;
    _touch(list);
    await _db.saveList(list);
    for (final item in _items.values.where((i) => i.listId == id).toList()) {
      await _deleteItem(item);
    }
    if (selectedListId == id) selectedListId = null;
    notifyListeners();
  }

  // ------------------------------------------------------------- Éléments

  Item? itemById(String id) {
    final i = _items[id];
    return (i == null || i.deleted) ? null : i;
  }

  Iterable<Item> get _visibleItems => _items.values.where(
    (i) => !i.deleted && (selectedListId == null || i.listId == selectedListId),
  );

  /// Tâches non terminées de la liste affichée, dans l'ordre choisi.
  List<Item> get openTasks {
    final today = _clock();
    final result = _visibleItems.where((i) => i.isTask && !i.done).toList();
    if (taskSort == TaskSort.priority) {
      result.sort((a, b) => comparePriority(a, b, today));
    } else {
      result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    return result;
  }

  /// Tâches terminées de la liste affichée, les plus récentes d'abord.
  List<Item> get completedTasks =>
      _visibleItems.where((i) => i.isTask && i.done).toList()
        ..sort((a, b) => (b.completedAt ?? 0).compareTo(a.completedAt ?? 0));

  /// Mémos de la liste affichée, les plus récemment modifiés d'abord.
  List<Item> get memos =>
      _visibleItems.where((i) => i.kind == ItemKind.memo).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  void setTaskSort(TaskSort sort) {
    taskSort = sort;
    notifyListeners();
  }

  void toggleShowCompleted() {
    showCompleted = !showCompleted;
    notifyListeners();
  }

  Future<Item> addItem(ItemKind kind, String title, {String body = ''}) async {
    final now = _now();
    final item = Item(
      id: _uuid.v4(),
      kind: kind,
      listId: selectedListId,
      title: title.trim(),
      body: body,
      createdAt: now,
      updatedAt: now,
      updatedBy: deviceId,
    );
    _items[item.id] = item;
    await _db.saveItem(item);
    notifyListeners();
    return item;
  }

  /// Applique [change] à l'élément puis l'enregistre.
  Future<void> updateItem(Item item, void Function(Item) change) async {
    change(item);
    _touch(item);
    await _db.saveItem(item);
    notifyListeners();
  }

  Future<void> toggleDone(Item item) => updateItem(item, (i) {
    i.done = !i.done;
    i.completedAt = i.done ? _now() : null;
  });

  Future<void> deleteItem(Item item) async {
    await _deleteItem(item);
    notifyListeners();
  }

  Future<void> _deleteItem(Item item) async {
    item.deleted = true;
    _touch(item);
    await _db.saveItem(item);
    for (final link in _activeLinks.where((l) => l.involves(item.id))) {
      link.deleted = true;
      _touch(link);
      await _db.saveLink(link);
    }
  }

  /// « Transformer » : l'élément change de nature (mémo → tâche ou
  /// l'inverse). Il garde son identifiant, son texte et ses liens.
  Future<void> transform(Item item) => updateItem(item, (i) {
    i.kind = i.kind.other;
    i.done = false;
    i.completedAt = null;
  });

  /// « Créer … lié(e) » : l'original reste et un nouvel élément de l'autre
  /// nature est créé avec le même texte, puis lié à l'original.
  Future<Item> createLinked(Item item) async {
    final now = _now();
    final created = Item(
      id: _uuid.v4(),
      kind: item.kind.other,
      listId: item.listId,
      title: item.title,
      body: item.body,
      createdAt: now,
      updatedAt: now,
      updatedBy: deviceId,
    );
    _items[created.id] = created;
    await _db.saveItem(created);
    await link(item, created);
    return created;
  }

  /// Ajoute les éléments retenus à l'import.
  ///
  /// Si [createLists] est vrai, chaque élément va dans la liste détectée
  /// (créée si aucune liste ne porte ce nom) ; sinon, ou sans liste
  /// détectée, il va dans [targetListId]. Renvoie le nombre d'éléments
  /// ajoutés.
  Future<int> importCandidates(
    List<ImportCandidate> candidates, {
    String? targetListId,
    bool createLists = true,
  }) async {
    final byName = {for (final l in lists) l.name.toLowerCase(): l.id};
    var count = 0;
    for (final c in candidates.where((c) => c.include)) {
      var listId = listById(targetListId)?.id;
      final name = c.listName?.trim();
      if (createLists && name != null && name.isNotEmpty) {
        listId = byName[name.toLowerCase()];
        if (listId == null) {
          final keep = selectedListId;
          final created = await createList(name);
          selectedListId = keep;
          listId = byName[name.toLowerCase()] = created.id;
        }
      }
      final now = _now();
      final item = Item(
        id: _uuid.v4(),
        kind: c.kind,
        listId: listId,
        title: c.title.trim(),
        body: c.body,
        done: c.kind == ItemKind.task && c.done,
        completedAt: c.kind == ItemKind.task && c.done ? now : null,
        dueDate: c.kind == ItemKind.task ? c.dueDate : null,
        importance: c.kind == ItemKind.task ? c.importance : Importance.none,
        estimateMinutes: c.kind == ItemKind.task ? c.estimateMinutes : null,
        createdAt: now + count,
        updatedAt: now,
        updatedBy: deviceId,
      );
      _items[item.id] = item;
      await _db.saveItem(item);
      count++;
    }
    notifyListeners();
    return count;
  }

  // ----------------------------------------------------------------- Liens

  Iterable<Link> get _activeLinks => _links.values.where((l) => !l.deleted);

  /// Éléments liés à [item], tâches d'abord puis mémos, par titre.
  List<Item> linkedItems(Item item) {
    final result =
        _activeLinks
            .where((l) => l.involves(item.id))
            .map((l) => itemById(l.otherThan(item.id)))
            .whereType<Item>()
            .toList()
          ..sort((a, b) {
            final k = a.kind.index.compareTo(b.kind.index);
            return k != 0 ? k : a.title.compareTo(b.title);
          });
    return result;
  }

  int linkCount(Item item) => linkedItems(item).length;

  bool areLinked(Item a, Item b) => _findLink(a.id, b.id)?.deleted == false;

  Link? _findLink(String x, String y) {
    final (a, b) = _ordered(x, y);
    for (final l in _links.values) {
      if (l.aId == a && l.bId == b) return l;
    }
    return null;
  }

  (String, String) _ordered(String x, String y) =>
      x.compareTo(y) <= 0 ? (x, y) : (y, x);

  Future<void> link(Item x, Item y) async {
    if (x.id == y.id) return;
    final existing = _findLink(x.id, y.id);
    if (existing != null) {
      if (!existing.deleted) return;
      existing.deleted = false;
      _touch(existing);
      await _db.saveLink(existing);
    } else {
      final (a, b) = _ordered(x.id, y.id);
      final now = _now();
      final l = Link(
        id: _uuid.v4(),
        aId: a,
        bId: b,
        createdAt: now,
        updatedAt: now,
        updatedBy: deviceId,
      );
      _links[l.id] = l;
      await _db.saveLink(l);
    }
    notifyListeners();
  }

  Future<void> unlink(Item x, Item y) async {
    final existing = _findLink(x.id, y.id);
    if (existing == null || existing.deleted) return;
    existing.deleted = true;
    _touch(existing);
    await _db.saveLink(existing);
    notifyListeners();
  }

  /// Éléments qu'on peut lier à [item] : ceux de l'autre nature, non liés,
  /// toutes listes confondues, filtrés par [query].
  List<Item> linkCandidates(Item item, String query) {
    final q = query.trim().toLowerCase();
    return _items.values
        .where(
          (i) =>
              !i.deleted &&
              i.id != item.id &&
              i.kind == item.kind.other &&
              !areLinked(item, i) &&
              (q.isEmpty || i.title.toLowerCase().contains(q)),
        )
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  // ---------------------------------------------------------------- Divers

  void _touch(Object record) {
    final now = _now();
    switch (record) {
      case TaskList l:
        l
          ..updatedAt = now
          ..updatedBy = deviceId;
      case Item i:
        i
          ..updatedAt = now
          ..updatedBy = deviceId;
      case Link l:
        l
          ..updatedAt = now
          ..updatedBy = deviceId;
    }
  }

  static int _max(int a, int b) => a > b ? a : b;
}
