import 'dart:io';

import 'package:taches_memos/services/task_service.dart';
import 'package:taches_memos/storage/storage_backend.dart';

/// Dossier temporaire servant de stockage commun à plusieurs appareils.
class MemorySpace {
  final Directory _dir = Directory.systemTemp.createTempSync('espace');
  String get path => _dir.path;
  void delete() => _dir.deleteSync(recursive: true);
}

/// Contenu d'un compte simulé, partagé par plusieurs connecteurs.
class FakeAccount {
  static int _accounts = 0;
  final String id = 'compte${_accounts++}';
  final tasks = <String, TaskData>{};
  final updated = <String, DateTime>{};
  final lists = <String, String>{'inbox': 'Boîte de réception'};
  bool down = false;
  int writes = 0;
  int _n = 0;

  String newId() => '$id-${_n++}';

  String listId(String name) {
    for (final e in lists.entries) {
      if (e.value == name) return e.key;
    }
    final i = newId();
    lists[i] = name;
    return i;
  }

  void add(String title, {String? list, String? due}) {
    final i = newId();
    tasks[i] = TaskData(
      title: title,
      due: due,
      list: list == null ? 'inbox' : listId(list),
    );
    updated[i] = DateTime.now();
  }

  String _find(String title) =>
      tasks.entries.firstWhere((e) => e.value.title == title).key;
  TaskData byTitle(String title) => tasks[_find(title)]!;
  void edit(String title, TaskData Function(TaskData) f) {
    final i = _find(title);
    tasks[i] = f(tasks[i]!);
    updated[i] = DateTime.now();
  }

  void remove(String title) => tasks.remove(_find(title));
  List<String> get titles => [for (final t in tasks.values) t.title]..sort();
}

class FakeTaskService extends TaskService {
  FakeTaskService(this.a);
  final FakeAccount a;

  void _check() {
    if (a.down) throw StorageException('en panne');
  }

  TaskData _store(String id, TaskData d) {
    a.writes++;
    a.updated[id] = DateTime.now();
    final kept = d.copyWith(
      steps: [
        for (final s in d.steps) s.copyWith(remote: s.remote ?? a.newId()),
      ],
    );
    a.tasks[id] = kept.copyWith(
      steps: [
        for (final s in kept.steps)
          StepData(remote: s.remote, title: s.title, done: s.done),
      ],
    );
    return kept;
  }

  @override
  String? cache;
  @override
  Future<String> identify() async {
    _check();
    return a.id;
  }

  @override
  Future<List<RemoteList>> lists() async => [
    for (final e in a.lists.entries) RemoteList(id: e.key, name: e.value),
  ];
  @override
  Future<RemoteSnapshot> pull() async {
    _check();
    return RemoteSnapshot(
      tasks: [
        for (final e in a.tasks.entries)
          RemoteTask(id: e.key, data: e.value, updatedAt: a.updated[e.key]),
      ],
      lists: await lists(),
      defaultList: 'inbox',
    );
  }

  @override
  Future<Absence> checkAbsent(String remoteId) async => const Absence.deleted();
  @override
  Future<RemoteTask> create(String localId, TaskData data) async {
    _check();
    final id = a.newId();
    return RemoteTask(id: id, data: _store(id, data));
  }

  @override
  Future<RemoteTask> update(String id, TaskData before, TaskData after) async {
    _check();
    return RemoteTask(id: id, data: _store(id, after));
  }

  @override
  Future<void> delete(String remoteId) async {
    _check();
    a.writes++;
    a.tasks.remove(remoteId);
  }

  @override
  Future<RemoteList?> createList(String name) async =>
      RemoteList(id: a.listId(name), name: name);
  @override
  Future<void> renameList(String id, String name) async => a.lists[id] = name;
  @override
  void close() {}
}
