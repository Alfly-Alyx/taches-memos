import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/app.dart';

import '../test/ai_test.dart' show FakeEngine;
import '../test/helpers.dart';

final fonts =
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';

Future<void> loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File('$fonts/$f').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await loadFont('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf']);
    await loadFont('MaterialIcons', ['MaterialIcons-Regular.otf']);
    await initializeDateFormatting('fr_FR');
  });

  for (final (name, size) in [
    ('mobile', const Size(412, 860)),
    ('pc', const Size(1360, 800)),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final now = DateTime.now();
      final (s, sync) = (await tester.runAsync(() async {
        final (s, sync) = await newApp();
        await s.createList('Maison');
        await s.createList('Travail');
        final a = await s.addItem(
          ItemKind.task,
          'Préparer la réunion de lundi',
        );
        await s.updateItem(a, (i) {
          i.importance = Importance.high;
          i.estimateMinutes = 60;
          i.dueDate =
              '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
        });
        final b = await s.addItem(ItemKind.task, 'Relire le compte rendu');
        await s.updateItem(b, (i) => i.estimateMinutes = 30);
        final c = await s.addItem(ItemKind.task, 'Envoyer la facture');
        await s.toggleDone(c);
        final m = await s.addItem(
          ItemKind.memo,
          'Ordre du jour',
          body: 'Budget 2027\nRecrutement',
        );
        await s.link(a, m);
        await s.addItem(
          ItemKind.memo,
          'Idées pour le site',
          body: 'Page contact plus simple',
        );
        return (s, sync);
      }))!;
      await tester.pumpWidget(TachesMemosApp(state: s, sync: sync));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../docs/captures/$name.png'),
      );
    });
  }

  testWidgets('compte', (tester) async {
    tester.view.physicalSize = const Size(412, 1100);
    tester.view.devicePixelRatio = 1;
    final (s, sync) = (await tester.runAsync(newApp))!;
    await tester.pumpWidget(TachesMemosApp(state: s, sync: sync));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Configurer la synchronisation'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/captures/compte.png'),
    );
  });

  testWidgets('detail', (tester) async {
    tester.view.physicalSize = const Size(412, 1300);
    tester.view.devicePixelRatio = 1;
    final engine = FakeEngine([
      {
        'echeance': null,
        'importance': 'haute',
        'duree_minutes': 45,
        'depend_de': [1],
        'raison': 'À faire après l\'appel au fournisseur, qui fixe le budget.',
      },
    ]);
    final (s, sync) = (await tester.runAsync(newApp))!;
    final ai = AiController(
      db: sync.db,
      state: s,
      backgroundEnabled: false,
      // ignore: invalid_use_of_visible_for_testing_member
      engineFactory: (_) => engine,
    );
    await tester.runAsync(() async {
      await ai.configure(const AiConfig(mode: AiMode.server), check: false);
      await s.addItem(ItemKind.task, 'Appeler le fournisseur');
      final t = await s.addItem(ItemKind.task, 'Préparer le budget 2027');
      final m = await s.addItem(ItemKind.memo, 'Chiffres de 2026');
      await s.link(t, m);
    });
    await tester.pumpWidget(TachesMemosApp(state: s, sync: sync, ai: ai));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Préparer le budget 2027'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Proposer'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/captures/detail.png'),
    );
    ai.dispose();
  });
}
