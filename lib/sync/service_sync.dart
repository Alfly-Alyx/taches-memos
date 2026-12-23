import 'package:uuid/uuid.dart';

import '../data/database.dart';
import '../import/text_import.dart' show importTitleKey;
import '../model/models.dart';
import '../services/task_service.dart';
import '../state/app_state.dart';

/// Bilan d'un échange avec un service de tâches.
class ServiceReport {
  /// Créations, modifications et suppressions faites sur le service.
  int sent = 0;

  /// Créations, modifications et suppressions reçues du service.
  int received = 0;

  /// Suppressions reçues mais pas appliquées : trop nombreuses d'un coup
  /// pour ne pas demander confirmation.
  int heldDeletions = 0;

  /// Tâches que le service a refusées : titre → raison.
  final Map<String, Object> failures = {};

  bool get quiet => sent == 0 && received == 0;
}

/// Synchronise les tâches de l'appli avec un service (Todoist, CalDAV…).
///
/// Pour chaque tâche commune, la dernière version sur laquelle les deux
/// côtés étaient d'accord (« base ») est gardée : elle dit de quel côté
/// chaque champ a changé. Changé d'un seul côté, il est recopié de l'autre ;
/// changé des deux, la modification la plus récente l'emporte. Une
/// suppression d'un côté supprime de l'autre.
class ServiceSync {
  ServiceSync({
    required this.db,
    required this.state,
    required this.service,
    required this.support,
    required this.mirrorAll,
    this.allowMassDeletion = false,
  });

  final AppDatabase db;
  final AppState state;
  final TaskService service;

  /// Clé du support.
  final String support;

  /// Toutes les tâches vont dans ce service (support seul ou mode cloné) ;
  /// sinon seulement celles qui lui sont attribuées (mode combiné).
  final bool mirrorAll;

  /// L'utilisateur a confirmé une suppression en nombre.
  final bool allowMassDeletion;

  static const _uuid = Uuid();

  late RemoteSnapshot _snap;
  late Map<String, Map<String, int>> _times;

  /// Correspondance des listes : locale → distante, et l'inverse.
  final _listOut = <String, String>{};
  final _listIn = <String, String>{};

  /// Correspondance des tâches : locale → distante, et l'inverse.
  final _rows = <String, ({String remoteId, TaskData? base})>{};
  final _byRemote = <String, String>{};
  final _report = ServiceReport();

  /// Identifiant local déduit de celui du service : deux appareils qui
  /// reçoivent la même tâche lui donnent le même.
  String _derivedId(String kind, String remoteId) =>
      _uuid.v5(Namespace.url.value, 'taches-memos:$support:$kind:$remoteId');

  /// À faire AVANT d'envoyer les modifications au stockage principal :
  /// réserve la création des tâches qui doivent aller dans ce service, pour
  /// qu'un autre appareil relié au même compte ne les crée pas aussi.
  static Future<void> claim(
    AppState state,
    String support, {
    required bool mirrorAll,
  }) => state.batch(() async {
    for (final item in state.everyItem.toList()) {
      if (item.deleted || !item.isTask) continue;
      final r = state.refOf(support, item.id);
      if (r == null || r.deleted) {
        // Les tâches déjà terminées ne sont pas recopiées.
        if (mirrorAll && !item.done) {
          await state.setRef(support, item.id, RefState.claim);
        }
      } else if (r.state == RefState.gone && item.updatedBy == state.deviceId) {
        // Suppression annulée sur cet appareil : à recréer.
        await state.setRef(support, item.id, RefState.claim);
      }
    }
  });

  Future<ServiceReport> run() async {
    _snap = await service.pull();
    return state.batch(() async {
      _times = await db.itemFieldTimes();
      await _syncLists();
      await _dropDuplicates();
      await _readRows();
      final remote = {for (final t in _snap.tasks) t.id: t};
      await _adoptUnknown(remote);
      await _syncKnown(remote);
      await _createClaimed();
      return _report;
    });
  }

