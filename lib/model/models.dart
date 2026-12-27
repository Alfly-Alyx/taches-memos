/// Modèle de données de l'application.
///
/// Tâches et mémos partagent une même structure ([Item]) distinguée par
/// [ItemKind]. Cela rend la transformation mémo ↔ tâche triviale et sans
/// perte. Chaque enregistrement porte un identifiant UUID, une date de
/// modification et l'identifiant de l'appareil auteur, en vue de la
/// synchronisation par fichiers (étape 2).
library;

import 'dart:convert';

import 'package:taches_memos/l10n/tr.dart';

import 'reminders.dart';

export 'reminders.dart';

enum ItemKind {
  task,
  memo;

  ItemKind get other => this == task ? memo : task;

  String get label => this == task ? tr('Tâche') : tr('Mémo');
}

/// Importance d'une tâche. Affichée par du texte, jamais par une couleur.
enum Importance {
  none(0, ''),
  low(1, 'Basse'),
  normal(2, 'Normale'),
  high(3, 'Haute');

  const Importance(this.value, this._label);
  final int value;
  final String _label;
  String get label => _label.isEmpty ? '' : tr(_label);

  static Importance fromValue(int? v) =>
      Importance.values.firstWhere((e) => e.value == v, orElse: () => none);
}

class TaskList {
  TaskList({
    required this.id,
    required this.name,
    required this.position,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedBy,
    this.deleted = false,
  });

  final String id;
  String name;
  int position;
  final int createdAt;
  int updatedAt;
  String updatedBy;
  bool deleted;

  void copyFrom(TaskList o) {
    name = o.name;
    position = o.position;
    updatedAt = o.updatedAt;
    updatedBy = o.updatedBy;
    deleted = o.deleted;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'position': position,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'updated_by': updatedBy,
    'deleted': deleted ? 1 : 0,
  };

  factory TaskList.fromMap(Map<String, Object?> m) => TaskList(
    id: m['id'] as String,
    name: m['name'] as String,
    position: m['position'] as int,
    createdAt: m['created_at'] as int,
    updatedAt: m['updated_at'] as int,
    updatedBy: m['updated_by'] as String,
    deleted: (m['deleted'] as int) == 1,
  );
}

/// Étape d'une tâche (sous-tâche à cocher), stockée dans la tâche.
class TaskStep {
  TaskStep({required this.id, required this.title, this.done = false});

  final String id;
  String title;
  bool done;

  Map<String, Object?> toJson() => {'id': id, 't': title, 'f': done};

  factory TaskStep.fromJson(Map<String, dynamic> j) => TaskStep(
    id: j['id'] as String,
    title: (j['t'] as String?) ?? '',
    done: (j['f'] as bool?) ?? false,
  );

  TaskStep copy() => TaskStep(id: id, title: title, done: done);
}

class Item {
  Item({
    required this.id,
    required this.kind,
    required this.title,
    this.listId,
    this.body = '',
    this.done = false,
    this.dueDate,
    this.importance = Importance.none,
    this.estimateMinutes,
    this.position = 0,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedBy,
    this.completedAt,
    this.deleted = false,
    List<TaskStep>? steps,
    this.reminders,
  }) : steps = steps ?? [];

  final String id;
  ItemKind kind;
  String? listId;
  String title;
  String body;
  bool done;

  /// Échéance, au format AAAA-MM-JJ (date locale, sans heure).
  String? dueDate;
  Importance importance;
  int? estimateMinutes;
  int position;
  final int createdAt;
  int updatedAt;
  String updatedBy;
  int? completedAt;
  bool deleted;

  /// Étapes de la tâche, dans l'ordre. Synchronisées avec la tâche (la
  /// version la plus récente de la tâche l'emporte, étapes comprises).
  List<TaskStep> steps;

  /// Rappels, comptés à partir de l'échéance ; `null` : jamais réglés.
  ReminderPlan? reminders;

  int get stepsDone => steps.where((s) => s.done).length;

  bool get isTask => kind == ItemKind.task;

