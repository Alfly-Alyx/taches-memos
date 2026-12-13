import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' show pdfrxInitialize;
import 'package:taches_memos/import/file_import.dart';
import 'package:taches_memos/import/pdf_text.dart';
import 'package:taches_memos/import/text_import.dart';
import 'package:taches_memos/model/models.dart';

/// Mardi 1er décembre 2026.
final today = DateTime(2026, 12, 1);

Uint8List _zip(Map<String, String> files) {
  final a = Archive();
  for (final e in files.entries) {
    final bytes = utf8.encode(e.value);
    a.addFile(ArchiveFile(e.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  setUpAll(() => pdfInitializer = pdfrxInitialize);

  group('liste imprimée en PDF', () {
    // Liste « Courses de Noël » mise en page comme une impression de To Do
    // (titre, tâches, ligne de détails, étapes et note en retrait,
    // « Terminées »), imprimée par Chromium sur 3 pages avec la date, le
    // titre, l'adresse et le numéro de page en en-tête et pied de page. Les
    // icônes de To Do sont absentes du texte (police d'icônes manquante) :
    // seule la mise en page guide l'analyse.
    late List<ImportCandidate> r;
    setUpAll(() async {
      final text = await extractPdfText('test/fixtures/todo-impression.pdf');
      r = parseImportText(text, today);
    });

    test('toutes les tâches, rien d\'autre', () {
      expect(r, hasLength(49));
      expect(r.every((c) => c.kind == ItemKind.task), isTrue);
      expect(
        r.where(
          (c) =>
              c.title.contains('http') ||
              c.title.contains('Microsoft To Do') ||
              RegExp(r'^\d+/\d+$').hasMatch(c.title),
        ),
        isEmpty,
        reason: 'en-têtes et pieds de page retirés',
      );
      expect(r.every((c) => c.listName == 'Courses de Noël'), isTrue);
    });

    test('détails, étapes et note', () {
      expect(r[0].title, 'Acheter le sapin');
      expect(r[0].dueDate, '2026-12-15');
      expect(r[0].steps.map((s) => s.title), [
        'Mesurer la hauteur du salon',
        'Choisir le pied',
      ]);
      expect(r[0].body, 'Prendre un Nordmann, pas plus de 1,80 m');
      expect(r[1].title, 'Commander la dinde chez le boucher');
      expect(r[1].dueDate, '2026-12-02');
      expect(r[1].importance, Importance.high);
      expect(r[2].title, 'Emballer les cadeaux');
      expect(r[2].dueDate, isNull);
      expect(
        r[3].title,
        'Envoyer les cartes de vœux à la famille et aux amis de Bretagne',
      );
      expect(r[3].dueDate, '2026-12-21');
      expect(r[47].title, 'Tâche supplémentaire 44');
    });

    test('« Terminées »', () {
      expect(r.last.title, 'Réserver le restaurant');
      expect(r.last.done, isTrue);
      expect(r.take(48).every((c) => !c.done), isTrue);
    });
  });

  group('vraie impression To Do (vue « Toutes », Microsoft Print to PDF)', () {
    // Forme exacte du texte extrait d'une impression réelle du 13/12/2026
    // (7 pages, 94 tâches), titres remplacés. Case = lettre « K » ; une
    // tâche avec une échéance a la case seule sur sa ligne, puis le titre
    // et la ligne de détails (icône de calendrier U+E901 + « Hier »).
    const text =
        'Toutes dimanche 13 décembre 2026\n'
        '\n'
        'Tâches\n'
        'K\n'
        '    Appeler la banque\n'
        '    Hier\n'
        '\n'
        'K Ranger le bureau\n'
        '\n'
        'Autre\n'
        'K Réparer le vélo\n'
        '\n'
        'Achats en ligne\n'
        'K Acheter un câble USB\n'
        '\n'
        'K\n'
        '    Commander des piles\n'
        '    Hier\n'
        '\n'
        'Garage\n'
        'K Rendez-vous carrossier le samedi matin\n'
        'K Vis 4x40 10p\n'
        'K Imprimante : buse, plateau, bloc\n'
        '\n'
        'Imprimé avec Microsoft To Do 1/1\n';
    final r = parseImportText(text, DateTime(2026, 12, 13));

    test('tâches, listes et échéances « Hier »', () {
      expect(r.map((c) => c.title), [
        'Appeler la banque',
        'Ranger le bureau',
        'Réparer le vélo',
        'Acheter un câble USB',
        'Commander des piles',
        'Rendez-vous carrossier le samedi matin',
        'Vis 4x40 10p',
        'Imprimante : buse, plateau, bloc',
      ]);
      expect(r.every((c) => c.kind == ItemKind.task), isTrue);
      expect(r.map((c) => c.listName), [
        null,
        null,
        'Autre',
        'Achats en ligne',
        'Achats en ligne',
        'Garage',
        'Garage',
        'Garage',
      ]);
      expect(r.map((c) => c.dueDate), [
        '2026-12-12',
        null,
        null,
        null,
        '2026-12-12',
        null, // « le samedi matin » est dans le titre, pas une échéance
        null,
        null,
      ]);
    });
  });

  group('To Do avec ses icônes', () {
    test('liste imprimée : icônes de la zone privée Unicode', () {
      const text =
          'Bricolage\n'
          '\n'
          ' Changer le joint du robinet\n'
          '     Ma journée ·  mer. 2 déc. ·  Important\n'
          '     Acheter un joint de 15\n'
          '     Couper l\'eau\n'
          '    Le robinet de la cuisine fuit depuis lundi.\n'
          ' Repeindre le portail\n'
          '     sam. 12 déc.\n'
          ' Tondre\n';
      final r = parseImportText(text, today);
      expect(r.map((c) => c.title), [
        'Changer le joint du robinet',
        'Repeindre le portail',
        'Tondre',
      ]);
      expect(r[0].dueDate, '2026-12-02');
      expect(r[0].importance, Importance.high);
      expect(r[0].steps.map((s) => s.title), [
        'Acheter un joint de 15',
        'Couper l\'eau',
      ]);
      expect(r[0].body, 'Le robinet de la cuisine fuit depuis lundi.');
      expect(r[1].dueDate, '2026-12-12');
      expect(r.every((c) => c.listName == 'Bricolage'), isTrue);
    });

    test('vue « Planifié » : nom de liste dans la ligne de détails', () {
      const text =
          'Planifié\n'
          'En retard\n'
          'K Payer la cotisation\n'
          'Tâches · lun. 30 nov.\n'
          'Aujourd\'hui\n'
          'K Appeler le plombier\n'
          'Maison · Aujourd\'hui\n'
          'Demain\n'
          'K Acheter des piles\n'
          'Achats en ligne · Demain\n'
          'K Rendre les livres\n'
          'Bibliothèque · Demain · Important\n';
      final r = parseImportText(text, today);
      expect(r.map((c) => c.title), [
        'Payer la cotisation',
        'Appeler le plombier',
        'Acheter des piles',
        'Rendre les livres',
      ]);
      expect(r.map((c) => c.dueDate), [
        '2026-11-30',
        '2026-12-01',
        '2026-12-02',
        '2026-12-02',
      ]);
      expect(r.map((c) => c.listName), [
        null,
        'Maison',
        'Achats en ligne',
        'Bibliothèque',
      ]);
      expect(r[3].importance, Importance.high);
    });
  });

  group('texte sans puces', () {
    test('une ligne courte = une tâche', () {
      final r = parseImportText('Pain\nLait\nŒufs\nBeurre doux', today);
      expect(r.map((c) => c.title), ['Pain', 'Lait', 'Œufs', 'Beurre doux']);
      expect(r.every((c) => c.kind == ItemKind.task), isTrue);
    });

    test('un paragraphe reste un mémo', () {
      final r = parseImportText(
        'Le fournisseur a confirmé que la livraison aura lieu\n'
        'la semaine du 14, sans frais supplémentaires pour nous.',
        today,
      );
      expect(r.single.kind, ItemKind.memo);
    });

    test('informations gardées en mémos', () {
      final r = parseImportText(
        'Appeler le syndic\n'
        'Code wifi : 8F3K-22\n'
        'contact@exemple.fr\n'
        'Réparer la sonnette',
        today,
      );
      expect(r.map((c) => '${c.kind.name}:${c.title}'), [
        'task:Appeler le syndic',
        'memo:Code wifi : 8F3K-22',
        'memo:contact@exemple.fr',
        'task:Réparer la sonnette',
      ]);
    });

    test('puces en retrait = étapes', () {
      final r = parseImportText(
        '- Préparer le voyage\n'
        '  - Réserver le train\n'
        '  - [x] Faire les valises\n'
        '- Arroser les plantes\n',
        today,
      );
      expect(r, hasLength(2));
      expect(r[0].steps.map((s) => s.title), [
        'Réserver le train',
        'Faire les valises',
      ]);
      expect(r[0].steps.map((s) => s.done), [false, true]);
    });
  });

  group('tableaux (CSV)', () {
    test('en-têtes français, séparateur « ; »', () {
      final r = parseCsvTasks(
        'Titre;Échéance;Priorité;Liste;Terminé;Notes;Durée\n'
        'Payer le loyer;05/12/2026;haute;Maison;non;virement;15 min\n'
        '"Appeler ""Bob""";2026-12-10;basse;;oui;;\n'
        ';;;;;;\n',
        today,
      );
      expect(r, hasLength(2));
      expect(r[0].title, 'Payer le loyer');
      expect(r[0].dueDate, '2026-12-05');
      expect(r[0].importance, Importance.high);
      expect(r[0].listName, 'Maison');
      expect(r[0].done, isFalse);
      expect(r[0].body, 'virement');
      expect(r[0].estimateMinutes, 15);
      expect(r[1].title, 'Appeler "Bob"');
      expect(r[1].dueDate, '2026-12-10');
      expect(r[1].importance, Importance.low);
      expect(r[1].done, isTrue);
    });

    test('export Todoist', () {
      final r = parseCsvTasks(
        'TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,AUTHOR,RESPONSIBLE,DATE,DATE_LANG,TIMEZONE\n'
        'section,Jardin,,,,,,,,\n'
        'task,Tailler la haie,avant l\'hiver,4,1,,,12/12/2026,fr,\n'
        'task,Ramasser les feuilles,,1,1,,,,fr,\n',
        today,
      );
      expect(r.map((c) => c.title), [
        'Tailler la haie',
        'Ramasser les feuilles',
      ]);
      expect(r.every((c) => c.listName == 'Jardin'), isTrue);
      expect(r[0].importance, Importance.high);
      expect(r[0].dueDate, '2026-12-12');
      expect(r[0].body, 'avant l\'hiver');
    });

    test('sans en-tête : 1re colonne = titre', () {
      final r = parseCsvTasks(
        'Laver la voiture,x\nVider le lave-vaisselle,\n',
        today,
      );
      expect(r.map((c) => c.title), [
        'Laver la voiture',
        'Vider le lave-vaisselle',
      ]);
    });
  });

  test('calendrier (.ics)', () {
    final r = parseIcs(
      'BEGIN:VCALENDAR\r\n'
      'BEGIN:VTODO\r\n'
      'SUMMARY:Renouveler le passeport\r\n'
      'DUE;VALUE=DATE:20261220\r\n'
      'PRIORITY:1\r\n'
      'DESCRIPTION:Prendre 2 photos\\, le formulaire\\net le justificatif\r\n'
      'CATEGORIES:Administratif\r\n'
      'END:VTODO\r\n'
      'BEGIN:VTODO\r\n'
      'SUMMARY:Vieille tâche\r\n'
      'STATUS:COMPLETED\r\n'
      'END:VTODO\r\n'
      'BEGIN:VEVENT\r\n'
      'SUMMARY:Rendez-vous dentiste\r\n'
      'DTSTART:20261203T090000Z\r\n'
      'END:VEVENT\r\n'
      'BEGIN:VEVENT\r\n'
      'SUMMARY:Réunion passée\r\n'
      'DTSTART:20261120T090000Z\r\n'
      'END:VEVENT\r\n'
      'END:VCALENDAR\r\n',
      today,
    );
    expect(r, hasLength(4));
    expect(r[0].title, 'Renouveler le passeport');
    expect(r[0].dueDate, '2026-12-20');
    expect(r[0].importance, Importance.high);
    expect(r[0].body, 'Prendre 2 photos, le formulaire\net le justificatif');
    expect(r[0].listName, 'Administratif');
    expect(r[1].done, isTrue);
    expect(r[2].dueDate, '2026-12-03');
    expect(r[2].include, isTrue);
    expect(r[3].include, isFalse, reason: 'événement passé');
  });

  test('page web', () {
    final text = htmlToText('''
<html><head><style>.x{}</style><script>var a = "<li>non</li>";</script></head>
<body><h1>Vacances</h1>
<ul><li>Réserver l&#39;h&ocirc;tel</li>
<li><input type="checkbox" checked> Acheter la crème solaire</li>
<li>Préparer la valise<ul><li>Maillots</li></ul></li></ul>
<p>Penser à fermer le gaz.</p></body></html>''');
    final r = parseImportText(text, today);
    expect(r.map((c) => c.title), [
      'Réserver l\'hôtel',
      'Acheter la crème solaire',
      'Préparer la valise',
      'Penser à fermer le gaz.',
    ]);
    expect(r.take(3).every((c) => c.listName == 'Vacances'), isTrue);
    expect(r[1].done, isTrue);
    expect(r[2].steps.single.title, 'Maillots');
  });

  test('document Word (.docx)', () {
    const w =
        'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:w14="http://schemas.microsoft.com/office/word/2010/wordml"';
    final bytes = _zip({
      'word/document.xml':
          '<w:document $w><w:body>'
          '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>Travaux</w:t></w:r></w:p>'
          '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Poser l\'étagère</w:t></w:r></w:p>'
          '<w:p><w:pPr><w:numPr><w:ilvl w:val="1"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Acheter les chevilles</w:t></w:r></w:p>'
          '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:rPr><w:strike/></w:rPr><w:t>Vider le garage</w:t></w:r></w:p>'
          '<w:p><w:sdt><w:sdtPr><w14:checkbox><w14:checked w14:val="1"/></w14:checkbox></w:sdtPr><w:sdtContent><w:r><w:t>☒</w:t></w:r></w:sdtContent></w:sdt><w:r><w:t xml:space="preserve"> Changer l\'ampoule</w:t></w:r></w:p>'
          '</w:body></w:document>',
    });
    final r = parseImportText(docxToText(bytes), today);
    expect(r.map((c) => c.title), [
      'Poser l\'étagère',
      'Vider le garage',
      'Changer l\'ampoule',
    ]);
    expect(r.every((c) => c.listName == 'Travaux'), isTrue);
    expect(r[0].steps.single.title, 'Acheter les chevilles');
    expect(r.map((c) => c.done), [false, true, true]);
  });

  test('document LibreOffice (.odt)', () {
    final bytes = _zip({
      'content.xml':
          '<office:document-content '
          'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
          'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0">'
          '<office:body><office:text>'
          '<text:h text:outline-level="1">Courses</text:h>'
          '<text:list><text:list-item><text:p>Farine</text:p></text:list-item>'
          '<text:list-item><text:p>Sucre<text:s/>roux</text:p></text:list-item></text:list>'
          '</office:text></office:body></office:document-content>',
    });
    final r = parseImportText(odtToText(bytes), today);
    expect(r.map((c) => c.title), ['Farine', 'Sucre roux']);
    expect(r.every((c) => c.listName == 'Courses'), isTrue);
  });

  test('encodages de fichiers texte', () {
    expect(
      decodeText(
        Uint8List.fromList([
          0x45,
          0x6d,
          0x61,
          0x69,
          0x6c,
          0x20,
          0xe9,
          0x74,
          0xe9,
          0x80,
        ]),
      ),
      'Email été€',
    );
    expect(
      decodeText(
        Uint8List.fromList([0xef, 0xbb, 0xbf, ...utf8.encode('Tâche')]),
      ),
      'Tâche',
    );
    expect(
      decodeText(Uint8List.fromList([0xff, 0xfe, 0x54, 0, 0xe2, 0])),
      'Tâ',
    );
  });
}