  // ------------------------------------------------------------- Listes

  Future<void> _syncLists() async {
    final remote = {for (final l in _snap.lists) l.id: l};
    for (final m in await db.remoteStates(support, 'list')) {
      final r = remote[m.remoteId];
      final local = state.listById(m.localId);
      if (r == null || local == null) {
        await db.deleteRemoteState(support, 'list', m.localId);
        continue;
      }
      _mapList(local.id, r.id);
      if (r.id == _snap.defaultList || r.name == local.name) continue;
      if (r.name != m.base && r.name.trim().isNotEmpty) {
        await state.renameList(local.id, r.name);
        _report.received++;
      } else {
        await _guard(local.name, () async {
          await service.renameList(r.id, local.name);
          _report.sent++;
        });
      }
      await db.saveRemoteState(support, 'list', local.id, r.id, local.name);
    }
    // Listes de même nom des deux côtés : la même liste.
    for (final r in _snap.lists) {
      if (r.id == _snap.defaultList || _listIn.containsKey(r.id)) continue;
      final same = state.lists.where(
        (l) =>
            !_listOut.containsKey(l.id) &&
            AppState.foldText(l.name) == AppState.foldText(r.name),
      );
      if (same.isEmpty) continue;
      _mapList(same.first.id, r.id);
      await db.saveRemoteState(support, 'list', same.first.id, r.id, r.name);
    }
  }

  void _mapList(String local, String remote) {
    _listOut[local] = remote;
    // Liste impossible à créer sur le service : ses tâches y vont dans la
    // liste par défaut, mais l'inverse n'est pas vrai.
    if (remote != _snap.defaultList) _listIn[remote] = local;
  }

  /// Liste de l'appli pour une liste du service (créée au besoin).
  Future<String?> _localList(String? remote) async {
    if (remote == null || remote == _snap.defaultList) return null;
    final known = _listIn[remote];
    if (known != null && state.listById(known) != null) return known;
    final name = _snap.lists.where((l) => l.id == remote).firstOrNull?.name;
    if (name == null || name.trim().isEmpty) return null;
    final list = await state.addReceivedList(_derivedId('list', remote), name);
    _mapList(list.id, remote);
    await db.saveRemoteState(support, 'list', list.id, remote, name);
    return list.id;
  }

  /// Liste du service pour une liste de l'appli (créée au besoin).
  Future<String> _remoteList(String? local) async {
    final list = state.listById(local);
    if (list == null) return _snap.defaultList;
    final known = _listOut[list.id];
    if (known != null) return known;
    final created = await service.createList(list.name);
    final id = created?.id ?? _snap.defaultList;
    _mapList(list.id, id);
    await db.saveRemoteState(support, 'list', list.id, id, list.name);
    return id;
  }

  // ---------------------------------------------------- Correspondances

  Future<void> _readRows() async {
    for (final m in await db.remoteStates(support, 'task')) {
      _setRow(m.localId, m.remoteId, TaskData.decode(m.base));
    }
    // Tâches qu'un autre appareil a déjà créées ou reçues.
    for (final r in state.refs) {
      if (r.support != support || r.deleted || r.state != RefState.live) {
        continue;
      }
      final remoteId = r.remoteId;
      if (remoteId == null || _byRemote.containsKey(remoteId)) continue;
      final row = _rows[r.itemId];
      if (row == null) {
        _setRow(r.itemId, remoteId, null);
      } else if (!_snap.tasks.any((t) => t.id == row.remoteId)) {
        // Recréée ou déplacée par un autre appareil.
        _byRemote.remove(row.remoteId);
        _setRow(r.itemId, remoteId, null);
      }
    }
  }

  void _setRow(String local, String remote, TaskData? base) {
    _rows[local] = (remoteId: remote, base: base);
    _byRemote[remote] = local;
  }