  /// Recopie les champs d'une autre version du même élément (reçue lors
  /// d'une synchronisation) en gardant le même objet en mémoire.
  void copyFrom(Item o) {
    kind = o.kind;
    listId = o.listId;
    title = o.title;
    body = o.body;
    done = o.done;
    dueDate = o.dueDate;
    importance = o.importance;
    estimateMinutes = o.estimateMinutes;
    position = o.position;
    updatedAt = o.updatedAt;
    updatedBy = o.updatedBy;
    completedAt = o.completedAt;
    deleted = o.deleted;
    steps = [for (final s in o.steps) s.copy()];
    reminders = o.reminders;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'kind': kind.name,
    'list_id': listId,
    'title': title,
    'body': body,
    'done': done ? 1 : 0,
    'due_date': dueDate,
    'importance': importance.value,
    'estimate_minutes': estimateMinutes,
    'position': position,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'updated_by': updatedBy,
    'completed_at': completedAt,
    'deleted': deleted ? 1 : 0,
    'steps': steps.isEmpty
        ? null
        : jsonEncode([for (final s in steps) s.toJson()]),
    'reminders': reminders?.encode(),
  };

  static List<TaskStep> _parseSteps(Object? raw) {
    if (raw is! String || raw.isEmpty) return [];
    try {
      return [
        for (final s in jsonDecode(raw) as List)
          TaskStep.fromJson((s as Map).cast<String, dynamic>()),
      ];
    } catch (_) {
      return [];
    }
  }

  factory Item.fromMap(Map<String, Object?> m) => Item(
    id: m['id'] as String,
    kind: ItemKind.values.byName(m['kind'] as String),
    listId: m['list_id'] as String?,
    title: m['title'] as String,
    body: (m['body'] as String?) ?? '',
    done: (m['done'] as int) == 1,
    dueDate: m['due_date'] as String?,
    importance: Importance.fromValue(m['importance'] as int?),
    estimateMinutes: m['estimate_minutes'] as int?,
    position: m['position'] as int,
    createdAt: m['created_at'] as int,
    updatedAt: m['updated_at'] as int,
    updatedBy: m['updated_by'] as String,
    completedAt: m['completed_at'] as int?,
    deleted: (m['deleted'] as int) == 1,
    steps: _parseSteps(m['steps']),
    reminders: ReminderPlan.decode(m['reminders']),
  );
}

/// Lien non orienté entre deux éléments (tâche ↔ mémo, plusieurs-à-plusieurs).
///
/// Les deux identifiants sont stockés triés ([aId] < [bId]) pour qu'un même
/// lien n'existe qu'une fois, quel que soit le sens de création.
class Link {
  Link({
    required this.id,
    required this.aId,
    required this.bId,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedBy,
    this.deleted = false,
  });

  final String id;
  final String aId;
  final String bId;
  final int createdAt;
  int updatedAt;
  String updatedBy;
  bool deleted;

  void copyFrom(Link o) {
    updatedAt = o.updatedAt;
    updatedBy = o.updatedBy;
    deleted = o.deleted;
  }

  bool involves(String itemId) => aId == itemId || bId == itemId;

  String otherThan(String itemId) => aId == itemId ? bId : aId;

  Map<String, Object?> toMap() => {
    'id': id,
    'a_id': aId,
    'b_id': bId,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'updated_by': updatedBy,
    'deleted': deleted ? 1 : 0,
  };

  factory Link.fromMap(Map<String, Object?> m) => Link(
    id: m['id'] as String,
    aId: m['a_id'] as String,
    bId: m['b_id'] as String,
    createdAt: m['created_at'] as int,
    updatedAt: m['updated_at'] as int,
    updatedBy: m['updated_by'] as String,
    deleted: (m['deleted'] as int) == 1,
  );
}

/// Dépendance orientée : la tâche [taskId] dépend de [dependsOnId] (elle ne
/// peut commencer qu'une fois l'autre terminée).
class Dependency {
  Dependency({
    required this.id,
    required this.taskId,
    required this.dependsOnId,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedBy,
    this.deleted = false,
  });

  final String id;
  final String taskId;
  final String dependsOnId;
  final int createdAt;
  int updatedAt;
  String updatedBy;
  bool deleted;

  void copyFrom(Dependency o) {
    updatedAt = o.updatedAt;
    updatedBy = o.updatedBy;
    deleted = o.deleted;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'task_id': taskId,
    'depends_on_id': dependsOnId,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'updated_by': updatedBy,
    'deleted': deleted ? 1 : 0,
  };

