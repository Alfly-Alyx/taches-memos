import 'dart:async';
import 'dart:io';

import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ai/ai_controller.dart';
import 'ai/model_manager.dart';
import 'data/database.dart';
import 'diag/usage_journal.dart';
import 'energy/energy_monitor.dart';
import 'state/app_state.dart';
import 'sync/account.dart';
import 'sync/sync_controller.dart';
import 'ui/app.dart';
import 'update/update_controller.dart';
import 'update/version.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR');
  await initializeDateFormatting('en_US');

  // Android utilise le SQLite du système ; Windows et Linux passent par FFI.
  final DatabaseFactory factory;
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    factory = databaseFactoryFfi;
  } else {
    factory = sqflite.databaseFactory;
  }

  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  final db = await AppDatabase.open(factory, p.join(dir.path, 'taches.db'));
  final state = AppState(db);
  await state.load();

  // Journal d'utilisation (chiffres seulement), lisible par adb sur
  // Android : dossier de l'appli dans le stockage partagé.
  Directory? journalBase;
  if (Platform.isAndroid) {
    try {
      journalBase = await getExternalStorageDirectory();
    } catch (_) {}
  }
  await UsageJournal.open(
    Directory(p.join((journalBase ?? dir).path, 'journal')),
    version: appVersion,
  );
  unawaited(
    UsageJournal.logDevice('lancement', {
      'version': appVersion,
      'systeme': Platform.operatingSystem,
      'coeurs': Platform.numberOfProcessors,
    }),
  );

  final energy = EnergyMonitor();
  await energy.start();
  energy.addListener(
    () => UsageJournal.log('energie', energy.state.toJournal()),
  );
  AppLifecycleListener(
    onStateChange: (s) {
      if (s == AppLifecycleState.resumed ||
          s == AppLifecycleState.paused ||
          s == AppLifecycleState.detached) {
        unawaited(UsageJournal.logDevice('cycle', {'etat': s.name}));
      }
    },
  );
  // Relevé toutes les 15 minutes tant que l'appli tourne (au premier plan,
  // ou en arrière-plan pendant un calcul) ; rien quand Android la gèle.
  Timer.periodic(
    const Duration(minutes: 15),
    (_) => UsageJournal.logDevice('releve', energy.state.toJournal()),
  );
  final sync = SyncController(
    db: db,
    state: state,
    secrets: SecureSecretStore(),
    energy: energy,
  );
  // Modèle d'IA : téléchargé par l'application à son premier lancement
  // (il reprend où il en était s'il a été interrompu).
  final models = ModelManager(directory: Directory(p.join(dir.path, 'ia')));
  await models.init();
  final ai = AiController(db: db, state: state, energy: energy, models: models);
  await ai.init();
  if (!models.isReady && !ai.config.userDisabled) {
    unawaited(models.download());
  }
  // La première synchronisation se fait en arrière-plan.
  unawaited(sync.init());

  // Mises à jour : publications du dépôt GitHub (Windows et Android).
  final updates = UpdateController(
    directory: Directory(p.join(dir.path, 'mises-a-jour')),
  )..start();

  runApp(TachesMemosApp(state: state, sync: sync, ai: ai, updates: updates));
}