  Future<void> _saveRow(String local, String remote, TaskData base) async {
    final old = _rows[local];
    if (old != null && old.remoteId != remote) _byRemote.remove(old.remoteId);
    _setRow(local, remote, base);
    await db.saveRemoteState(support, 'task', local, remote, base.encode());
    final r = state.refOf(support, local);
    if (r == null ||
        r.deleted ||
        r.state != RefState.live ||
        r.remoteId != remote) {
      await state.setRef(support, local, RefState.live, remoteId: remote);
    }
  }

  Future<void> _removeRow(String local) async {
    final old = _rows.remove(local);
    if (old != null) _byRemote.remove(old.remoteId);
    await db.deleteRemoteState(support, 'task', local);
  }

  /// Une même tâche du service reçue sous deux identifiants par deux
  /// appareils : une seule est gardée, la même partout.
  Future<void> _dropDuplicates() async {
    final byRemote = <String, List<SupportRef>>{};
    for (final r in state.refs) {
      if (r.support == support &&
          !r.deleted &&
          r.state == RefState.live &&
          r.remoteId != null &&
          state.itemById(r.itemId) != null) {
        byRemote.putIfAbsent(r.remoteId!, () => []).add(r);
      }
    }
    for (final e in byRemote.entries.where((e) => e.value.length > 1)) {
      final all = e.value
        ..sort((a, b) {
          final d = a.createdAt.compareTo(b.createdAt);
          return d != 0 ? d : a.itemId.compareTo(b.itemId);
        });
      final keep = state.itemById(all.first.itemId)!;
      for (final r in all.skip(1)) {
        final dup = state.itemById(r.itemId);
        // L'association part d'abord : la tâche du service reste.
        await state.setRef(support, r.itemId, RefState.live, deleted: true);
        await db.deleteRemoteState(support, 'task', r.itemId);
        if (dup != null) await state.absorb(keep, dup);
      }
    }
  }

  // ------------------------------------------------------------- Tâches

  /// La tâche de l'appli, telle que le service l'écrirait.
  Future<TaskData> _project(Item i, TaskData? base) async {
    final known = {
      for (final s in base?.steps ?? const <StepData>[]) s.local: s.remote,
    };
    return TaskData(
      title: i.title.trim(),
      body: i.body.trim(),
      done: i.done,
      due: i.dueDate,
      importance: service.keepImportance(i.importance),
      list: await _remoteList(i.listId),
      steps: [
        for (final s in i.steps)
          StepData(
            local: s.id,
            remote: known[s.id],
            title: s.title.trim(),
            done: s.done,
          ),
      ],
    );
  }

  /// Tâches du service que l'appli ne connaît pas encore.
  Future<void> _adoptUnknown(Map<String, RemoteTask> remote) async {
    final left = {
      for (final r in state.refs)
        if (r.support == support && (r.deleted || r.state == RefState.gone))
          ?r.remoteId,
    };
    // Tâches de l'appli pas encore sur le service, par titre.
    final waiting = <String, List<Item>>{};
    for (final i in state.everyItem) {
      if (i.deleted || !i.isTask || _rows.containsKey(i.id)) continue;
      final r = state.refOf(support, i.id);
      final free = r == null || r.deleted;
      if (free ? mirrorAll : r.state == RefState.claim) {
        waiting.putIfAbsent(importTitleKey(i.title), () => []).add(i);
      }
    }
    for (final t in remote.values) {
      if (_byRemote.containsKey(t.id) || left.contains(t.id)) continue;
      // Créée par l'appli elle-même (CalDAV : même identifiant).
      final own = state.anyItemById(t.id);
      if (own != null) {
        if (!own.deleted && own.isTask) _setRow(own.id, t.id, null);
        continue;
      }
      final key = importTitleKey(t.data.title);
      final match = waiting[key]
          ?.where((i) => i.done == t.data.done)
          .firstOrNull;
      if (match != null) {
        waiting[key]!.remove(match);
        await _reconcile(match, t, null, first: true);
        continue;
      }
      if (t.data.done || t.data.title.isEmpty) continue;
      await _receive(t);
    }
  }

