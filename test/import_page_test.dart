import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/import/text_import.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/import/shared_import.dart';
import 'package:taches_memos/ui/app.dart';
import 'package:taches_memos/ui/home_page.dart';
import 'package:taches_memos/ui/import_page.dart';

import 'helpers.dart';

void main() {
  test('import : listes réutilisées ou créées, terminées gardées', () async {
    final s = await newState();
    final existing = await s.createList('Courses');
    final n = await s.importCandidates([
      ImportCandidate(title: 'Pain', kind: ItemKind.task, listName: 'courses'),
      ImportCandidate(
        title: 'Budget',
        kind: ItemKind.task,
        listName: 'Travail',
        dueDate: '2026-12-15',
        importance: Importance.high,
        estimateMinutes: 60,
      ),
      ImportCandidate(title: 'Fait', kind: ItemKind.task, done: true),
      ImportCandidate(title: 'Ignoré', kind: ItemKind.task, include: false),
      ImportCandidate(title: 'Idée', kind: ItemKind.memo, body: 'détails'),
    ], targetListId: existing.id);
    expect(n, 4);
    expect(s.lists.map((l) => l.name), ['Courses', 'Travail']);
    s.selectList(null);
    final pain = s.openTasks.firstWhere((i) => i.title == 'Pain');
    expect(pain.listId, existing.id);
    final budget = s.openTasks.firstWhere((i) => i.title == 'Budget');
    expect(s.listById(budget.listId)!.name, 'Travail');
    expect(budget.estimateMinutes, 60);
    expect(s.completedTasks.single.title, 'Fait');
    expect(s.completedTasks.single.listId, existing.id);
    expect(s.memos.single.body, 'détails');
  });

  testWidgets('écran Importer : analyse, aperçu, ajout', (tester) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('import-text')), '''
Travail :
- Envoyer le devis demain
- [x] Payer la facture
- Code wifi : 1234
''');
    await tester.tap(find.text('Analyser'));
    await tester.pumpAndSettle();
    expect(find.text('Envoyer le devis'), findsOneWidget);
    expect(
      find.text('Ajouter 2 éléments'),
      findsOneWidget,
      reason: 'la tâche terminée est décochée par défaut',
    );

    // Le dernier élément devient un mémo.
    await tester.tap(find.widgetWithText(TextButton, 'Tâche').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('import-confirm')));
    await tester.pumpAndSettle();

    expect(state.lists.single.name, 'Travail');
    state.selectList(null);
    expect(state.openTasks.single.title, 'Envoyer le devis');
    expect(state.memos.single.title, 'Code wifi : 1234');
    expect(state.completedTasks, isEmpty);
  });

  testWidgets('écran Importer : doublons décochés, modification avant ajout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    await tester.runAsync(
      () => state.addItem(ItemKind.task, 'Acheter du pain'),
    );
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importer'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('import-text')),
      'Acheter du PAIN\nLait\nŒufs\n',
    );
    await tester.tap(find.text('Analyser'));
    await tester.pumpAndSettle();
    expect(find.text('3 tâches trouvées · 0 mémo'), findsOneWidget);
    expect(find.textContaining('Déjà dans l\'appli'), findsOneWidget);
    expect(find.text('Ajouter 2 éléments'), findsOneWidget);

    // Modification complète : titre, liste.
    await tester.tap(find.text('Lait'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('import-edit-title')),
      'Lait demi-écrémé',
    );
    await tester.enterText(find.widgetWithText(TextField, 'Liste'), 'Courses');
    await tester.tap(find.byKey(const ValueKey('import-edit-save')));
    await tester.pumpAndSettle();
    expect(find.text('Lait demi-écrémé'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('import-confirm')));
    await tester.pumpAndSettle();
    state.selectList(null);
    expect(state.openTasks.map((i) => i.title).toSet(), {
      'Acheter du pain',
      'Lait demi-écrémé',
      'Œufs',
    });
    expect(state.lists.single.name, 'Courses');
  });

  testWidgets('texte partagé depuis une autre appli : analysé à l\'ouverture', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    openImportPage(
      tester.element(find.byType(HomePage)),
      shared: SharedContent(text: 'Courses\n\nPain\nLait'),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 tâches trouvées · 0 mémo'), findsOneWidget);
    expect(find.text('Ajouter 2 éléments'), findsOneWidget);
  });
}
