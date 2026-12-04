import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import 'theme.dart';

/// Réglages d'apparence (couleur d'accent), enregistrés dans la base locale
/// de l'appareil. Non synchronisés : chaque appareil garde son choix.
class AppearanceController extends ChangeNotifier {
  AppearanceController(this._db);

  final AppDatabase? _db;
  static const _key = 'ui_accent';

  AccentChoice accent = AccentChoice.fallback;

  Future<void> load() async {
    final db = _db;
    if (db == null) return;
    final a = AccentChoice.byNameOr(await db.getMeta(_key));
    if (a != accent) {
      accent = a;
      notifyListeners();
    }
  }

  Future<void> setAccent(AccentChoice a) async {
    if (a == accent) return;
    accent = a;
    notifyListeners();
    await _db?.setMeta(_key, a.name);
  }
}

class AppearanceScope extends InheritedNotifier<AppearanceController> {
  const AppearanceScope({
    super.key,
    required AppearanceController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppearanceController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()!.notifier!;
}