  Future<void> _receive(RemoteTask t) async {
    final id = _derivedId('task', t.id);
    if (state.anyItemById(id) != null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final steps = [
      for (final s in t.data.steps)
        s.copyWith(local: _derivedId('step', s.remote ?? s.title)),
    ];
    await state.addReceived(
      Item(
        id: id,
        kind: ItemKind.task,
        listId: await _localList(t.data.list),
        title: t.data.title,
        body: t.data.body,
        dueDate: t.data.due,
        importance: t.data.importance,
        steps: [
          for (final s in steps)
            TaskStep(id: s.local!, title: s.title, done: s.done),
        ],
        createdAt: now,
        updatedAt: now,
        updatedBy: state.deviceId,
      ),
    );
    await _saveRow(id, t.id, t.data.copyWith(steps: steps));
    _report.received++;
  }

  Future<void> _syncKnown(Map<String, RemoteTask> remote) async {
    final lost = <String>[];
    var alive = 0;
    for (final e in _rows.entries.toList()) {
      final (local, row) = (e.key, e.value);
      final item = state.anyItemById(local);
      final active = item != null && !item.deleted && item.isTask;
      final ref = state.refOf(support, local);
      if (ref != null && ref.deleted) {
        // La tâche a quitté ce support : l'appareil qui l'a déplacée la
        // retire du service.
        if (ref.updatedBy == state.deviceId) {
          final ok = await _guard(item?.title ?? '', () async {
            await service.delete(row.remoteId);
            _report.sent++;
          });
          if (!ok) continue;
        }
        await _removeRow(local);
        continue;
      }
      var t = remote[row.remoteId];
      if (t == null) {
        final a = await service.checkAbsent(row.remoteId);
        if (a.deleted) {
          if (active) {
            lost.add(local);
          } else {
            await _forgetGone(local);
          }
          continue;
        }
        t = a.task;
        if (t == null) continue;
      }
      if (!active) {
        // Supprimée dans l'appli, ou devenue un mémo.
        await _guard(t.data.title, () async {
          await service.delete(row.remoteId);
          _report.sent++;
          await _forgetGone(local);
        });
        continue;
      }
      alive++;
      final task = t;
      await _guard(item.title, () => _reconcile(item, task, row.base));
    }
    await _applyLost(lost, alive);
  }

  Future<void> _forgetGone(String local) async {
    await _removeRow(local);
    await state.setRef(support, local, RefState.gone);
  }

  /// Tâches supprimées sur le service. Plus de dix, et plus que ce qui
  /// reste : c'est peut-être un compte vidé ou un calendrier retiré par
  /// erreur, rien n'est supprimé sans confirmation.
  Future<void> _applyLost(List<String> lost, int alive) async {
    if (lost.length > 10 && lost.length > alive && !allowMassDeletion) {
      _report.heldDeletions = lost.length;
      return;
    }
    for (final local in lost) {
      await _forgetGone(local);
      final item = state.itemById(local);
      if (item != null) await state.deleteItem(item);
      _report.received++;
    }
  }

  /// Une tâche refusée par le service ne bloque pas les autres.
  Future<bool> _guard(String title, Future<void> Function() work) async {
    try {
      await work();
      return true;
    } catch (e) {
      _report.failures[title] = e;
      // Service injoignable ou qui refuse tout : inutile d'insister.
      if (_report.failures.length >= 5) rethrow;
      return false;
    }
  }

  /// Met d'accord [item] et sa version [t] sur le service.
  Future<void> _reconcile(
    Item item,
    RemoteTask t,
    TaskData? base, {
    bool first = false,
  }) async {
    final l = await _project(item, base);
    final r = t.data;
    final times = _times[item.id] ?? const {};
    final remoteAt = t.updatedAt?.millisecondsSinceEpoch ?? 0;

    /// Vrai si la valeur du service l'emporte.
    bool takeRemote<T>(
      T local,
      T remote,
      T Function(TaskData) of,
      String field, {
      bool Function(T)? empty,
    }) {
      if (local == remote) return false;
      if (base != null) {
        final b = of(base);
        if (local == b) return true;
        if (remote == b) return false;
      }
      // Première rencontre : ce qui est vide d'un côté est complété.
      if (first && empty != null) {
        if (empty(local)) return true;
        if (empty(remote)) return false;
      }
      return remoteAt > (times[field] ?? item.updatedAt);
    }

    final title = takeRemote(l.title, r.title, (d) => d.title, 'title');
    final body = takeRemote(
      l.body,
      r.body,
      (d) => d.body,
      'body',
      empty: (v) => v.isEmpty,
    );
    final done = takeRemote(l.done, r.done, (d) => d.done, 'done');
    final due = takeRemote(
      l.due,
      r.due,
      (d) => d.due,
      'due',
      empty: (v) => v == null,
    );
    final importance = takeRemote(
      l.importance,
      r.importance,
      (d) => d.importance,
      'importance',
      empty: (v) => v == Importance.none,
    );
    final list = takeRemote(
      l.list,
      r.list,
      (d) => d.list,
      'list',
      empty: (v) => v == _snap.defaultList,
    );
    final merged = TaskData(
      title: title && r.title.isNotEmpty ? r.title : l.title,
      body: body ? r.body : l.body,
      done: done ? r.done : l.done,
      due: due ? r.due : l.due,
      importance: importance ? r.importance : l.importance,
      list: list ? r.list : l.list,
      steps: mergeSteps(
        l.steps,
        base?.steps,
        r.steps,
        remoteWins: remoteAt > (times['steps'] ?? item.updatedAt),
        newId: (s) => _derivedId('step', s.remote ?? s.title),
        hidesDone: service.hidesDoneSteps,
      ),
    );
    await _applyLocally(item, l, merged);
    var result = merged;
    var id = t.id;
    final visible = merged.copyWith(
      steps: [
        for (final s in merged.steps)
          if (s.remote != hiddenStep) s,
      ],
    );
    if (!sameTask(visible, r)) {
      final sent = await service.update(t.id, r, visible);
      _report.sent++;
      id = sent.id;
      final byLocal = {for (final s in sent.data.steps) s.local: s};
      result = sent.data.copyWith(
        steps: [
          for (final s in merged.steps)
            s.remote == hiddenStep ? s : byLocal[s.local] ?? s,
        ],
      );
      // Réponse du service différente de la demande : tâche récurrente
      // passée à la fois suivante, texte raccourci…
      await _applyLocally(item, merged, result);
    }
    final row = _rows[item.id];
    if (row == null ||
        row.remoteId != id ||
        row.base?.encode() != result.encode()) {
      await _saveRow(item.id, id, result);
    }
  }

  /// Reporte dans l'appli les champs de [to] qui diffèrent de [from].
  Future<void> _applyLocally(Item item, TaskData from, TaskData to) async {
    final stepsChanged = !_sameLocalSteps(from.steps, to.steps);
    if (from.title == to.title &&
        from.body == to.body &&
        from.done == to.done &&
        from.due == to.due &&
        from.importance == to.importance &&
        from.list == to.list &&
        !stepsChanged) {
      return;
    }
    final listId = from.list == to.list ? null : await _localList(to.list);
    await state.updateItem(item, (i) {
      if (from.title != to.title) i.title = to.title;
      if (from.body != to.body) i.body = to.body;
      if (from.done != to.done) {
        i.done = to.done;
        i.completedAt = to.done ? DateTime.now().millisecondsSinceEpoch : null;
      }
      if (from.due != to.due) i.dueDate = to.due;
      if (from.importance != to.importance) i.importance = to.importance;
      if (from.list != to.list) i.listId = listId;
      if (stepsChanged) {
        i.steps = [
          for (final s in to.steps)
            TaskStep(id: s.local!, title: s.title, done: s.done),
        ];
      }
    }, origine: 'synchro');
    _report.received++;
  }

  static bool _sameLocalSteps(List<StepData> a, List<StepData> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].local != b[i].local ||
          a[i].title != b[i].title ||
          a[i].done != b[i].done) {
        return false;
      }
    }
    return true;
  }

  Future<void> _createClaimed() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final r in state.refs) {
      if (r.support != support || r.deleted || r.state != RefState.claim) {
        continue;
      }
      final mine =
          r.updatedBy == state.deviceId ||
          now - r.createdAt > AppDatabase.claimLifetime.inMilliseconds;
      final item = state.itemById(r.itemId);
      if (!mine || item == null || !item.isTask || item.done) continue;
      if (item.title.trim().isEmpty || _rows.containsKey(item.id)) continue;
      await _guard(item.title, () async {
        final data = await _project(item, null);
        final sent = await service.create(item.id, data);
        await _applyLocally(item, data, sent.data);
        await _saveRow(item.id, sent.id, sent.data);
        _report.sent++;
      });
    }
  }
}

