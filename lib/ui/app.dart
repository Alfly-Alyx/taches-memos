import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../sync/sync_controller.dart';
import 'app_scope.dart';
import 'home_page.dart';
import 'sync_scope.dart';
import 'theme.dart';

class TachesMemosApp extends StatelessWidget {
  const TachesMemosApp({super.key, required this.state, required this.sync});

  final AppState state;
  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: SyncScope(
        controller: sync,
        child: MaterialApp(
          title: 'Tâches et mémos',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          locale: const Locale('fr', 'FR'),
          supportedLocales: const [Locale('fr', 'FR')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: const HomePage(),
        ),
      ),
    );
  }
}
