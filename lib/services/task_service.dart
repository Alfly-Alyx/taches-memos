import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';

/// Services de tâches avec lesquels l'appli échange les tâches elles-mêmes
/// (et non des fichiers chiffrés, comme avec les stockages).
enum ServiceType {
  caldav('CalDAV'),
  todoist('Todoist', experimental: true),
  vikunja('Vikunja'),
  microsoftTodo('Microsoft To Do', experimental: true);

  const ServiceType(this._label, {this.experimental = false});

  final String _label;
  String get label => tr(_label);

  /// Jamais essayé contre le vrai service.
  final bool experimental;
}

/// Étape d'une tâche, côté appli ([local]) et côté service ([remote]).
class StepData {
  const StepData({
    this.local,
    this.remote,
    required this.title,
    this.done = false,
  });

  final String? local;
  final String? remote;
  final String title;
  final bool done;

  StepData copyWith({
    String? local,
    String? remote,
    String? title,
    bool? done,
  }) => StepData(
    local: local ?? this.local,
    remote: remote ?? this.remote,
    title: title ?? this.title,
    done: done ?? this.done,
  );

  Map<String, Object?> toJson() => {
    'l': local,
    'r': remote,
    't': title,
    if (done) 'f': true,
  };

  factory StepData.fromJson(Map<String, dynamic> j) => StepData(
    local: j['l'] as String?,
    remote: j['r'] as String?,
    title: j['t'] as String? ?? '',
    done: j['f'] == true,
  );
}

/// Champs d'une tâche échangés avec un service.
class TaskData {
  const TaskData({
    required this.title,
    this.body = '',
    this.done = false,
    this.due,
    this.importance = Importance.none,
    this.list,
    this.steps = const [],
  });

  final String title;
  final String body;
  final bool done;

  /// AAAA-MM-JJ.
  final String? due;
  final Importance importance;

  /// Identifiant de la liste (projet, calendrier…) sur le service.
  final String? list;
  final List<StepData> steps;

  TaskData copyWith({
    String? title,
    String? body,
    bool? done,
    String? Function()? due,
    Importance? importance,
    String? list,
    List<StepData>? steps,
  }) => TaskData(
    title: title ?? this.title,
    body: body ?? this.body,
    done: done ?? this.done,
    due: due == null ? this.due : due(),
    importance: importance ?? this.importance,
    list: list ?? this.list,
    steps: steps ?? this.steps,
  );

  Map<String, Object?> toJson() => {
    'title': title,
    'body': body,
    'done': done,
    'due': due,
    'importance': importance.value,
    'list': list,
    'steps': [for (final s in steps) s.toJson()],
  };

  factory TaskData.fromJson(Map<String, dynamic> j) => TaskData(
    title: j['title'] as String,
    body: j['body'] as String? ?? '',
    done: j['done'] == true,
    due: j['due'] as String?,
    importance: Importance.fromValue(j['importance'] as int?),
    list: j['list'] as String?,
    steps: [
      for (final s in j['steps'] as List? ?? const [])
        StepData.fromJson((s as Map).cast<String, dynamic>()),
    ],
  );

  String encode() => jsonEncode(toJson());

