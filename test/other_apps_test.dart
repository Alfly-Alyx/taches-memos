import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/import/file_import.dart';
import 'package:taches_memos/import/other_apps.dart';
import 'package:taches_memos/model/models.dart';

/// Fichiers reconstitués d'après la documentation ou le code public de
/// chaque logiciel, pas des exports réels.
void main() {
  final today = DateTime(2026, 12, 23);

  test('Todoist : priorité 1 la plus haute, sous-tâches, commentaires', () {
    final r = parseCsvTasks(
      'TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,AUTHOR,RESPONSIBLE,DATE,DATE_LANG,TIMEZONE,DURATION,DURATION_UNIT\n'
      'section,Jardin,,,,,,,,,,\n'
      'task,Haie,,1,1,,,2027-01-12,fr,,30,minute\n'
      'task,Sortir le taille-haie,,4,2,,,,fr,,,None\n'
      'task,Vérifier la lame,,4,3,,,,fr,,,None\n'
      'note,Demander au voisin,,,,,,,,,,\n'
      'task,Feuilles,,3,1,,,,fr,,,None\n',
      today,
    );
    // L'étape a reçu un commentaire : elle reste une tâche.
    expect(r.map((t) => t.title), ['Haie', 'Vérifier la lame', 'Feuilles']);
    expect(r[0].importance, Importance.high);
    expect(r[0].dueDate, '2027-01-12');
    expect(r[0].estimateMinutes, 30);
    expect(r[0].steps.single.title, 'Sortir le taille-haie');
    expect(r[1].body, 'Demander au voisin');
    expect(r[2].importance, Importance.low);
    expect(r.every((t) => t.listName == 'Jardin'), isTrue);
  });

  test('TickTick : lignes d\'explication, cases du contenu, parent', () {
    final r = parseCsvTasks(
      '"Date: 2026-12-23+0000"\n"Version: 7.1"\n"Status: \n0 Normal\n1 Completed\n2 Archived"\n'
      '"Folder Name","List Name","Title","Kind","Tags","Content","Is Check list","Start Date","Due Date","Reminder","Repeat","Priority","Status","Created Time","Completed Time","Order","Timezone","Is All Day","Is Floating","Column Name","Column Order","View Mode","taskId","parentId"\n'
      '"","Maison","Courses","CHECKLIST","","▫Lait\n▪Pain","Y","","2027-01-12T12:00:00+0000","","","5","0","","","0","","","","","","list","1",""\n'
      '"","Maison","Œufs","TEXT","","","N","","","","","0","2","","","0","","","","","","list","2","1"\n'
      '"","Maison","Idées","NOTE","","Une note","N","","","","","0","0","","","0","","","","","","list","3",""\n',
      today,
    );
    expect(r, hasLength(2));
    expect(r[0].title, 'Courses');
    expect(r[0].listName, 'Maison');
    expect(r[0].importance, Importance.high);
    expect(r[0].dueDate, '2027-01-12');
    expect(r[0].steps, [
      (title: 'Lait', done: false),
      (title: 'Pain', done: true),
      (title: 'Œufs', done: true),
    ]);
    expect(r[1].kind, ItemKind.memo);
    expect(r[1].body, 'Une note');
  });

  test('Asana : parent par son nom', () {
    final r = parseCsvTasks(
      'Task ID,Created At,Completed At,Last Modified,Name,Section/Column,Assignee,Due Date,Tags,Notes,Projects,Parent task\n'
      '1,2026-12-01,,2026-12-01,Salon,À faire,,2027-02-03,,Stand 4,Événements,\n'
      '2,2026-12-01,2026-12-05,2026-12-05,Badges,,,,,,,Salon\n',
      today,
    );
    expect(r.single.title, 'Salon');
    expect(r.single.dueDate, '2027-02-03');
    expect(r.single.body, 'Stand 4');
    expect(r.single.listName, 'Événements');
    expect(r.single.steps.single, (title: 'Badges', done: true));
  });

  test('Google Tasks', () {
    final r = parseAppJson(
      jsonEncode({
        'kind': 'tasks#taskLists',
        'items': [
          {
            'title': 'Mes tâches',
            'items': [
              {
                'id': 'a',
                'title': 'Impôts',
                'notes': 'en ligne',
                'status': 'needsAction',
                'due': '2027-01-12T00:00:00Z',
              },
              {
                'id': 'b',
                'parent': 'a',
                'title': 'Avis',
                'status': 'completed',
              },
            ],
          },
          {'title': 'Vide'},
        ],
      }),
    );
    expect(r.single.title, 'Impôts');
    expect(r.single.dueDate, '2027-01-12');
    expect(r.single.listName, 'Mes tâches');
    expect(r.single.steps.single, (title: 'Avis', done: true));
  });

  test('Trello : cartes archivées ignorées, listes de contrôle', () {
    final r = parseAppJson(
      jsonEncode({
        'name': 'Travaux',
        'lists': [
          {'id': 'l1', 'name': 'En cours', 'closed': false},
          {'id': 'l2', 'name': 'Vieux', 'closed': true},
        ],
        'cards': [
          {
            'id': 'c1',
            'name': 'Peinture',
            'desc': 'Chambre',
            'due': '2027-01-12T12:00:00.000Z',
            'dueComplete': false,
            'closed': false,
            'idList': 'l1',
          },
          {'id': 'c2', 'name': 'X', 'closed': true, 'idList': 'l1'},
          {'id': 'c3', 'name': 'Y', 'closed': false, 'idList': 'l2'},
        ],
        'checklists': [
          {
            'idCard': 'c1',
            'checkItems': [
              {'name': 'Peindre', 'state': 'incomplete', 'pos': 2},
              {'name': 'Poncer', 'state': 'complete', 'pos': 1},
            ],
          },
        ],
      }),
    );
    expect(r.single.title, 'Peinture');
    expect(r.single.body, 'Chambre\n\nColonne Trello : En cours');
    expect(r.single.dueDate, '2027-01-12');
    expect(r.single.steps.map((s) => s.title), ['Poncer', 'Peindre']);
  });

  test('Tasks.org', () {
    final due = DateTime(2027, 1, 12, 12).millisecondsSinceEpoch;
    final r = parseAppJson(
      jsonEncode({
        'version': 151002,
        'data': {
          'tasks': [
            {
              'task': {
                'title': 'Vélo',
                'priority': 0,
                'notes': null,
                'dueDate': due,
                'completionDate': 0,
              },
              'caldavTasks': [
                {'calendar': 'u', 'remoteId': 'r1'},
              ],
            },
            {
              'task': {'title': 'Jeté', 'priority': 3, 'deletionDate': 5},
            },
          ],
          'caldavCalendars': [
            {'uuid': 'u', 'name': 'Perso'},
          ],
        },
      }),
    );
    expect(r.single.title, 'Vélo');
    expect(r.single.importance, Importance.high);
    expect(r.single.dueDate, '2027-01-12');
    expect(r.single.listName, 'Perso');
  });

  test('Vikunja : archive', () {
    final data = utf8.encode(
      jsonEncode([
        {
          'title': 'Maison',
          'tasks': [
            {
              'id': 1,
              'title': 'Toit',
              'description': '<p>Devis</p>',
              'priority': 4,
              'due_date': '0001-01-01T00:00:00Z',
            },
          ],
        },
        {'title': 'Vide', 'tasks': null},
      ]),
    );
    final zip = Uint8List.fromList(
      ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('data.json', data.length, data)),
      ),
    );
    final r = parseAppZip(zip);
    expect(r.single.title, 'Toit');
    expect(r.single.body, 'Devis');
    expect(r.single.dueDate, isNull);
    expect(r.single.importance, Importance.high);
  });

  test('JSON inconnu : message clair', () {
    for (final t in ['{', '{"a":1}', '[1]', '{"cards":[1],"lists":[]}']) {
      expect(() => parseAppJson(t), throwsA(isA<ImportFileException>()));
    }
  });
}
