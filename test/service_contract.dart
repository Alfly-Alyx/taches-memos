import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/services/task_service.dart';
import 'package:taches_memos/sync/service_sync.dart' show sameTask;

/// Ce que chaque connecteur de service doit faire, sur un simulateur ou un
/// vrai serveur. [make] ouvre une nouvelle connexion au même compte.
void serviceContract(
  String name,
  TaskService Function() make, {
  Object? skip,

  /// Les étapes terminées ne sont pas données à une nouvelle connexion.
  bool hidesDoneSteps = false,
}) => group(name, () {
  /// Relu par une nouvelle connexion : ce que le service contient vraiment.
  Future<(RemoteSnapshot, RemoteTask?)> reread(String id) async {
    final s = make();
    await s.identify();
    final snap = await s.pull();
    s.close();
    return (snap, snap.tasks.where((t) => t.id == id).firstOrNull);
  }

  TaskData seen(TaskData d) => !hidesDoneSteps
      ? d
      : d.copyWith(
          steps: [
            for (final s in d.steps)
              if (!s.done) s,
          ],
        );

  void same(TaskData? got, TaskData want) {
    expect(got, isNotNull);
    expect(
      sameTask(got!, want),
      isTrue,
      reason: '${got.toJson()}\n≠ ${want.toJson()}',
    );
  }

  late TaskService s;
  late RemoteSnapshot start;
  setUp(() async {
    s = make();
    await s.identify();
    start = await s.pull();
  });
  tearDown(() => s.close());

  String unique(String t) => '$t ${DateTime.now().microsecondsSinceEpoch}';
  var n = 0;
  String localId() =>
      '00000000-0000-4000-8000-${(DateTime.now().microsecondsSinceEpoch * 10 + n++ % 10).toRadixString(16).padLeft(12, '0').substring(0, 12)}';

  test('identité stable, liste par défaut connue', () async {
    final o = make();
    expect(await o.identify(), await s.identify());
    o.close();
    expect(start.lists.map((l) => l.id), contains(start.defaultList));
  });

  test('créer, relire, modifier chaque champ, supprimer', () async {
    final data = TaskData(
      title: unique('Été : « pain », beurre; 50 % & <b>'),
      body: 'Ligne 1, avec virgule\nLigne 2 ; \\ et <3 &',
      due: '2027-03-28',
      importance: Importance.high,
      list: start.defaultList,
      steps: const [
        StepData(local: 'a', title: 'Première'),
        StepData(local: 'b', title: 'Seconde', done: true),
      ],
    );
    final made = await s.create(localId(), data);
    expect(made.data.steps.map((x) => x.remote), everyElement(isNotNull));
    expect(made.data.steps.map((x) => x.local), ['a', 'b']);
    var (snap, got) = await reread(made.id);
    same(got?.data, seen(made.data));
    // Les étapes ne sont pas des tâches à part.
    expect(snap.tasks.where((t) => t.data.title == 'Première'), isEmpty);

    var cur = got!.data;
    Future<void> change(TaskData next) async {
      final r = await s.update(made.id, cur, next);
      expect(r.id, made.id);
      same(r.data, next.copyWith(steps: r.data.steps));
      (snap, got) = await reread(made.id);
      // Une tâche terminée n'est pas donnée non plus par Todoist.
      if (hidesDoneSteps && r.data.done) {
        cur = r.data;
        return;
      }
      same(got?.data, seen(r.data));
      cur = got!.data;
    }

    await change(cur.copyWith(title: unique('Autre titre')));
    await change(cur.copyWith(body: 'Note courte'));
    await change(cur.copyWith(body: ''));
    await change(cur.copyWith(due: () => '2027-10-31'));
    await change(cur.copyWith(due: () => null));
    await change(cur.copyWith(due: () => '2028-02-29'));
    await change(cur.copyWith(importance: Importance.none));
    for (final i in Importance.values) {
      await change(cur.copyWith(importance: s.keepImportance(i)));
    }
    // Étapes : renommée, cochée, retirée, ajoutée.
    await change(
      cur.copyWith(
        steps: [
          cur.steps[0].copyWith(title: 'Renommée', done: true),
          const StepData(local: 'c', title: 'Troisième'),
        ],
      ),
    );
    expect(cur.steps, hasLength(hidesDoneSteps ? 1 : 2));
    await change(cur.copyWith(steps: [cur.steps.last]));
    await change(cur.copyWith(steps: []));

    await change(cur.copyWith(done: true));
    await change(cur.copyWith(done: false));

    await s.delete(made.id);
    (snap, got) = await reread(made.id);
    expect(got, isNull);
    await s.delete(made.id); // Déjà supprimée : sans effet.
  });

  test(
    'créer une liste, y ranger une tâche avec ses étapes, renommer',
    () async {
      final name = unique('Courses');
      final list = (await s.createList(name))!;
      final made = await s.create(
        localId(),
        TaskData(
          title: unique('Lait'),
          list: start.defaultList,
          steps: const [StepData(local: 'x', title: 'Demi-écrémé')],
        ),
      );
      final r = await s.update(
        made.id,
        made.data,
        made.data.copyWith(list: list.id),
      );
      final (snap, got) = await reread(r.id);
      expect(got?.data.list, list.id);
      expect(got?.data.steps.single.title, 'Demi-écrémé');
      expect(snap.lists.where((l) => l.name == name), hasLength(1));
      expect(
        snap.tasks.where((t) => t.data.title == made.data.title),
        hasLength(1),
      );

      final renamed = unique('Marché');
      await s.renameList(list.id, renamed);
      final (snap2, _) = await reread(r.id);
      expect(snap2.lists.firstWhere((l) => l.id == list.id).name, renamed);
      await s.delete(r.id);
      final (snap3, _) = await reread(r.id);
      expect(snap3.tasks.where((t) => t.data.title == 'Demi-écrémé'), isEmpty);
    },
  );

  test('tâche supprimée ailleurs : signalée', () async {
    final made = await s.create(
      localId(),
      TaskData(title: unique('Bientôt partie'), list: start.defaultList),
    );
    await s.pull();
    final o = make();
    await o.identify();
    await o.pull();
    await o.delete(made.id);
    o.close();
    final snap = await s.pull();
    expect(snap.tasks.where((t) => t.id == made.id), isEmpty);
    expect((await s.checkAbsent(made.id)).deleted, isTrue);
  });
}, skip: skip);
