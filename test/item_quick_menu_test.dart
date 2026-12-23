import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/format.dart';
import 'package:taches_memos/ui/theme.dart';

import 'widget_test.dart' show pumpApp, addVia;

void main() {
  bottomSafeArea();
  testWidgets('téléphone : appui long = barre PAR-DESSUS la liste (les '
      'lignes ne bougent pas), options revues', (tester) async {
    await pumpApp(tester, const Size(400, 800));
    await addVia(tester, ItemKind.task, 'Appeler le garage');
    await addVia(tester, ItemKind.task, 'Payer la cantine');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final before = tester.getRect(find.text('Appeler le garage'));

    await tester.longPress(find.text('Appeler le garage'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('1 sélectionné'), findsOneWidget);
    // La liste n'est pas décalée.
    expect(tester.getRect(find.text('Appeler le garage')), before);
    // Options demandées le 22/12/2026.
    expect(find.text('Tout sélectionner'), findsNothing);
    expect(find.byTooltip('Annuler la sélection (Échap)'), findsNothing);
    expect(find.text('Terminer'), findsNothing);
    expect(find.text('Ajouter des étapes'), findsOneWidget);
    expect(find.text('Lier un mémo'), findsOneWidget);
    expect(find.byKey(const ValueKey('selection-validate')), findsOneWidget);
    expect(find.byKey(const ValueKey('selection-more')), findsOneWidget);

    // Deux tâches : « Terminer » apparaît, plus de ⋮.
    await tester.tap(find.text('Payer la cantine'));
    await tester.pumpAndSettle();
    expect(find.text('2 sélectionnés'), findsOneWidget);
    expect(find.text('Terminer'), findsOneWidget);
    expect(find.byKey(const ValueKey('selection-more')), findsNothing);

    // Retour : ferme sans rien changer.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection-bar')), findsNothing);
  });

  testWidgets('téléphone : ⋮ = « Actions courantes » puis « Transformer et '
      'IA », séparés', (tester) async {
    await pumpApp(tester, const Size(400, 800));
    await addVia(tester, ItemKind.task, 'Appeler le garage');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Appeler le garage'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection-more')));
    await tester.pumpAndSettle();
    final common = tester.getRect(find.text('Actions courantes'));
    final other = tester.getRect(find.text('Transformer et IA'));
    final open = tester.getRect(find.byKey(const ValueKey('action-open')));
    final transform = tester.getRect(
      find.byKey(const ValueKey('action-transform')),
    );
    expect(common.top, lessThan(open.top));
    expect(open.top, lessThan(other.top));
    expect(other.top, lessThan(transform.top));
    for (final a in [
      'merge',
      'rephrase',
      'split',
      'splitTasks',
      'link',
      'createLinked',
    ]) {
      expect(
        tester.getRect(find.byKey(ValueKey('action-$a'))).top,
        greaterThan(other.top),
        reason: a,
      );
    }
    // Plus de « … » au bout des lignes.
    expect(find.byTooltip('Actions'), findsNothing);
  });

  testWidgets('PC : clic droit › « Sélectionner », puis simples clics pour '
      'en ajouter ; supprimer en une fois', (tester) async {
    final state = await pumpApp(tester, const Size(1400, 900));
    for (final t in ['Un', 'Deux', 'Trois']) {
      await addVia(tester, ItemKind.task, t);
    }
    final center = tester.getCenter(find.text('Un').first);
    final gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sélectionner').last);
    await tester.pumpAndSettle();
    expect(find.text('1 sélectionné'), findsOneWidget);
    expect(
      find.text('Cliquez sur d\'autres éléments pour les ajouter'),
      findsOneWidget,
    );
    // Simples clics, sans Ctrl : ajoutés.
    await tester.tap(find.text('Deux').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trois').first);
    await tester.pumpAndSettle();
    expect(find.text('3 sélectionnés'), findsOneWidget);
    await tester.tap(find.text('Supprimer').first);
    await tester.pumpAndSettle();
    expect(state.openTasks, isEmpty);
    // Fin du délai « Annuler ».
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('téléphone : deux tâches, échéance, importance, étapes et '
      'mémo lié appliqués seulement par « Valider »', (tester) async {
    final state = await pumpApp(tester, const Size(400, 800));
    await tester.runAsync(
      () => state.addItem(ItemKind.memo, 'Code du portail'),
    );
    await addVia(tester, ItemKind.task, 'Appeler le garage');
    await addVia(tester, ItemKind.task, 'Payer la cantine');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Appeler le garage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payer la cantine'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('selection-due')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demain').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection-importance')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haute').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection-steps')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('steps-input')),
      'Trouver le numéro\nAppeler',
    );
    await tester.tap(find.byKey(const ValueKey('steps-ok')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection-link')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Code du portail').last);
    await tester.pumpAndSettle();

    // Rien n'est encore appliqué ; les choix se lisent dans la barre.
    expect(find.text('Importance : Haute'), findsOneWidget);
    expect(find.text('Étapes : +2'), findsOneWidget);
    expect(find.text('Liens : +1'), findsOneWidget);
    for (final t in state.openTasks) {
      expect(t.importance, Importance.none);
      expect(t.dueDate, isNull);
    }

    await tester.tap(find.byKey(const ValueKey('selection-validate')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('selection-bar')), findsNothing);
    final now = DateTime.now();
    final tomorrow = toIsoDate(DateTime(now.year, now.month, now.day + 1));
    final memo = state.memos.single;
    for (final t in state.openTasks) {
      expect(t.dueDate, tomorrow, reason: t.title);
      expect(t.importance, Importance.high, reason: t.title);
      expect(t.steps.map((s) => s.title), ['Trouver le numéro', 'Appeler']);
      expect(state.linkedItems(t).map((i) => i.id), contains(memo.id));
    }
    // Étapes visibles sous les tâches, cochables sur place.
    final step = state.openTasks.first.steps.first;
    await tester.tap(find.byKey(ValueKey('step-check-${step.id}')));
    await tester.pumpAndSettle();
    expect(state.openTasks.first.steps.first.done, isTrue);
  });

  testWidgets('téléphone : choix annulés par Retour', (tester) async {
    final state = await pumpApp(tester, const Size(400, 800));
    await addVia(tester, ItemKind.task, 'Appeler le garage');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Appeler le garage'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('selection-importance')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haute').last);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(state.openTasks.single.importance, Importance.none);
    // Nouvelle sélection : aucun choix ancien ne reste.
    await tester.longPress(find.text('Appeler le garage'));
    await tester.pumpAndSettle();
    expect(find.text('Importance : Haute'), findsNothing);
  });

  testWidgets('PC : appui long à la souris = sélection multiple', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1400, 900));
    await addVia(tester, ItemKind.task, 'Un');
    await addVia(tester, ItemKind.task, 'Deux');
    await tester.longPress(
      find.text('Un').first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('1 sélectionné'), findsOneWidget);
    await tester.longPress(
      find.text('Deux').first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('2 sélectionnés'), findsOneWidget);
  });

  testWidgets('PC : clic droit sur une tâche = menu rapide', (tester) async {
    final state = await pumpApp(tester, const Size(1400, 900));
    await addVia(tester, ItemKind.task, 'Payer la cantine');

    final center = tester.getCenter(find.text('Payer la cantine').first);
    final gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Haute').last);
    await tester.pumpAndSettle();
    expect(state.openTasks.single.importance, Importance.high);
    // « Importance haute » écrite en rouge dans la liste.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    final label = find.text('Importance haute');
    expect(label, findsOneWidget);
    final danger = Palette.of(tester.element(label)).danger;
    expect(tester.widget<Text>(label).style?.color, danger);
    final center2 = tester.getCenter(find.text('Payer la cantine').first);
    final g2 = await tester.startGesture(
      center2,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await g2.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Marquer comme faite').last);
    await tester.pumpAndSettle();
    expect(state.openTasks, isEmpty);
  });
}

void bottomSafeArea() {
  testWidgets('téléphone : la barre de sélection reste au-dessus de la barre '
      'de navigation', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 63);
    tester.view.viewPadding = const FakeViewPadding(bottom: 63);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await pumpApp(tester, const Size(1080 / 2.6, 2400 / 2.6));
    await addVia(tester, ItemKind.task, 'Payer la cantine');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Payer la cantine'));
    await tester.pumpAndSettle();
    final validate = find.byKey(const ValueKey('selection-validate'));
    final screen =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(tester.getBottomLeft(validate).dy, lessThanOrEqualTo(screen - 63));
  });
}
