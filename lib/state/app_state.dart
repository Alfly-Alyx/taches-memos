import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:uuid/uuid.dart';

import '../data/database.dart';
import '../diag/usage_journal.dart';
import '../import/text_import.dart';
import '../model/models.dart';
import 'priority.dart';

/// Ordre d'affichage des tâches.
/// Périodes de la vue « Planifié », dans l'ordre d'affichage.
enum PlannedPeriod { overdue, today, tomorrow, thisWeek, later }

enum TaskSort {
  priority('Priorité'),
  manual('Ordre de création');

  const TaskSort(this._label);
  final String _label;
  String get label => tr(_label);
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

  /// Vrai la première fois seulement, sur cet appareil : aide à ne montrer
  /// qu'une fois.
  Future<bool> firstTime(String key) async {
    if (await _db.getMeta(key) != null) return false;
    await _db.setMeta(key, '1');
    return true;
  }

  final _uuid = const Uuid();

  late String deviceId;
  final Map<String, TaskList> _lists = {};
  final Map<String, Item> _items = {};
  final Map<String, Link> _links = {};
  final Map<String, Dependency> _deps = {};
  final Map<String, StoredSuggestion> _suggestions = {};
  final Map<String, SupportRef> _refs = {};

  /// Liste affichée. `null` signifie « Tout ».
  String? selectedListId;

  /// Vue « Planifié », comme dans Microsoft To Do (demande d'Alyx,
  /// 19/12/2026) : les tâches qui ont une échéance, toutes listes
  /// confondues, regroupées par période (voir [plannedPeriod]).
  bool planned = false;

  /// Vue « Planifié » : une seule période affichée, ou toutes (`null`)
  /// (demande d'Alyx, 22/12/2026).
  PlannedPeriod? plannedFilter;

