import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/app.dart';
import 'package:taches_memos/ui/update_ui.dart';
import 'package:taches_memos/update/update_controller.dart';

import 'helpers.dart';

void main() {
  testWidgets('téléphone : la mise à jour s\'affiche juste au-dessus du '
      'champ « Nouvelle tâche »', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    final updates = UpdateController(
      directory: Directory.systemTemp,
      platform: 'android',
    );
    updates
      ..update = AvailableUpdate(
        version: '9.9.9',
        tag: 'v9.9.9-test',
        name: 'v9.9.9-test',
        assetName: 'taches-memos-android.apk',
        assetUrl: Uri.parse('https://example.invalid/a.apk'),
        size: 1000,
      )
      ..status = UpdateStatus.available;
    await tester.pumpWidget(
      TachesMemosApp(state: state, sync: sync, updates: updates),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => state.addItem(ItemKind.task, 'Acheter du pain'),
    );
    await tester.pumpAndSettle();

    final card = find.byType(UpdateCard);
    expect(card, findsOneWidget);
    final add = find.byKey(const ValueKey('add-task'));
    final task = find.text('Acheter du pain');
    final cardRect = tester.getRect(card);
    final addRect = tester.getRect(add);
    expect(cardRect.bottom, lessThanOrEqualTo(addRect.top));
    expect(addRect.top - cardRect.bottom, lessThan(40), reason: 'juste dessus');
    expect(
      tester.getRect(task).bottom,
      lessThanOrEqualTo(cardRect.top),
      reason: 'en bas, sous la liste',
    );
  });
}
