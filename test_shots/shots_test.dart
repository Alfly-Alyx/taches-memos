import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/app.dart';

import '../test/helpers.dart';

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  testWidgets('captures', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await tester.runAsync(() async {
      const inter = '/usr/share/fonts/opentype/inter/';
      await loadFont('Segoe UI', [
        '${inter}Inter-Regular.otf',
        '${inter}Inter-Medium.otf',
        '${inter}Inter-SemiBold.otf',
      ]);
      await loadFont('MaterialIcons', [
        '/opt/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ]);
    });
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    await tester.runAsync(() async {
      final travail = await state.createList('Travail');
      await state.createList('Maison');
      state.selectList(travail.id);
      await state.addItem(ItemKind.task, 'Préparer la réunion de lundi');
      await state.addItem(ItemKind.task, 'Envoyer le devis au client');
      await state.addItem(ItemKind.task, 'Relire le rapport trimestriel');
      await state.addItem(ItemKind.memo, 'Notes de la réunion');
      final t = state.openTasks.first;
      await state.updateItem(t, (i) {
        i.importance = Importance.high;
        i.dueDate = '2026-12-03';
        i.estimateMinutes = 45;
      });
      state.selectList(null);
    });
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(TachesMemosApp),
        matchesGoldenFile('$name.png'),
      );
    }

    await shot('pc-taches');
    await tester.tap(find.byKey(const ValueKey('nav-memo')));
    await shot('pc-memos');
    await tester.tap(find.text('Paramètres'));
    await shot('pc-parametres');
    debugDefaultTargetPlatformOverride = null;
  });
}
