import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/import/todo_graph.dart' show FixedToken;
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/services/ics.dart';
import 'package:taches_memos/services/microsoft_todo_service.dart';
import 'package:taches_memos/services/task_service.dart';
import 'package:taches_memos/services/todoist_service.dart';
import 'package:taches_memos/services/vikunja_service.dart';
import 'package:taches_memos/storage/storage_backend.dart';
import 'package:taches_memos/sync/service_sync.dart';

import 'fake_services.dart';
import 'service_contract.dart';

void main() {
  late FakeTodoist todoist;
  late FakeMicrosoftTodo ms;
  setUpAll(() async {
    HttpOverrides.global = null;
    todoist = await FakeTodoist.start();
    ms = await FakeMicrosoftTodo.start();
  });
  tearDownAll(() async {
    await todoist.close();
    await ms.close();
  });

  serviceContract(
    'Todoist simulé',
    () => TodoistService('jeton', apiBase: todoist.base),
    hidesDoneSteps: true,
  );
  serviceContract(
    'Microsoft To Do simulé',
    () => MicrosoftTodoService(FixedToken('x'), apiBase: ms.base),
  );

  group('Todoist', () {
    Future<TodoistService> open([String token = 'jeton']) async {
      final s = TodoistService(token, apiBase: todoist.base);
      await s.identify();
      return s;
    }

    test('jeton refusé : message lisible', () async {
      await expectLater(
        open('faux'),
        throwsA(
          isA<StorageException>().having(
            (e) => e.message,
            'message',
            contains('Todoist'),
          ),
        ),
      );
    });

    test('tâche récurrente cochée : revient à faire, date suivante, '
        'récurrence et heure gardées', () async {
      final s = await open();
      final made = await s.create('', const TaskData(title: 'Chaque jour'));
      todoist.items[made.id]!['due'] = {
        'date': '2027-05-01T09:30:00',
        'string': 'every day at 9:30',
        'lang': 'en',
        'is_recurring': true,
      };
      todoist.touch(made.id);
      final t = (await s.pull()).tasks.firstWhere((t) => t.id == made.id);
      expect(t.data.due, '2027-05-01');
      final r = await s.update(t.id, t.data, t.data.copyWith(done: true));
      expect(r.data.done, isFalse);
      expect(r.data.due, '2027-05-02');
      await s.update(t.id, r.data, r.data.copyWith(due: () => '2027-06-10'));
      expect(todoist.items[made.id]!['due'], {
        'date': '2027-06-10T09:30:00',
        'string': 'every day at 9:30',
        'lang': 'en',
        'is_recurring': true,
      });
      s.close();
    });

    test('jeton de synchro oublié : une tâche absente est terminée, pas '
        'supprimée', () async {
      final s = await open();
      final made = await s.create('', const TaskData(title: 'Finie ailleurs'));
      await s.pull();
      todoist.items[made.id]!['checked'] = true;
      todoist.touch(made.id);
      todoist.forgetTokens = true;
      final t = (await s.pull()).tasks.firstWhere((t) => t.id == made.id);
      expect(t.data.done, isTrue);
      // Mémoire enregistrée puis relue : seulement les nouveautés.
      final full = todoist.fullSyncs;
      final again = TodoistService('jeton', apiBase: todoist.base)
        ..cache = s.cache;
      expect((await again.pull()).tasks.map((t) => t.id), contains(made.id));
      expect(todoist.fullSyncs, full);
      s.close();
      again.close();
    });
  });

  group('fichier de tâche CalDAV', () {
    const source =
        'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Autre//FR\r\n'
        'BEGIN:VTODO\r\nUID:u1\r\nSUMMARY;LANGUAGE=fr:Titre\\, avec\r\n'
        '  suite\r\nDUE;TZID="Europe/Paris":20270501T093000\r\n'
        'DTSTART;TZID="Europe/Paris":20270430T080000\r\n'
        'PRIORITY:3\r\nCATEGORIES:maison\r\nX-AUTRE:gardé\r\n'
        'BEGIN:VALARM\r\nACTION:DISPLAY\r\nDESCRIPTION:Rappel\r\n'
        'TRIGGER:-PT15M\r\nEND:VALARM\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';

    test('modifié sans perdre le reste', () {
      final t = IcsTodo.parse(source)!;
      final d = t.data('c');
      expect(d.title, 'Titre, avec suite');
      expect(d.body, ''); // Pas la description du rappel.
      expect(d.due, '2027-05-01');
      expect(d.importance, Importance.high);
      t.setDue('2027-05-04');
      t.set('SUMMARY', IcsTodo.escape('Long ${'é' * 80}'));
      final out = t.build();
      expect(out, contains('DUE;TZID="Europe/Paris":20270504T093000'));
      expect(out, contains('DTSTART;TZID="Europe/Paris":20270503T080000'));
      for (final k in [
        'CATEGORIES:maison',
        'X-AUTRE:gardé',
        'TRIGGER:-PT15M',
      ]) {
        expect(out, contains(k));
      }
      expect(IcsTodo.parse(out)!.data('c').title, 'Long ${'é' * 80}');
    });

    IcsTodo recurring(String rule, String due) => IcsTodo.parse(
      'BEGIN:VCALENDAR\nBEGIN:VTODO\nUID:r\nSUMMARY:R\nRRULE:$rule\n'
      'DUE;VALUE=DATE:$due\nEND:VTODO\nEND:VCALENDAR',
    )!;

    test('tâche récurrente cochée : fois suivante', () {
      final now = DateTime.now();
      for (final (rule, due, next) in [
        ('FREQ=DAILY;INTERVAL=2', '20270101', '2027-01-03'),
        ('FREQ=WEEKLY;BYDAY=FR', '20270101', '2027-01-08'),
        ('FREQ=MONTHLY', '20270131', '2027-03-31'),
        ('FREQ=YEARLY', '20280229', '2032-02-29'),
      ]) {
        final t = recurring(rule, due)..setDone(true, now);
        expect((t.done, t.due), (false, next), reason: rule);
      }
      final c = recurring('FREQ=DAILY;COUNT=2', '20270101')..setDone(true, now);
      expect((c.done, c.due), (false, '2027-01-02'));
      c.setDone(true, now);
      expect(c.done, isTrue);
      final u = recurring('FREQ=DAILY;UNTIL=20270101', '20270101')
        ..setDone(true, now);
      expect(u.done, isTrue);
      // Règle trop complexe : la tâche est terminée.
      final x = recurring('FREQ=WEEKLY;BYDAY=MO,WE', '20270101')
        ..setDone(true, now);
      expect(x.done, isTrue);
    });
  });

  test('note HTML ↔ texte', () {
    for (final s in ['a < b & c', 'Une\nDeux\n\nQuatre', '']) {
      expect(htmlToPlain(plainToHtml(s)), s);
    }
    expect(
      htmlToPlain('<p>Bonjour</p><ul><li><p>Un</p></li><li>Deux</li></ul>'),
      'Bonjour\n- Un\n\n- Deux',
    );
    expect(htmlToPlain('sans balise\nligne'), 'sans balise\nligne');
  });

  test('étapes fusionnées une par une', () {
    StepData s(String? l, String? r, String t, [bool d = false]) =>
        StepData(local: l, remote: r, title: t, done: d);
    final base = [s('a', '1', 'Un'), s('b', '2', 'Deux'), s('c', '3', 'Trois')];
    final merged = mergeSteps(
      // Appli : « Un » cochée, « Trois » retirée, « Locale » ajoutée.
      [s('a', '1', 'Un', true), s('b', '2', 'Deux'), s('d', null, 'Locale')],
      base,
      // Service : « Un » renommée, « Deux » retirée, « Distante » ajoutée.
      [s(null, '1', 'Uno'), s(null, '3', 'Trois'), s(null, '4', 'Distante')],
      remoteWins: true,
      newId: (x) => 'n${x.remote}',
    );
    expect(
      [for (final m in merged) (m.local, m.remote, m.title, m.done)],
      [
        ('a', '1', 'Uno', true),
        ('d', null, 'Locale', false),
        ('n4', '4', 'Distante', false),
      ],
    );
  });

  test(
    'étape terminée que le service ne donne pas : ni renvoyée ni perdue',
    () {
      List<StepData> merge(List<StepData> local, List<StepData>? base) =>
          mergeSteps(
            local,
            base,
            const [],
            remoteWins: true,
            newId: (x) => 'n${x.remote}',
            hidesDone: true,
          );
      const done = StepData(local: 'a', title: 'Faite', done: true);
      final once = merge([done], null);
      expect(once.single.remote, hiddenStep);
      expect(merge([done], once).single.remote, hiddenStep);
      // Décochée : créée sur le service.
      expect(merge([done.copyWith(done: false)], once).single.remote, isNull);
    },
  );
}
