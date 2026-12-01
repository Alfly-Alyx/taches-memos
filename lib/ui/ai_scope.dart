import 'package:material_ui/material_ui.dart';

import '../ai/ai_controller.dart';

/// Rend l'[AiController] accessible aux écrans.
class AiScope extends InheritedNotifier<AiController> {
  const AiScope({
    super.key,
    required AiController controller,
    required super.child,
  }) : super(notifier: controller);

  static AiController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AiScope>()!.notifier!;

  static AiController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AiScope>()!.notifier!;
}