  void setPlannedFilter(PlannedPeriod? period) {
    plannedFilter = period;
    notifyListeners();
  }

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
    for (final d in await _db.allDeps()) {
      final cur = _deps[d.id];
      cur == null ? _deps[d.id] = d : cur.copyFrom(d);
    }
    for (final s in await _db.allSuggestions()) {
      final cur = _suggestions[s.id];
      cur == null ? _suggestions[s.id] = s : cur.copyFrom(s);
    }
    for (final r in await _db.allRefs()) {
      final cur = _refs[r.id];
      cur == null ? _refs[r.id] = r : cur.copyFrom(r);
    }
    _refsByItem = null;
    if (selectedListId != null && listById(selectedListId) == null) {
      selectedListId = null;
    }
    notifyListeners();
  }

  int _now() => _clock().millisecondsSinceEpoch;

  /// Exécute [work] pour le compte de la synchronisation : l'écran est mis
  /// à jour au plus toutes les 300 ms (et non à chaque tâche), et les
  /// modifications ne comptent pas comme celles de l'utilisateur.
  Future<T> batch<T>(Future<T> Function() work) {
    if (Zone.current[#synchro] != true) _outerZone = Zone.current;
    return runZoned(() => batchUser(work), zoneValues: {#synchro: true});
  }

  /// Zone d'où la synchronisation a été lancée : les écouteurs (IA, écrans)
  /// y sont appelés, pour que leurs propres modifications ne passent pas
  /// pour celles de la synchronisation.
  Zone _outerZone = Zone.root;

  /// Regroupe des modifications de l'utilisateur en une mise à jour de
  /// l'écran.
  Future<T> batchUser<T>(Future<T> Function() work) async {
    _batches++;
    try {
      return await work();
    } finally {
      _batches--;
      if (_batches == 0) _flushNotify();
    }
  }

  int _batches = 0;
  Timer? _notifyTimer;

  /// Nombre de modifications faites hors synchronisation : dit au
  /// contrôleur de synchronisation s'il y a du nouveau à envoyer.
  int userRevision = 0;

  void _flushNotify() {
    if (_notifyTimer == null) return;
    _notifyTimer!.cancel();
    _notifyTimer = null;
    _outerZone.run(_notify);
  }

  void _notify() => super.notifyListeners();

  @override
  void notifyListeners() {
    if (Zone.current[#synchro] != true) {
      userRevision++;
    } else if (_batches > 0) {
      _notifyTimer ??= Timer(const Duration(milliseconds: 300), _flushNotify);
      return;
    }
    _notify();
  }

  @override
  void dispose() {
    _notifyTimer?.cancel();
    super.dispose();
  }

  // -------------------------------------------------------------- Supports

  /// Support où vont les nouvelles tâches en mode combiné ; `null` : le
  /// stockage principal (ou cet appareil).
  String? newTaskSupport;

  Map<String, List<SupportRef>>? _refsByItem;

  List<SupportRef> get refs => _refs.values.toList();

  SupportRef? refOf(String support, String itemId) =>
      _refs[refId(support, itemId)];

  static String refId(String support, String itemId) =>
      const Uuid().v5(Namespace.url.value, 'taches-memos:$support|$itemId');

  /// Supports où se trouve la tâche (vide : stockage principal seulement).
  List<String> supportsOf(String itemId) {
    final all = _refsByItem ??= () {
      final m = <String, List<SupportRef>>{};
      for (final r in _refs.values) {
        m.putIfAbsent(r.itemId, () => []).add(r);
      }
      return m;
    }();
    return [
      for (final r in all[itemId] ?? const <SupportRef>[])
        if (!r.deleted) r.support,
    ]..sort();
  }

  /// Élément, même supprimé.
  Item? anyItemById(String id) => _items[id];

  /// Listes, supprimées comprises.
  TaskList? anyListById(String id) => _lists[id];

  /// Tous les éléments, supprimés compris.
  Iterable<Item> get everyItem => _items.values;

  /// Crée ou modifie l'association d'une tâche avec un support.
  Future<SupportRef> setRef(
    String support,
    String itemId,
    RefState refState, {
    String? remoteId,
    bool deleted = false,
  }) async {
    final id = refId(support, itemId);
    final now = _now();
    var r = _refs[id];
    if (r == null) {
      r = _refs[id] = SupportRef(
        id: id,
        support: support,
        itemId: itemId,
        state: refState,
        remoteId: remoteId,
        createdAt: now,
        updatedAt: now,
        updatedBy: deviceId,
        deleted: deleted,
      );
    } else {
      r
        ..state = refState
        ..remoteId = remoteId ?? r.remoteId
        ..deleted = deleted;
      if (refState == RefState.claim) r.createdAt = now;
      _touch(r);
    }
    _refsByItem = null;
    await _db.saveRef(r);
    notifyListeners();
    return r;
  }

  /// Ajoute une tâche reçue d'un service.
  Future<Item> addReceived(Item item) async {
    _items[item.id] = item;
    await _saveItem(item, null);
    notifyListeners();
    return item;
  }

  /// Ajoute une liste reçue d'un service, avec un identifiant déduit de
  /// celui du service (le même sur tous les appareils).
  Future<TaskList> addReceivedList(String id, String name) async {
    final now = _now();
    final all = lists;
    final list = TaskList(
      id: _lists.containsKey(id) ? _uuid.v4() : id,
      name: name.trim(),
      position: all.isEmpty ? 0 : all.map((l) => l.position).reduce(_max) + 1,
      createdAt: now,
      updatedAt: now,
      updatedBy: deviceId,
    );
    _lists[list.id] = list;
    await _db.saveList(list);
    notifyListeners();
    return list;
  }

  /// [duplicate] et [keep] sont la même tâche, reçue deux fois : les liens
  /// et dépendances passent à [keep], [duplicate] est supprimé.
  Future<void> absorb(Item keep, Item duplicate) async {
    for (final other in linkedItems(duplicate)) {
      if (other.id != keep.id) await link(keep, other);
    }
    for (final d in dependenciesOf(duplicate)) {
      if (d.id != keep.id) await addDependency(keep, d, origine: 'synchro');
    }
    for (final d in dependentsOf(duplicate)) {
      if (d.id != keep.id) await addDependency(d, keep, origine: 'synchro');
    }
    await deleteItem(duplicate);
  }

  /// Copie [item] sous un nouvel identifiant (liens et dépendances
  /// compris) et supprime l'original : changement de stockage.
  Future<Item> cloneAndRemove(Item item) async {
    final now = _now();
    final copy = Item.fromMap({
      ...item.toMap(),
      'id': _uuid.v4(),
      'updated_at': now,
      'updated_by': deviceId,
    });
    _items[copy.id] = copy;
    await _saveItem(copy, null);
    await absorb(copy, item);
    return copy;
  }

  /// Nouvelle tâche : elle va dans le support choisi. [like] : tâche dont
  /// elle est issue (« Scinder »), dont elle garde les supports.
  Future<void> _assignSupport(Item item, {Item? like}) async {
    if (!item.isTask) return;
    final targets = like != null ? supportsOf(like.id) : [?newTaskSupport];
    for (final s in targets) {
      await setRef(s, item.id, RefState.claim);
    }
  }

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

  String get selectedListName =>
      planned ? tr('Planifié') : listById(selectedListId)?.name ?? tr('Tout');

  void selectList(String? id) {
    planned = false;
    selectedListId = listById(id)?.id;
    notifyListeners();
  }

  void selectPlanned() {
    planned = true;
    selectedListId = null;
    notifyListeners();
  }

  /// Nombre de tâches à faire qui ont une échéance (vue « Planifié »).
  int get plannedCount => _items.values
      .where((i) => !i.deleted && i.isTask && !i.done && i.dueDate != null)
      .length;

  /// Période d'une tâche datée dans la vue « Planifié ».
  static PlannedPeriod plannedPeriod(String dueDate, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime.parse(dueDate);
    final days = DateTime(
      due.year,
      due.month,
      due.day,
    ).difference(today).inDays;
    if (days < 0) return PlannedPeriod.overdue;
    if (days == 0) return PlannedPeriod.today;
    if (days == 1) return PlannedPeriod.tomorrow;
    // Jusqu'au dimanche de la semaine en cours.
    if (days <= DateTime.sunday - today.weekday) return PlannedPeriod.thisWeek;
    return PlannedPeriod.later;
  }

  Future<TaskList> createList(String name, {bool select = true}) async {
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
    if (select) {
      selectedListId = list.id;
      planned = false;
    }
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

  /// Nombre de tâches ouvertes d'une liste (`null` : toutes les listes).
  int openTaskCount(String? listId) => _items.values
      .where(
        (i) =>
            !i.deleted &&
            i.isTask &&
            !i.done &&
            (listId == null || i.listId == listId),
      )
      .length;

  /// Nombre de tâches terminées d'une liste (`null` : toutes les listes).
  int doneTaskCount(String? listId) => _items.values
      .where(
        (i) =>
            !i.deleted &&
            i.isTask &&
            i.done &&
            (listId == null || i.listId == listId),
      )
      .length;

  int memoCount(String? listId) => _items.values
      .where(
        (i) =>
            !i.deleted &&
            i.kind == ItemKind.memo &&
            (listId == null || i.listId == listId),
      )
      .length;

  /// Clés des titres de tous les éléments (toutes listes, terminés
  /// compris), pour repérer les doublons à l'import.
  Set<String> get importTitleKeys => {
    for (final i in _items.values)
      if (!i.deleted) importTitleKey(i.title),
  };

  Iterable<Item> get _visibleItems => _items.values.where(
    (i) =>
        !i.deleted &&
        (planned
            // Planifié : tâches datées ; les mémos de toutes les listes.
            ? (!i.isTask ||
                  (i.dueDate != null &&
                      (plannedFilter == null ||
                          plannedPeriod(i.dueDate!, _clock()) ==
                              plannedFilter)))
            : (selectedListId == null || i.listId == selectedListId)),
  );

  /// Tâches non terminées de la liste affichée, dans l'ordre choisi.
  List<Item> get openTasks {
    final today = _clock();
    final result = _visibleItems.where((i) => i.isTask && !i.done).toList();
    if (planned) {
      // Par date, puis par priorité le même jour.
      result.sort((a, b) {
        final d = a.dueDate!.compareTo(b.dueDate!);
        return d != 0 ? d : comparePriority(a, b, today);
      });
    } else if (taskSort == TaskSort.priority) {
      // Les tâches bloquées par une autre tâche non terminée passent après.
      final blocked = {for (final t in result) t.id: isBlocked(t)};
      result.sort((a, b) {
        final ba = blocked[a.id]! ? 1 : 0;
        final bb = blocked[b.id]! ? 1 : 0;
        return ba != bb ? ba - bb : comparePriority(a, b, today);
      });
    } else {
      result.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    return result;
  }

  /// Tâches non terminées de toutes les listes, quelle que soit la vue
  /// affichée, par priorité. Pour l'IA : avec [openTasks], les tâches des
  /// listes non affichées n'étaient ni analysées ni connues.
  List<Item> get allOpenTasks {
    final today = _clock();
    return _items.values
        .where((i) => !i.deleted && i.isTask && !i.done)
        .toList()
      ..sort((a, b) => comparePriority(a, b, today));
  }

  /// Tâches sans liste, à faire ou terminées depuis moins de [days] jours :
  /// ce que l'IA regarde pour proposer des listes (les tâches faites
  /// montrent ce qui revient souvent).
  List<Item> unlistedTasks({int days = 60}) {
    final depuis = _now() - Duration(days: days).inMilliseconds;
    return [
      ...allOpenTasks.where((i) => listById(i.listId) == null),
      ..._items.values.where(
        (i) =>
            !i.deleted &&
            i.isTask &&
            i.done &&
            (i.completedAt ?? 0) >= depuis &&
            listById(i.listId) == null,
      ),
    ];
  }

  /// Titres de quelques tâches de la liste [listId], en exemple.
  List<String> sampleTitles(String listId, [int max = 4]) => _items.values
      .where((i) => !i.deleted && i.isTask && i.listId == listId)
      .map((i) => i.title)
      .take(max)
      .toList();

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

  // ------------------------------------------------------------- Filtre

  /// Mot-clé recherché dans le titre et le texte (sans tenir compte des
  /// majuscules ni des accents ; plusieurs mots : tous doivent y être).
  String filterText = '';

  /// Niveaux d'importance retenus (vide : tous). Ne s'applique qu'aux
  /// tâches : les mémos n'ont pas d'importance.
  final Set<Importance> filterImportance = {};

  /// Barre de filtre ouverte (téléphone).
  bool filterOpen = false;

  bool get filterActive =>
      filterText.trim().isNotEmpty || filterImportance.isNotEmpty;

  void setFilterText(String text) {
    if (text == filterText) return;
    if (filterText.trim().isEmpty && text.trim().isNotEmpty) {
      UsageJournal.log('recherche');
    }
    filterText = text;
    notifyListeners();
  }

  void toggleFilterImportance(Importance level) {
    if (!filterImportance.remove(level)) filterImportance.add(level);
    UsageJournal.log('filtre', {
      'importances': [for (final i in filterImportance) i.name],
    });
    notifyListeners();
  }

  void setFilterOpen(bool open) {
    filterOpen = open;
    if (!open) {
      filterText = '';
      filterImportance.clear();
    }
    notifyListeners();
  }

  void clearFilter() {
    filterText = '';
    filterImportance.clear();
    notifyListeners();
  }

  bool matchesFilter(Item i) {
    if (i.isTask &&
        filterImportance.isNotEmpty &&
        !filterImportance.contains(i.importance)) {
      return false;
    }
    final words = foldText(filterText).split(' ')
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return true;
    final hay = foldText(
      '${i.title} ${i.body} ${i.steps.map((s) => s.title).join(' ')}',
    );
    return words.every(hay.contains);
  }

  /// Minuscules sans accents, espaces simplifiés.
  static String foldText(String s) {
    const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      final k = from.indexOf(c);
      b.write(
        c == 'œ'
            ? 'oe'
            : c == 'æ'
            ? 'ae'
            : k < 0
            ? c
            : to[k],
      );
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Listes affichées, filtre appliqué.
  List<Item> get shownOpenTasks => openTasks.where(matchesFilter).toList();
  List<Item> get shownCompletedTasks =>
      completedTasks.where(matchesFilter).toList();
  List<Item> get shownMemos => memos.where(matchesFilter).toList();

  /// Éléments créés ici par l'utilisateur (saisie, import, tâche scindée)
  /// depuis le lancement ; pas ceux reçus par la synchronisation.
  final addedHere = <String>{};

  Future<Item> addItem(
    ItemKind kind,
    String title, {
    String body = '',
    String? dueDate,
  }) async {
    final now = _now();
    final item = Item(
      id: _uuid.v4(),
      kind: kind,
      listId: selectedListId,
      title: title.trim(),
      body: body,
      dueDate: dueDate,
      createdAt: now,
      updatedAt: now,
      updatedBy: deviceId,
    );
    _items[item.id] = item;
    addedHere.add(item.id);
    await _saveItem(item, null);
    await _assignSupport(item);
    UsageJournal.log('creation', {
      'id': item.id,
      'type': kind.name,
      'titre': item.title,
      if (body.isNotEmpty) 'note_car': body.length,
    });
    notifyListeners();
    return item;
  }

  /// Applique [change] à l'élément puis l'enregistre. [origine] dit qui
  /// modifie, pour le journal d'utilisation : `utilisateur`, `ia` (analyse
  /// de fond) ou `ia_acceptee` (suggestion acceptée).
  Future<void> updateItem(
    Item item,
    void Function(Item) change, {
    String origine = 'utilisateur',
  }) async {
    await _changeAndLog(item, change, origine: origine);
    notifyListeners();
  }

  /// Applique [change], enregistre l'élément et note au journal les champs
  /// changés (événement « modif »).
  Future<void> _changeAndLog(
    Item item,
    void Function(Item) change, {
    required String origine,
    bool groupe = false,
  }) async {
    final before = _journalFields(item);
    final row = item.toMap();
    change(item);
    await _saveItem(item, row);
    final after = _journalFields(item);
    final changed = <String, Object?>{
      for (final k in after.keys)
        if (before[k] != after[k]) k: [before[k], after[k]],
    };
    if (changed.isNotEmpty) {
      UsageJournal.log('modif', {
        'id': item.id,
        'origine': origine,
        if (groupe) 'selection': true,
        'titre': item.title,
        'ia_analysee': analyzedByAi(item.id),
        'champs': changed,
      });
    }
  }

  /// Champs suivis par le journal d'utilisation (corrections de l'IA).
  static Map<String, Object?> _journalFields(Item i) => {
    'titre': i.title,
    'echeance': i.dueDate,
    'importance': i.importance.name,
    'duree': i.estimateMinutes,
    'terminee': i.done,
    'liste': i.listId,
    'type': i.kind.name,
    'note_car': i.body.length,
    'etapes': i.steps.length,
    'rappels': i.reminders?.rules.length ?? 0,
  };

  Future<void> toggleDone(Item item) => updateItem(item, (i) {
    i.done = !i.done;
    i.completedAt = i.done ? _now() : null;
  });

  /// Supprime un élément. Le résultat permet d'annuler ([undoDelete]).
  Future<DeletedBatch> deleteItem(Item item) => deleteItems([item]);

  /// Scinde [task] en tâches séparées ([titles]) : même liste, même
  /// échéance, importance et rappels, liens repris ; l'original est supprimé (le
  /// résultat permet d'annuler). Les nouvelles tâches sont ensuite
  /// analysées par l'IA comme toute nouvelle tâche.
  Future<(List<Item>, DeletedBatch)> splitIntoTasks(
    Item task,
    List<String> titles,
  ) async {
    final created = <Item>[];
    for (final t in titles) {
      final now = _now();
      final item =
          Item(
              id: _uuid.v4(),
              kind: ItemKind.task,
              listId: task.listId,
              title: t.trim(),
              createdAt: now,
              updatedAt: now,
              updatedBy: deviceId,
            )
            ..dueDate = task.dueDate
            ..importance = task.importance
            ..reminders = task.reminders;
      _items[item.id] = item;
      addedHere.add(item.id);
      await _saveItem(item, null);
      await _assignSupport(item, like: task);
      created.add(item);
      for (final other in linkedItems(task)) {
        await link(item, other);
      }
    }
    final batch = await deleteItems([task]);
    return (created, batch);
  }

  /// Supprime plusieurs éléments d'un coup (sélection multiple).
  Future<DeletedBatch> deleteItems(Iterable<Item> items) async {
    final batch = DeletedBatch._();
    for (final item in items.toList()) {
      if (item.deleted) continue;
      await _deleteItem(item, batch);
    }
    UsageJournal.log('suppression', {
      'ids': [for (final i in batch.items) i.id],
    });
    notifyListeners();
    return batch;
  }

  /// Annule une suppression : éléments, liens, dépendances et suggestions
  /// supprimés avec eux reviennent.
  Future<void> undoDelete(DeletedBatch batch) async {
    UsageJournal.log('annulation_suppression', {'n': batch.items.length});
    for (final item in batch.items) {
      final row = item.toMap();
      item.deleted = false;
      await _saveItem(item, row);
    }
    for (final link in batch.links) {
      link.deleted = false;
      _touch(link);
      await _db.saveLink(link);
    }
    for (final d in batch.deps) {
      d.deleted = false;
      _touch(d);
      await _db.saveDep(d);
    }
    for (final sug in batch.suggestions) {
      sug.deleted = false;
      _touch(sug);
      await _db.saveSuggestion(sug);
    }
    notifyListeners();
  }

  Future<void> _deleteItem(Item item, [DeletedBatch? batch]) async {
    final row = item.toMap();
    item.deleted = true;
    await _saveItem(item, row);
    batch?.items.add(item);
    for (final link
        in _activeLinks.where((l) => l.involves(item.id)).toList()) {
      link.deleted = true;
      _touch(link);
      await _db.saveLink(link);
      batch?.links.add(link);
    }
    for (final d
        in _activeDeps
            .where((d) => d.taskId == item.id || d.dependsOnId == item.id)
            .toList()) {
      d.deleted = true;
      _touch(d);
      await _db.saveDep(d);
      batch?.deps.add(d);
    }
    final sug = _suggestions[item.id];
    if (sug != null && !sug.deleted) {
      sug.deleted = true;
      _touch(sug);
      await _db.saveSuggestion(sug);
      batch?.suggestions.add(sug);
    }
  }

  /// Modifie plusieurs éléments d'un coup (sélection multiple).
  Future<void> updateItems(
    Iterable<Item> items,
    void Function(Item) change,
  ) async {
    // Journal : chaque élément modifié est noté, comme une modification
    // une à une (21-22/12/2026 : les échéances changées par la barre de
    // sélection n'apparaissaient pas, la pertinence de l'IA était
    // surestimée).
    for (final item in items.toList()) {
      await _changeAndLog(item, change, origine: 'utilisateur', groupe: true);
    }
    notifyListeners();
  }

  /// Marque plusieurs tâches terminées (ou toutes à faire si elles le sont
  /// déjà toutes).
  Future<void> setDone(Iterable<Item> items, bool done) =>
      updateItems(items.where((i) => i.isTask), (i) {
        if (i.done == done) return;
        i.done = done;
        i.completedAt = done ? _now() : null;
      });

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
    addedHere.add(created.id);
    await _saveItem(created, null);
    await _assignSupport(created);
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
        steps: c.kind == ItemKind.task
            ? [
                for (final s in c.steps)
                  TaskStep(id: _uuid.v4(), title: s.title, done: s.done),
              ]
            : null,
        createdAt: now + count,
        updatedAt: now,
        updatedBy: deviceId,
      );
      _items[item.id] = item;
      addedHere.add(item.id);
      await _saveItem(item, null);
      await _assignSupport(item);
      count++;
    }
    UsageJournal.log('import', {
      'proposes': candidates.length,
      'ajoutes': count,
      'taches': candidates
          .where((c) => c.include && c.kind == ItemKind.task)
          .length,
    });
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

  // ------------------------------------------------- Scinder, fusionner

  /// « Scinder » : crée une tâche par étape dans la même liste, chaque
  /// étape dépendant de la précédente. La tâche d'origine reste et dépend de
  /// la dernière étape (elle sera débloquée quand tout sera fait).
  Future<List<Item>> splitTask(Item task, List<String> steps) async {
    final created = <Item>[];
    final keep = selectedListId;
    selectedListId = task.listId;
    try {
      for (final step in steps) {
        final t = await addItem(ItemKind.task, step);
        if (created.isNotEmpty) await addDependency(t, created.last);
        created.add(t);
      }
    } finally {
      selectedListId = keep;
    }
    if (created.isNotEmpty) await addDependency(task, created.last);
    notifyListeners();
    return created;
  }

  // ------------------------------------------------------------- Étapes

  Future<TaskStep?> addStep(Item task, String title) async {
    final t = title.trim();
    if (t.isEmpty) return null;
    final step = TaskStep(id: _uuid.v4(), title: t);
    await updateItem(task, (i) => i.steps = [...i.steps, step]);
    return step;
  }

  /// Ajoute plusieurs étapes d'un coup (découpage proposé par l'IA).
  Future<void> addSteps(Item task, List<String> titles) => updateItem(
    task,
    (i) => i.steps = [
      ...i.steps,
      for (final t in titles)
        if (t.trim().isNotEmpty) TaskStep(id: _uuid.v4(), title: t.trim()),
    ],
  );

  Future<void> toggleStep(Item task, String stepId) => updateItem(task, (i) {
    for (final s in i.steps) {
      if (s.id == stepId) s.done = !s.done;
    }
  });

  Future<void> renameStep(Item task, String stepId, String title) {
    final t = title.trim();
    if (t.isEmpty) return removeStep(task, stepId);
    return updateItem(task, (i) {
      for (final s in i.steps) {
        if (s.id == stepId) s.title = t;
      }
    });
  }

  Future<void> removeStep(Item task, String stepId) => updateItem(
    task,
    (i) => i.steps = [
      for (final s in i.steps)
        if (s.id != stepId) s,
    ],
  );

  /// Déplace l'étape d'indice [from] pour qu'elle finisse à l'indice [to].
  Future<void> moveStep(Item task, int from, int to) => updateItem(task, (i) {
    final list = [...i.steps];
    final s = list.removeAt(from);
    list.insert(to.clamp(0, list.length), s);
    i.steps = list;
  });

  /// Éléments de même nature que [item], pour une fusion.
  List<Item> mergeCandidates(Item item, String query) {
    final q = query.trim().toLowerCase();
    return _items.values
        .where(
          (i) =>
              !i.deleted &&
              i.id != item.id &&
              i.kind == item.kind &&
              !(i.isTask && i.done) &&
              (q.isEmpty || i.title.toLowerCase().contains(q)),
        )
        .toList()
      ..sort((a, b) => a.title.compareTo(b.title));
  }

  /// « Fusionner » : [keep] prend le titre et le texte fusionnés, récupère
  /// les liens et dépendances de [remove], qui est supprimé.
  Future<void> mergeItems(
    Item keep,
    Item remove, {
    required String title,
    required String body,
  }) async {
    for (final other in linkedItems(remove)) {
      if (other.id != keep.id) await link(keep, other);
    }
    for (final d in dependenciesOf(remove)) {
      if (d.id != keep.id) await addDependency(keep, d);
    }
    for (final d in dependentsOf(remove)) {
      if (d.id != keep.id) await addDependency(d, keep);
    }
    await updateItem(keep, (i) {
      i.title = title;
      i.body = body;
      if (remove.isTask && i.isTask) {
        i.dueDate = _earliest(i.dueDate, remove.dueDate);
        if (remove.importance.value > i.importance.value) {
          i.importance = remove.importance;
        }
        if (remove.estimateMinutes != null) {
          i.estimateMinutes =
              (i.estimateMinutes ?? 0) + remove.estimateMinutes!;
        }
      }
    });
    await deleteItem(remove);
  }

  static String? _earliest(String? a, String? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.compareTo(b) <= 0 ? a : b;
  }

  // ---------------------------------------------------------- Dépendances

  Iterable<Dependency> get _activeDeps => _deps.values.where((d) => !d.deleted);

  /// Tâches dont [task] dépend (à faire avant elle).
  List<Item> dependenciesOf(Item task) => _activeDeps
      .where((d) => d.taskId == task.id)
      .map((d) => itemById(d.dependsOnId))
      .whereType<Item>()
      .toList();

  /// Tâches qui dépendent de [task].
  List<Item> dependentsOf(Item task) => _activeDeps
      .where((d) => d.dependsOnId == task.id)
      .map((d) => itemById(d.taskId))
      .whereType<Item>()
      .toList();

  /// Vrai si une tâche dont [task] dépend n'est pas terminée.
  bool isBlocked(Item task) => blockersOf(task).isNotEmpty;

  /// Tâches non terminées dont [task] dépend. Un élément devenu mémo ne
  /// bloque plus : un mémo ne peut pas être terminé.
  List<Item> blockersOf(Item task) =>
      dependenciesOf(task).where((t) => t.isTask && !t.done).toList();

  /// Vrai si ajouter « [task] dépend de [dependsOn] » créerait un cycle.
  bool wouldCreateCycle(Item task, Item dependsOn) {
    if (task.id == dependsOn.id) return true;
    final seen = <String>{};
    final stack = [dependsOn.id];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (id == task.id) return true;
      if (!seen.add(id)) continue;
      stack.addAll(
        _activeDeps.where((d) => d.taskId == id).map((d) => d.dependsOnId),
      );
    }
    return false;
  }

  /// Ajoute « [task] dépend de [dependsOn] ». Renvoie `false` (sans rien
  /// changer) si cela créerait un cycle ou si ce ne sont pas deux tâches.
  Future<bool> addDependency(
    Item task,
    Item dependsOn, {
    String origine = 'utilisateur',
  }) async {
    if (!task.isTask || !dependsOn.isTask) return false;
    if (wouldCreateCycle(task, dependsOn)) return false;
    UsageJournal.log('dependance', {
      'action': 'ajout',
      'origine': origine,
      'tache': task.title,
      'depend_de': dependsOn.title,
    });
    Dependency? existing;
    for (final d in _deps.values) {
      if (d.taskId == task.id && d.dependsOnId == dependsOn.id) existing = d;
    }
    if (existing != null) {
      if (!existing.deleted) return true;
      existing.deleted = false;
      _touch(existing);
      await _db.saveDep(existing);
    } else {
      final now = _now();
      final d = Dependency(
        id: _uuid.v4(),
        taskId: task.id,
        dependsOnId: dependsOn.id,
        createdAt: now,
        updatedAt: now,
        updatedBy: deviceId,
      );
      _deps[d.id] = d;
      await _db.saveDep(d);
    }
    notifyListeners();
    return true;
  }

  Future<void> removeDependency(Item task, Item dependsOn) async {
    UsageJournal.log('dependance', {
      'action': 'retrait',
      'tache': task.title,
      'depend_de': dependsOn.title,
    });
    for (final d in _activeDeps.toList()) {
      if (d.taskId == task.id && d.dependsOnId == dependsOn.id) {
        d.deleted = true;
        _touch(d);
        await _db.saveDep(d);
      }
    }
    notifyListeners();
  }

  /// Tâches qu'on peut ajouter comme dépendance de [task].
  List<Item> dependencyCandidates(Item task, String query) {
    final q = query.trim().toLowerCase();
    final current = dependenciesOf(task).map((i) => i.id).toSet();
    return _items.values
        .where(
          (i) =>
              !i.deleted &&
              i.isTask &&
              !i.done &&
              !current.contains(i.id) &&
              !wouldCreateCycle(task, i) &&
              (q.isEmpty || i.title.toLowerCase().contains(q)),
        )
        .toList()
      ..sort((a, b) => a.title.compareTo(b.title));
  }

  // ---------------------------------------------------------- Suggestions

  /// Suggestion en attente pour une tâche ouverte (JSON), ou `null`.
  String? suggestionFor(String taskId) {
    final s = _suggestions[taskId];
    if (s == null || s.deleted) return null;
    final task = itemById(taskId);
    if (task == null || !task.isTask || task.done) return null;
    return s.data;
  }

  /// Vrai si une suggestion a déjà été enregistrée pour cette tâche, même
  /// appliquée ou ignorée depuis.
  bool hasSuggestionRecord(String taskId) => _suggestions.containsKey(taskId);

  /// Vrai si la tâche a été analysée par l'IA de fond depuis la 0.2.2
  /// (marque « v » ≥ 2 dans la suggestion enregistrée). Les analyses plus
  /// anciennes (0.1.0 à 0.2.1) ne remplissaient pas tous les champs : ces
  /// tâches sont analysées à nouveau, une fois.
  bool analyzedByAi(String taskId) {
    final s = _suggestions[taskId];
    if (s == null) return false;
    try {
      final j = jsonDecode(s.data);
      return j is Map && j['v'] is int && (j['v'] as int) >= 2;
    } catch (_) {
      return false;
    }
  }

  /// Marque la tâche comme analysée par l'IA de fond (voir [analyzedByAi]),
  /// sans changer ce qui est proposé.
  Future<void> markAiAnalyzed(
    String taskId, {
    Map<String, Object?>? note,
  }) async {
    final cur = _suggestions[taskId];
    Map<String, dynamic> j = {};
    if (cur != null) {
      try {
        final d = jsonDecode(cur.data);
        if (d is Map<String, dynamic>) j = d;
      } catch (_) {}
    }
    j['v'] = 2;
    if (note != null) j['note'] = note;
    if (cur != null) {
      cur.data = jsonEncode(j);
      _touch(cur);
      await _db.saveSuggestion(cur);
    } else {
      final now = _now();
      final s = StoredSuggestion(
        id: taskId,
        data: jsonEncode(j),
        createdAt: now,
        updatedAt: now,
        updatedBy: deviceId,
        deleted: true,
      );
      _suggestions[taskId] = s;
      await _db.saveSuggestion(s);
    }
    notifyListeners();
  }

  /// Enregistre une suggestion ([data] en JSON). Avec `data == null`, la
  /// tâche est seulement marquée comme analysée (rien à proposer).
  Future<void> saveSuggestion(String taskId, String? data) async {
    final cur = _suggestions[taskId];
    if (cur != null) {
      cur
        ..data = data ?? cur.data
        ..deleted = data == null;
      _touch(cur);
      await _db.saveSuggestion(cur);
    } else {
      final now = _now();
      final s = StoredSuggestion(
        id: taskId,
        data: data ?? '{}',
        createdAt: now,
        updatedAt: now,
        updatedBy: deviceId,
        deleted: data == null,
      );
      _suggestions[taskId] = s;
      await _db.saveSuggestion(s);
    }
    notifyListeners();
  }

  /// Enregistrement libre de l'IA rangé avec les suggestions (et donc
  /// synchronisé avec elles) sous [id], qui n'est pas celui d'une tâche.
  Map<String, dynamic> aiRecord(String id) => _aiJson(id);

  Future<void> saveAiRecord(String id, Map<String, Object?> data) =>
      saveSuggestion(id, jsonEncode(data));

  Map<String, dynamic> _aiJson(String id) {
    final s = _suggestions[id];
    if (s == null) return {};
    try {
      final d = jsonDecode(s.data);
      return d is Map<String, dynamic> ? d : {};
    } catch (_) {
      return {};
    }
  }

  /// Ce que l'IA a décidé pour une tâche (explication, premier pas, valeurs
  /// posées), gardé après l'application. Vide si rien.
  Map<String, dynamic> aiNote(String taskId) {
    final n = _aiJson(taskId)['note'];
    return n is Map<String, dynamic> ? n : {};
  }

  Future<void> saveAiNote(String taskId, Map<String, Object?> note) async {
    final cur = _suggestions[taskId];
    if (cur == null) return;
    cur.data = jsonEncode({..._aiJson(taskId), 'note': note});
    _touch(cur);
    await _db.saveSuggestion(cur);
    notifyListeners();
  }

  /// Retire la suggestion d'une tâche (appliquée ou ignorée).
  Future<void> clearSuggestion(String taskId) async {
    final s = _suggestions[taskId];
    if (s == null || s.deleted) return;
    s.deleted = true;
    _touch(s);
    await _db.saveSuggestion(s);
    notifyListeners();
  }

  // ---------------------------------------------------------------- Divers

  /// Écrit un élément (voir [AppDatabase.writeItem]) et reporte en mémoire
  /// la ligne écrite. [before] : l'élément avant la modification, `null`
  /// pour un nouvel élément.
  Future<void> _saveItem(Item item, Map<String, Object?>? before) async {
    final row = await _db.writeItem(
      item,
      before: before,
      now: _now(),
      device: deviceId,
    );
    item.copyFrom(Item.fromMap(row));
  }

  void _touch(Object record) {
    // Au moins 1 ms après la version connue : une horloge en retard sur
    // celle d'un autre appareil ne fait pas perdre la modification.
    final known = switch (record) {
      TaskList l => l.updatedAt,
      Item i => i.updatedAt,
      Link l => l.updatedAt,
      Dependency d => d.updatedAt,
      StoredSuggestion s => s.updatedAt,
      SupportRef r => r.updatedAt,
      _ => 0,
    };
    final clock = _now();
    final now = clock > known ? clock : known + 1;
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
      case Dependency d:
        d
          ..updatedAt = now
          ..updatedBy = deviceId;
      case StoredSuggestion s:
        s
          ..updatedAt = now
          ..updatedBy = deviceId;
      case SupportRef r:
        r
          ..updatedAt = now
          ..updatedBy = deviceId;
    }
  }

  static int _max(int a, int b) => a > b ? a : b;
}

/// Ce qu'une suppression a retiré, pour pouvoir l'annuler.
class DeletedBatch {
  DeletedBatch._();

  final List<Item> items = [];
  final List<Link> links = [];
  final List<Dependency> deps = [];
  final List<StoredSuggestion> suggestions = [];

  bool get isEmpty => items.isEmpty;
}
