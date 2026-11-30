import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/state/app_state.dart';

/// Crée un état d'application sur une base SQLite en mémoire.
Future<AppState> newState({DateTime Function()? clock}) async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(
    databaseFactoryFfiNoIsolate,
    inMemoryDatabasePath,
    singleInstance: false,
  );
  final state = AppState(db, clock: clock);
  await state.load();
  return state;
}
