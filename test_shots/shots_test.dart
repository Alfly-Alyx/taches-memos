// Captures d'écran de l'interface PC (hors suite de tests) :
//   flutter test test_shots/shots_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:taches_memos/ai/model_manager.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/ui/app.dart';
import 'package:taches_memos/ui/format.dart';

import '../test/helpers.dart';

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> loadFonts() async {
  await loadFont('Inter', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/Inter-$w.ttf',
  ]);
  await loadFont('InterDisplay', ['assets/fonts/InterDisplay-SemiBold.ttf']);
  await loadFont('MaterialIcons', [
    '/opt/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

void main() {
  for (final (lang, dark) in [('fr', false), ('fr', true), ('en', false)]) {
    testWidgets('captures $lang ${dark ? 'sombre' : 'clair'}', (tester) async {
      AppLanguage.set(lang);
      addTearDown(() => AppLanguage.set('fr'));
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.runAsync(loadFonts);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      await initializeDateFormatting('fr_FR');
      await initializeDateFormatting('en_US');
      final (state, sync) = (await tester.runAsync(newApp))!;
      await tester.runAsync(() async {
        final travail = await state.createList('Travail');
        final maison = await state.createList('Maison');
        await state.createList('Voyage à Lisbonne');
        final now = DateTime.now();
        Future<Item> task(
          String t,
          String? list, {
          Importance imp = Importance.none,
          int? due,
          int? min,
          bool done = false,
        }) async {
          state.selectList(list);
          final i = await state.addItem(ItemKind.task, t);
          await state.updateItem(i, (x) {
            x.importance = imp;
            if (due != null) {
              x.dueDate = toIsoDate(now.add(Duration(days: due)));
            }
            x.estimateMinutes = min;
          });
          if (done) await state.toggleDone(i);
          return i;
        }

        final reunion = await task(
          'Préparer la réunion de lundi',
          travail.id,
          imp: Importance.high,
          due: 0,
          min: 45,
        );
        await state.updateItem(
          reunion,
          (x) => x.body =
              'Reprendre les chiffres du trimestre et préparer trois '
              'propositions pour le budget 2027.',
        );
        await task('Envoyer le devis au client', travail.id, due: -1);
        await task('Relire le rapport trimestriel', travail.id, min: 30);
        await task('Appeler le plombier', maison.id, due: 1);
        await task('Acheter des ampoules', maison.id, imp: Importance.low);
        await task('Réserver l\'hôtel', null, due: 6, imp: Importance.normal);
        await task('Payer la facture d\'électricité', maison.id, done: true);
        await task('Renouveler le passeport', null, done: true);
        state.selectList(travail.id);
        final m = await state.addItem(ItemKind.memo, 'Notes de la réunion');
        await state.updateItem(
          m,
          (x) => x.body =
              'Budget validé pour le premier semestre. Relancer Julie '
              'pour le planning, et vérifier les congés de février.',
        );
        state.selectList(maison.id);
        final w = await state.addItem(ItemKind.memo, 'Code wifi');
        await state.updateItem(w, (x) => x.body = 'Box du salon : 7F3K-92LQ');
        state.selectList(null);
        final l = await state.addItem(ItemKind.memo, 'Idées pour Lisbonne');
        await state.updateItem(
          l,
          (x) => x.body =
              'Alfama le matin, tram 28, pastéis à Belém, coucher de '
              'soleil au miradouro da Senhora do Monte.',
        );
        await state.link(reunion, m);
        await state.addSteps(reunion, [
          'Relire le devis',
          'Lister les questions',
          'Réserver la salle',
        ]);
        await state.toggleStep(reunion, reunion.steps.first.id);
        state.selectList(null);
      });
      // Modèle d'IA en cours de téléchargement (premier lancement).
      final models = ModelManager(directory: Directory.systemTemp)
        ..status = ModelStatus.ready;
      final ai = AiController(
        db: sync.db,
        state: state,
        models: models,
        backgroundEnabled: false,
      );
      await tester.runAsync(ai.init);
      await tester.pumpWidget(TachesMemosApp(state: state, sync: sync, ai: ai));
      await tester.pumpAndSettle();
      final suffix = '${dark ? '-sombre' : ''}${lang == 'en' ? '-en' : ''}';
      Future<void> shot(String name) async {
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(TachesMemosApp),
          matchesGoldenFile('$name$suffix.png'),
        );
      }

      if (!dark) {
        tester.view.physicalSize = const Size(400, 820);
        await tester.pumpAndSettle();
        await shot('tel-taches');
        tester.view.physicalSize = const Size(1440, 900);
        await tester.pumpAndSettle();
      }
      await shot('pc-taches');
      await tester.tap(find.text('Préparer la réunion de lundi'));
      await shot('pc-detail');
      await tester.tap(find.byKey(const ValueKey('nav-memo')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Notes de la réunion'));
      await shot('pc-memos');
      if (!dark) {
        await tester.tap(find.text(tr('Paramètres')));
        await shot('pc-parametres');
        await tester.tap(find.text(tr('IA intégrée')));
        await shot('pc-ia');
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
        nav
          ..pop()
          ..pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-task')));
        await tester.pumpAndSettle();
        models
          ..status = ModelStatus.downloading
          ..total = 2104932768
          ..received = 716000000;
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        models.notifyListeners();
        await tester.tap(find.byKey(const ValueKey('filter-high')));
        await tester.tap(find.byKey(const ValueKey('filter-normal')));
        await shot('pc-filtre-ia');
        tester.view.physicalSize = const Size(400, 820);
        await tester.pumpAndSettle();
        await shot('tel-filtre-ia');
        tester.view.physicalSize = const Size(1440, 900);
      }
      debugDefaultTargetPlatformOverride = null;
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });
  }
}
