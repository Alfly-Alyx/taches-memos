// Essai de l'IA intégrée sur un appareil réel (téléphone Android ou PC),
// sans toucher l'écran : le test pilote l'appli lui-même.
//
//   flutter test integration_test/ia_appareil_test.dart -d <appareil>
//
// Utilise le modèle déjà téléchargé par l'appli (dossier « ia » de ses
// données) ; le télécharge s'il manque. Les données de l'appli ne sont pas
// touchées : la base de l'essai est en mémoire.
//
// Les lignes « MESURE » de la sortie sont les résultats.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/ai/model_manager.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/sync_controller.dart';
import 'package:taches_memos/ui/app.dart';

import '../test_mesures/mesure_commune.dart';

void log(String s) {
  // ignore: avoid_print
  print('MESURE $s');
}

Future<String> modelDir() async =>
    p.join((await getApplicationSupportDirectory()).path, 'ia');

/// Attend qu'un élément apparaisse, en laissant l'appli travailler.
Future<Duration> waitFor(
  WidgetTester tester,
  Finder f, {
  Duration timeout = const Duration(minutes: 5),
}) async {
  final sw = Stopwatch()..start();
  while (f.evaluate().isEmpty) {
    if (sw.elapsed > timeout) {
      throw TestFailure('Attente trop longue : $f');
    }
    await tester.pump(const Duration(milliseconds: 250));
  }
  return sw.elapsed;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('IA : mesures du moteur sur l\'appareil', (tester) async {
    final dir = (await tester.runAsync(modelDir))!;
    await tester.runAsync(() => mesurerIa(modelDir: dir, log: log));
  }, timeout: const Timeout(Duration(hours: 1)));

  testWidgets('IA : parcours dans l\'appli (suggestion, reformulation)', (
    tester,
  ) async {
    await initializeDateFormatting('fr_FR');
    final DatabaseFactory factory;
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
    } else {
      factory = sqflite.databaseFactory;
    }
    final (state, sync, ai) = (await tester.runAsync(() async {
      final db = await AppDatabase.open(
        factory,
        inMemoryDatabasePath,
        singleInstance: false,
      );
      final state = AppState(db);
      await state.load();
      final sync = SyncController(
        db: db,
        state: state,
        secrets: MemorySecretStore(),
        autoSync: false,
      );
      final models = ModelManager(directory: Directory(await modelDir()));
      await models.init();
      if (!models.isReady) throw StateError('Modèle absent : ${models.path}');
      final ai = AiController(
        db: db,
        state: state,
        models: models,
        backgroundEnabled: false,
      );
      await ai.init();
      await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
      await state.addItem(
        ItemKind.task,
        'Commander les pièces pour la porte du garage',
      );
      return (state, sync, ai);
    }))!;

    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync, ai: ai));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Commander les pièces pour la porte du garage'));
    await tester.pumpAndSettle();

    // Suggestion : échéance, importance, durée (modèle chargé à la demande).
    expect(find.text('Suggestions de l\'IA'), findsOneWidget);
    await tester.tap(find.text('Proposer'));
    final t1 = await waitFor(tester, find.text('Tout appliquer'));
    log('Parcours — suggestion (chargement compris) : ${sec(t1)} s');
    await tester.tap(find.text('Tout appliquer'));
    await tester.pumpAndSettle();
    final task = state.openTasks.single;
    log(
      'Parcours — appliqué : importance ${task.importance.name}, '
      'durée ${task.estimateMinutes} min, échéance ${task.dueDate}',
    );

    // Reformulation.
    // Sur PC, la liste et le détail ont chacun un bouton « Actions » : celui
    // du détail est le dernier.
    await tester.tap(find.byTooltip('Actions').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reformuler (IA)'));
    final t2 = await waitFor(tester, find.text('Remplacer'));
    log('Parcours — reformulation : ${sec(t2)} s');
    await tester.tap(find.text('Remplacer'));
    await tester.pumpAndSettle();
    log('Parcours — nouveau titre : « ${state.openTasks.single.title} »');
    log('Parcours — mémoire du processus : ${mo(ProcessInfo.currentRss)}');

    // Laisse le résultat affiché quelques secondes (capture possible).
    await tester.pump(const Duration(seconds: 15));
    ai.dispose();
  }, timeout: const Timeout(Duration(minutes: 30)));
}
