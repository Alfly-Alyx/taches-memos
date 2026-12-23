import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';

/// Rend le [SyncController] accessible aux écrans.
class SyncScope extends InheritedNotifier<SyncController> {
  const SyncScope({
    super.key,
    required SyncController controller,
    required super.child,
  }) : super(notifier: controller);

  static SyncController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SyncScope>()!.notifier!;

  /// Sans être rappelé à chaque changement.
  static SyncController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SyncScope>()!.notifier!;
}
