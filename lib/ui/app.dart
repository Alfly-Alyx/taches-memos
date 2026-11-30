import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'app_scope.dart';
import 'home_page.dart';
import 'theme.dart';

class TachesMemosApp extends StatelessWidget {
  const TachesMemosApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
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
    );
  }
}