  factory Dependency.fromMap(Map<String, Object?> m) => Dependency(
    id: m['id'] as String,
    taskId: m['task_id'] as String,
    dependsOnId: m['depends_on_id'] as String,
    createdAt: m['created_at'] as int,
    updatedAt: m['updated_at'] as int,
    updatedBy: m['updated_by'] as String,
    deleted: (m['deleted'] as int) == 1,
  );
}

/// Suggestion d'IA enregistrée pour une tâche (une au plus par tâche :
/// l'identifiant est celui de la tâche).
///
/// Synchronisée : une suggestion calculée sur le PC s'affiche sur le
/// téléphone. `deleted` vaut vrai une fois la suggestion appliquée, ignorée
/// ou vide ; la tâche n'est alors plus analysée automatiquement.
class StoredSuggestion {
  StoredSuggestion({
    required this.id,
    required this.data,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedBy,
    this.deleted = false,
  });

  /// Identifiant de la tâche.
  final String id;

  /// Contenu de la suggestion, en JSON.
  String data;
  final int createdAt;
  int updatedAt;
  String updatedBy;
  bool deleted;

  void copyFrom(StoredSuggestion o) {
    data = o.data;
    updatedAt = o.updatedAt;
    updatedBy = o.updatedBy;
    deleted = o.deleted;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'data': data,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'updated_by': updatedBy,
    'deleted': deleted ? 1 : 0,
  };

  factory StoredSuggestion.fromMap(Map<String, Object?> m) => StoredSuggestion(
    id: m['id'] as String,
    data: m['data'] as String,
    createdAt: m['created_at'] as int,
    updatedAt: m['updated_at'] as int,
    updatedBy: m['updated_by'] as String,
    deleted: (m['deleted'] as int) == 1,
  );
}

/// Où en est une tâche sur un service (Todoist, CalDAV…).
enum RefState {
  /// À créer sur le service, par l'appareil [SupportRef.updatedBy].
  claim,

  /// Présente sur le service, sous [SupportRef.remoteId].
  live,

  /// Supprimée du service avec la tâche (« Annuler » la recrée).
  gone,
}

/// Association entre une tâche et un support (service de tâches, ou
/// stockage supplémentaire).
///
/// Synchronisée entre les appareils par le stockage principal : deux
/// appareils reliés au même service savent que leur tâche commune y est
/// déjà, et ne la créent pas deux fois. Une tâche sans association
/// n'existe que dans le stockage principal.
class SupportRef {
  SupportRef({
    required this.id,
    required this.support,
    required this.itemId,
    required this.state,
    this.remoteId,
    required this.createdAt,
    required this.updatedAt,
    required this.updatedBy,
    this.deleted = false,
  });

  /// Identifiant déduit du support et de la tâche : le même sur tous les
  /// appareils.
  final String id;

  /// Clé du support, par exemple `todoist:3f2a…` (voir `supportKey`).
  final String support;
  final String itemId;
  RefState state;
  String? remoteId;
  int createdAt;
  int updatedAt;
  String updatedBy;

  /// La tâche a quitté ce support (déplacée vers un autre).
  bool deleted;

  void copyFrom(SupportRef o) {
    state = o.state;
    remoteId = o.remoteId;
    createdAt = o.createdAt;
    updatedAt = o.updatedAt;
    updatedBy = o.updatedBy;
    deleted = o.deleted;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'support': support,
    'item_id': itemId,
    'state': state.name,
    'remote_id': remoteId,
    'created_at': createdAt,
    'updated_at': updatedAt,
    'updated_by': updatedBy,
    'deleted': deleted ? 1 : 0,
  };

  factory SupportRef.fromMap(Map<String, Object?> m) => SupportRef(
    id: m['id'] as String,
    support: m['support'] as String,
    itemId: m['item_id'] as String,
    state: RefState.values.byName(m['state'] as String),
    remoteId: m['remote_id'] as String?,
    createdAt: m['created_at'] as int,
    updatedAt: m['updated_at'] as int,
    updatedBy: m['updated_by'] as String,
    deleted: (m['deleted'] as int) == 1,
  );
}
