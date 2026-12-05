import 'package:material_ui/material_ui.dart';

import '../ai/ai_controller.dart';
import '../state/app_state.dart';
import '../sync/sync_controller.dart';
import '../update/update_controller.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'appearance.dart';
import 'home_page.dart';
import 'sync_scope.dart';
import 'theme.dart';
import 'update_ui.dart';

class TachesMemosApp extends StatefulWidget {
  const TachesMemosApp({
    super.key,
    required this.state,
    required this.sync,
    this.ai,
    this.updates,
  });

  final AppState state;
  final SyncController sync;

  /// Contrôleur d'IA. Sans valeur, un contrôleur sans modèle est créé
  /// (règles simples).
  final AiController? ai;

  /// Mises à jour depuis GitHub (absent dans les tests d'écrans).
  final UpdateController? updates;

  @override
  State<TachesMemosApp> createState() => _TachesMemosAppState();
}

class _TachesMemosAppState extends State<TachesMemosApp> {
  Widget _withUpdates(Widget child) {
    final u = widget.updates;
    return u == null ? child : UpdateScope(controller: u, child: child);
  }

  late final AiController _ai =
      widget.ai ??
      AiController(
        db: widget.sync.db,
        state: widget.state,
        backgroundEnabled: false,
      );
  late final AppearanceController _appearance = AppearanceController(
    widget.sync.db,
  );

  @override
  void initState() {
    super.initState();
    _appearance.load();
  }

  @override
  void dispose() {
    _appearance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: SyncScope(
        controller: widget.sync,
        child: AiScope(
          controller: _ai,
          child: AppearanceScope(
            controller: _appearance,
            child: _withUpdates(
              ListenableBuilder(
                listenable: _appearance,
                builder: (context, _) => MaterialApp(
                  title: 'Tâches et mémos',
                  debugShowCheckedModeBanner: false,
                  theme: buildTheme(
                    Brightness.light,
                    accent: _appearance.accent,
                  ),
                  darkTheme: buildTheme(
                    Brightness.dark,
                    accent: _appearance.accent,
                  ),
                  locale: const Locale('fr', 'FR'),
                  supportedLocales: const [Locale('fr', 'FR')],
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  home: const HomePage(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
