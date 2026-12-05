// Programme de mesure de l'IA, compilé à part de l'appli (même identifiant,
// même dossier de données, donc même modèle) :
//
//   flutter build windows --release -t test_mesures/mesure_main.dart
//   flutter build apk --release -t test_mesures/mesure_main.dart
//
// Au lancement, il télécharge le modèle s'il manque (comme l'appli), puis
// mesure le moteur en version optimisée (Release), puis joue un scénario
// d'utilisation (notes écrites et traitées par l'IA, voir
// scenario_usage.dart), et affiche les résultats. Avant le scénario, la
// ligne « MESURE PHASE usage : début dans 30 s » laisse le temps de remettre
// à zéro les compteurs de batterie ; « MESURE PHASE usage : fin » le termine.
// Ils sont aussi écrits dans le journal (lignes « MESURE », visibles par
// adb logcat sur Android) et dans le fichier mesure_ia.txt du dossier de
// données de l'appli. Sous Windows, le programme se ferme à la fin.
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/state/app_state.dart';

import 'mesure_commune.dart';
import 'scenario_usage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final lines = ValueNotifier<List<String>>([]);
  runApp(_Vue(lines));
  final dir = await getApplicationSupportDirectory();
  final out = StringBuffer();
  void log(String s) {
    out.writeln(s);
    debugPrint('MESURE $s');
    lines.value = [...lines.value, s];
  }

  try {
    await mesurerIa(
      modelDir: p.join(dir.path, 'ia'),
      log: log,
      ensuite: (engine) async {
        // Base de l'essai en mémoire : les données de l'appli ne sont pas
        // touchées.
        final DatabaseFactory factory;
        if (Platform.isWindows || Platform.isLinux) {
          sqfliteFfiInit();
          factory = databaseFactoryFfi;
        } else {
          factory = sqflite.databaseFactory;
        }
        final db = await AppDatabase.open(
          factory,
          inMemoryDatabasePath,
          singleInstance: false,
        );
        final state = AppState(db);
        await state.load();
        log('PHASE usage : début dans 30 s');
        await Future<void>.delayed(const Duration(seconds: 30));
        log('PHASE usage : début ${DateTime.now()}');
        await scenarioUsage(state, engine, log);
        log('PHASE usage : fin ${DateTime.now()}');
      },
    );
    log('FIN');
  } catch (e) {
    log('ERREUR : $e');
  }
  final file = File(p.join(dir.path, 'mesure_ia.txt'));
  await file.writeAsString(out.toString());
  debugPrint('MESURE fichier : ${file.path}');
  if (Platform.isWindows) {
    await Future<void>.delayed(const Duration(seconds: 2));
    exit(0);
  }
}

class _Vue extends StatelessWidget {
  const _Vue(this.lines);

  final ValueNotifier<List<String>> lines;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: lines,
          builder: (_, l, _) => ListView(
            padding: const EdgeInsets.all(12),
            children: [
              const Text('Mesure de l\'IA en cours… (laisser l\'écran allumé)'),
              for (final s in l) Text(s, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
    ),
  );
}
