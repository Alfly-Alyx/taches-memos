// Essai réel des rappels sur un téléphone ou sous Windows, avec une appli d'essai séparée
// (autre identifiant, donc jamais les vraies tâches) :
//   flutter build apk --release -t test_mesures/essai_rappels_main.dart
// Windows : changer d'abord CompanyName dans windows/runner/Runner.rc (il
// donne le dossier de données), puis flutter build windows -t …
// Crée une tâche dont l'échéance tombe 3 minutes après le lancement, avec
// un rappel à l'échéance, puis lance l'appli normale.
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:taches_memos/data/database.dart';
import 'package:taches_memos/main.dart' as app;
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/ui/format.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  if (Platform.isWindows) sqfliteFfiInit();
  final db = await AppDatabase.open(
    Platform.isWindows ? databaseFactoryFfi : sqflite.databaseFactory,
    p.join(dir.path, 'taches.db'),
  );
  final state = AppState(db);
  await state.load();
  if (state.allOpenTasks.isEmpty) {
    final at = DateTime.now().add(const Duration(minutes: 3));
    final t = await state.addItem(
      ItemKind.task,
      'Essai de rappel',
      dueDate: toIsoDate(at),
    );
    await state.updateItem(
      t,
      (i) => i.reminders = ReminderPlan(
        minuteOfDay: at.hour * 60 + at.minute,
        rules: const [ReminderRule(0)],
      ),
    );
  }
  // IA coupée : sinon l'appli d'essai téléchargerait le modèle (2,7 Go) et
  // son service de premier plan la garderait en vie.
  await db.setMeta('ai_config', '{"user_disabled":true}');
  await db.close();
  await app.main();
}
