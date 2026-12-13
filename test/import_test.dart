import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/import/french_dates.dart';
import 'package:taches_memos/import/text_import.dart';
import 'package:taches_memos/model/models.dart';

/// Mardi 1er décembre 2026.
final today = DateTime(2026, 12, 1);

String? due(String s) {
  final m = findDate(s, today);
  if (m == null) return null;
  final d = m.date;
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

void main() {
  group('dates en français', () {
    test('relatives', () {
      expect(due('à faire aujourd\'hui'), '2026-12-01');
      expect(due('demain matin'), '2026-12-02');
      expect(due('après-demain'), '2026-12-03');
      expect(due('dans 3 jours'), '2026-12-04');
      expect(due('dans deux semaines'), '2026-12-15');
      expect(due('dans 1 mois'), '2027-01-01');
      expect(due('fin du mois'), '2026-12-31');
      expect(due('semaine prochaine'), '2026-12-07');
      expect(due('cette semaine'), '2026-12-04');
      expect(due('ce week-end'), '2026-12-05');
    });

    test('jours de la semaine', () {
      expect(due('vendredi'), '2026-12-04');
      expect(due('jeudi prochain'), '2026-12-03');
      expect(due('mardi'), '2026-12-08', reason: 'aujourd\'hui exclu');
    });

    test('dates absolues', () {
      expect(due('le 12/03'), '2027-03-12');
      expect(due('le 15/12'), '2026-12-15');
      expect(due('12/03/2027'), '2027-03-12');
      expect(due('12.03.27'), '2027-03-12');
      expect(due('2027-01-05'), '2027-01-05');
      expect(due('le 1er mars'), '2027-03-01');
      expect(due('12 mars 2028'), '2028-03-12');
      expect(due('mar. 3 déc.'), '2026-12-03');
      expect(due('ven. 20 nov.'), '2026-11-20', reason: 'en retard récent');
      expect(due('lundi 5 janv.'), '2027-01-05');
    });

    test('rien à trouver', () {
      expect(due('Acheter du pain'), isNull);
      expect(due('32/13'), isNull);
      expect(due('Septembre est un mois'), isNull);
    });
  });

  group('analyse de texte', () {
    test('liste à puces et cases à cocher', () {
      final r = parseImportText('''
Courses :
- Pain
- [x] Lait
* [ ] Œufs
☑ Beurre
1. Farine
''', today);
      expect(r.map((c) => c.title), [
        'Pain',
        'Lait',
        'Œufs',
        'Beurre',
        'Farine',
      ]);
      expect(r.map((c) => c.done), [false, true, false, true, false]);
      expect(r.every((c) => c.kind == ItemKind.task), isTrue);
      expect(r.every((c) => c.listName == 'Courses'), isTrue);
    });

    test('échéance, importance et durée retirées du titre', () {
      final r = parseImportText('''
- Envoyer le devis avant vendredi
- Appeler le garage (urgent)
- Préparer la présentation (2 h) pour le 15/12
- Réunion 14h demain
- Ranger le garage, pas urgent
- Lire le rapport 30 min
''', today);
      expect(r[0].title, 'Envoyer le devis');
      expect(r[0].dueDate, '2026-12-04');
      expect(r[1].title, 'Appeler le garage');
      expect(r[1].importance, Importance.high);
      expect(r[2].title, 'Préparer la présentation');
      expect(r[2].estimateMinutes, 120);
      expect(r[2].dueDate, '2026-12-15');
      expect(r[3].estimateMinutes, isNull, reason: '14h est une heure');
      expect(r[3].dueDate, '2026-12-02');
      expect(r[4].importance, Importance.low);
      expect(r[4].title, 'Ranger le garage');
      expect(r[5].estimateMinutes, 30);
      expect(r[5].title, 'Lire le rapport');
    });

    test('copie depuis Microsoft To Do : métadonnées sous la tâche', () {
      final r = parseImportText('''
# Travail
○ Finir le budget
   Échéance : mar. 15 déc.
   Importante
○ Relire le contrat
   Vérifier la clause 4
✓ Envoyer la facture
   Terminée
''', today);
      expect(r, hasLength(3));
      expect(r[0].title, 'Finir le budget');
      expect(r[0].dueDate, '2026-12-15');
      expect(r[0].importance, Importance.high);
      expect(r[1].body, 'Vérifier la clause 4');
      expect(r[2].done, isTrue);
      expect(r.every((c) => c.listName == 'Travail'), isTrue);
    });

    test('texte libre : tâches repérées, paragraphes en mémos', () {
      final r = parseImportText('''
Compte rendu de la réunion avec le fournisseur.
Les prix augmentent de 5 % en janvier.

Rappeler Marc demain
Il faut commander les cartouches
Le code de la porte est 1234.
''', today);
      final kinds = r.map((c) => '${c.kind.name}:${c.title}').toList();
      expect(kinds, [
        'memo:Compte rendu de la réunion avec le fournisseur.',
        'task:Rappeler Marc',
        'task:Il faut commander les cartouches',
        'memo:Le code de la porte est 1234.',
      ]);
      expect(r[0].body, 'Les prix augmentent de 5 % en janvier.');
      expect(r[1].dueDate, '2026-12-02');
    });

    test('un titre suivi de texte simple n\'est pas une liste', () {
      final r = parseImportText(
        'Remarque :\nle client préfère le jeudi.',
        today,
      );
      expect(r.single.kind, ItemKind.memo);
      expect(r.single.listName, isNull);
    });

    test('texte vide', () {
      expect(parseImportText('  \n\n ', today), isEmpty);
    });
  });

  group('copie de la fenêtre Microsoft To Do', () {
    // Texte collé le 06/12 (vue « Toutes »), avec l'icône
    // de case copiée comme « K » et les icônes de détails illisibles.
    const copy =
        'Toutes dimanche 6 décembre 2026\n'
        'Tâches\n'
        'K\n'
        'Email devis plombier\n'
        '\u25afMa journée · \u25afAujourd\'hui\n'
        'K Supprimer anciens messages\n'
        'Achats en ligne\n'
        'K Acheter objectif 35mm et 50mm\n'
        'K Acheter chargeur pour tablette\n'
        'K Trouver sac ordinateur \u202bט\n'
        'K sac photo v2\n'
        'K Boitier de conversion signal ethernet a analogique avec 2 prises rj11\n'
        'Toutes · Aujourd\'hui\n'
        'CR\n'
        'K Continuer interface partage\n'
        'Terminées 2\n'
        'K Payer la cotisation\n';

    test('vues ignorées, case retirée, listes gardées', () {
      final r = parseImportText(copy, today);
      expect(r.map((c) => c.title).toList(), [
        'Email devis plombier',
        'Supprimer anciens messages',
        'Acheter objectif 35mm et 50mm',
        'Acheter chargeur pour tablette',
        'Trouver sac ordinateur',
        'Sac photo v2',
        'Boitier de conversion signal ethernet a analogique avec 2 prises rj11',
        'Continuer interface partage',
        'Payer la cotisation',
      ]);
      expect(r.every((c) => c.kind == ItemKind.task), isTrue);
      expect(r[0].listName, isNull);
      expect(r[1].listName, isNull);
      expect(r[2].listName, 'Achats en ligne');
      expect(r[6].listName, 'Achats en ligne');
      expect(r[7].listName, 'CR');
      expect(r.take(8).every((c) => !c.done), isTrue);
      expect(r[8].done, isTrue);
      // « Ma journée · Aujourd'hui » : « Aujourd'hui » est l'échéance
      // (icône de calendrier de To Do), « Ma journée » n'en est pas une.
      expect(r[0].dueDate, '2026-12-01');
      expect(r[6].dueDate, '2026-12-01');
      expect(
        r.where((c) => c != r[0] && c != r[6]).every((c) => c.dueDate == null),
        isTrue,
      );
      expect(r.every((c) => c.importance == Importance.none), isTrue);
      expect(r.every((c) => c.body.isEmpty), isTrue);
    });

    test('91 tâches : toutes reconnues', () {
      final b = StringBuffer('Toutes\nTâches\n');
      for (var i = 1; i <= 91; i++) {
        b.writeln('K Tâche numéro $i');
      }
      expect(parseImportText(b.toString(), today), hasLength(91));
    });

    test('une liste ordinaire n\'est pas prise pour To Do', () {
      expect(parseTodoCopy('- Acheter du pain\n- Appeler Paul', today), isNull);
      expect(
        parseTodoCopy('A faire\nAppeler Paul\nB12 vitamine', today),
        isNull,
      );
    });
  });
}