  static TaskData? decode(String? s) {
    if (s == null) return null;
    try {
      return TaskData.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}

/// Tâche telle qu'elle est sur le service.
class RemoteTask {
  const RemoteTask({required this.id, required this.data, this.updatedAt});

  final String id;
  final TaskData data;
  final DateTime? updatedAt;
}

class RemoteList {
  const RemoteList({required this.id, required this.name});
  final String id;
  final String name;
}

/// État complet d'un service à un moment donné.
class RemoteSnapshot {
  RemoteSnapshot({
    required this.tasks,
    required this.lists,
    required this.defaultList,
  });

  final List<RemoteTask> tasks;
  final List<RemoteList> lists;

  /// Liste qui reçoit les tâches sans liste (« Boîte de réception »,
  /// « Tâches »…). Ses tâches restent sans liste dans l'appli.
  final String defaultList;
}

/// Ce que dit le service d'une tâche absente de sa dernière réponse.
class Absence {
  const Absence.deleted() : deleted = true, task = null;

  /// Impossible à dire : on ne touche à rien.
  const Absence.unknown() : deleted = false, task = null;

  /// Toujours là.
  const Absence.found(RemoteTask this.task) : deleted = false;

  final bool deleted;
  final RemoteTask? task;
}

/// Connecteur vers un service de tâches.
///
/// Les tâches y sont lisibles par le service : elles ne sont pas chiffrées,
/// contrairement aux fichiers des stockages ([StorageBackend]).
abstract class TaskService {
  /// Vérifie l'accès et renvoie de quoi reconnaître le compte (adresse,
  /// identifiant) : le même sur tous les appareils reliés à ce compte.
  Future<String> identify();

  /// Listes proposées comme liste par défaut (après [identify]).
  Future<List<RemoteList>> lists();

  /// Mémoire du connecteur entre deux synchronisations (jeton, contenu
  /// déjà lu), à enregistrer telle quelle.
  String? get cache;
  set cache(String? value);

  /// Toutes les tâches connues, terminées comprises quand le service les
  /// donne.
  Future<RemoteSnapshot> pull();

  /// Vérifie une tâche connue mais absente de [pull].
  Future<Absence> checkAbsent(String remoteId);

  /// Le service ne donne pas les sous-tâches déjà terminées à un appareil
  /// qui se connecte.
  bool get hidesDoneSteps => false;

  /// Importance que le service sait garder.
  Importance keepImportance(Importance i) => i;

  /// Crée une tâche. [localId] permet au service de reconnaître une
  /// création déjà faite. Les étapes renvoyées portent leur identifiant
  /// distant.
  Future<RemoteTask> create(String localId, TaskData data);

  /// Met la tâche à jour. [before] : ce que le service contient ; seuls les
  /// champs différents sont envoyés. L'identifiant peut changer (tâche
  /// déplacée).
  Future<RemoteTask> update(String remoteId, TaskData before, TaskData after);

  Future<void> delete(String remoteId);

  /// Crée une liste ; `null` si le service ne le permet pas.
  Future<RemoteList?> createList(String name);

  Future<void> renameList(String id, String name);

  void close();
}

/// Tâche à plat, avec sa tâche parente : base commune aux services dont les
/// sous-tâches sont des tâches (CalDAV, Todoist, Vikunja).
class TaskNode {
  TaskNode({required this.id, required this.data, this.parent, this.updatedAt});

  final String id;
  final TaskData data;
  final String? parent;
  final DateTime? updatedAt;
}

/// Regroupe les sous-tâches (à tous les niveaux) en étapes de leur tâche
/// principale. L'ordre de [nodes] est gardé.
List<RemoteTask> assembleTasks(List<TaskNode> nodes) {
  final byId = {for (final n in nodes) n.id: n};
  String rootOf(TaskNode n) {
    var cur = n;
    final seen = {n.id};
    while (cur.parent != null) {
      final up = byId[cur.parent];
      if (up == null || !seen.add(up.id)) break;
      cur = up;
    }
    return cur.id;
  }

  final steps = <String, List<TaskNode>>{};
  final roots = <TaskNode>[];
  for (final n in nodes) {
    final root = rootOf(n);
    root == n.id ? roots.add(n) : steps.putIfAbsent(root, () => []).add(n);
  }
  return [
    for (final r in roots)
      RemoteTask(
        id: r.id,
        updatedAt:
            [
              r.updatedAt,
              for (final s in steps[r.id] ?? const <TaskNode>[]) s.updatedAt,
            ].whereType<DateTime>().fold<DateTime?>(
              null,
              (a, b) => a == null || b.isAfter(a) ? b : a,
            ),
        data: r.data.copyWith(
          steps: [
            for (final s in steps[r.id] ?? const <TaskNode>[])
              StepData(remote: s.id, title: s.data.title, done: s.data.done),
          ],
        ),
      ),
  ];
}

/// Date locale AAAA-MM-JJ.
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
