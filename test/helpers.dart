import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/sync_controller.dart';

Future<AppDatabase> newDb() {
  sqfliteFfiInit();
  return AppDatabase.open(
    databaseFactoryFfiNoIsolate,
    inMemoryDatabasePath,
    singleInstance: false,
  );
}

/// Crée un état d'application sur une base SQLite en mémoire.
Future<AppState> newState({DateTime Function()? clock}) async =>
    (await newApp(clock: clock)).$1;

/// État et contrôleur de synchronisation (sans déclenchement automatique).
Future<(AppState, SyncController)> newApp({DateTime Function()? clock}) async {
  final db = await newDb();
  final state = AppState(db, clock: clock);
  await state.load();
  final sync = SyncController(
    db: db,
    state: state,
    secrets: MemorySecretStore(),
    autoSync: false,
    kdfParams: () => KdfParams.fastForTests(salt: randomBytes(16)),
  );
  return (state, sync);
}