/// Même contenu sur le service (l'ordre des étapes ne compte pas).
bool sameTask(TaskData a, TaskData b) {
  if (a.title != b.title ||
      a.body != b.body ||
      a.done != b.done ||
      a.due != b.due ||
      a.importance != b.importance ||
      a.list != b.list ||
      a.steps.length != b.steps.length) {
    return false;
  }
  final other = {for (final s in b.steps) s.remote: s};
  return a.steps.every((s) {
    final o = other[s.remote];
    return s.remote != null &&
        o != null &&
        o.title == s.title &&
        o.done == s.done;
  });
}

/// Identifiant distant d'une étape terminée que le service n'a pas donnée.
const hiddenStep = '';

/// Fusionne les étapes, une par une : ajoutées, retirées, renommées ou
/// cochées de chaque côté depuis [base]. L'ordre de l'appli est gardé, les
/// nouvelles étapes du service viennent à la fin.
List<StepData> mergeSteps(
  List<StepData> local,
  List<StepData>? base,
  List<StepData> remote, {
  required bool remoteWins,
  required String Function(StepData) newId,
  bool hidesDone = false,
}) {
  final baseByLocal = {for (final s in base ?? const <StepData>[]) s.local: s};
  final baseRemote = {for (final s in base ?? const <StepData>[]) ?s.remote};
  final left = {for (final s in remote) s.remote: s};
  final result = <StepData>[];
  for (final s in local) {
    final b = baseByLocal[s.local];
    StepData? r;
    if (b?.remote != null && b!.remote != hiddenStep) {
      r = left.remove(b.remote);
      // Retirée sur le service.
      if (r == null) continue;
    } else {
      // Pas encore associée : même identifiant déduit, ou même titre.
      r =
          left.values.where((x) => newId(x) == s.local).firstOrNull ??
          left.values
              .where(
                (x) =>
                    !baseRemote.contains(x.remote) &&
                    x.title.toLowerCase() == s.title.toLowerCase(),
              )
              .firstOrNull;
      if (r == null) {
        result.add(
          StepData(
            local: s.local,
            // Peut-être déjà sur le service, qui ne le dit pas : pas créée
            // une seconde fois.
            remote: hidesDone && s.done && (base == null || b != null)
                ? hiddenStep
                : null,
            title: s.title,
            done: s.done,
          ),
        );
        continue;
      }
      left.remove(r.remote);
    }
    T pick<T>(T l, T x, T? was) => l == x
        ? l
        : was != null && l == was
        ? x
        : was != null && x == was
        ? l
        : remoteWins
        ? x
        : l;
    result.add(
      StepData(
        local: s.local,
        remote: r.remote,
        title: pick(s.title, r.title, b?.title),
        done: pick(s.done, r.done, b?.done),
      ),
    );
  }
  for (final r in left.values) {
    // Connue avant : retirée dans l'appli.
    if (baseRemote.contains(r.remote)) continue;
    result.add(r.copyWith(local: newId(r)));
  }
  return result;
}
