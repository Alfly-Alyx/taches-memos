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
import 'energy/energy_monitor.dart';
import 'energy/energy_policy.dart';
import 'state/app_state.dart';
import 'sync/account.dart';
import 'sync/sync_controller.dart';
import 'ui/app.dart';
import 'update/update_controller.dart';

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

  final energy = EnergyMonitor(
    policy: Platform.isAndroid || Platform.isIOS
        ? const EnergyPolicy.phone()
        : const EnergyPolicy(),
  );
  await energy.start();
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
