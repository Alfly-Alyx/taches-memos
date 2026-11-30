import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'link_picker.dart';

/// Actions du menu d'un élément.
enum ItemAction { transform, createLinked, link, delete }

String actionLabel(ItemAction action, Item item) {
  final isMemo = item.kind == ItemKind.memo;
  return switch (action) {
    ItemAction.transform =>
      isMemo ? 'Transformer en tâche' : 'Transformer en mémo',
    ItemAction.createLinked =>
      isMemo ? 'Créer une tâche liée' : 'Créer un mémo lié',
    ItemAction.link => isMemo ? 'Lier à une tâche…' : 'Lier à un mémo…',
    ItemAction.delete => 'Supprimer',
  };
}

IconData actionIcon(ItemAction action) => switch (action) {
  ItemAction.transform => Icons.swap_horiz,
  ItemAction.createLinked => Icons.add_link,
  ItemAction.link => Icons.link,
  ItemAction.delete => Icons.delete_outline,
};

/// Exécute une action et affiche un court message de confirmation.
///
/// Renvoie `true` si l'élément affiché n'existe plus sous sa forme
/// d'origine (supprimé), pour que l'écran de détail puisse se fermer.
Future<bool> runItemAction(
  BuildContext context,
  ItemAction action,
  Item item,
) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  switch (action) {
    case ItemAction.transform:
      final target = item.kind.other;
      await state.transform(item);
      say(
        target == ItemKind.task
            ? 'Mémo transformé en tâche'
            : 'Tâche transformée en mémo',
      );
      return false;
    case ItemAction.createLinked:
      final created = await state.createLinked(item);
      say(created.isTask ? 'Tâche liée créée' : 'Mémo lié créé');
      return false;
    case ItemAction.link:
      final other = await showLinkPicker(context, item);
      if (other != null) {
        await state.link(item, other);
        say('Lien créé');
      }
      return false;
    case ItemAction.delete:
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Supprimer « ${item.title} » ?'),
          content: const Text(
            'Les éléments liés ne sont pas supprimés, seuls les liens '
            'disparaissent.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Supprimer'),
            ),
          ],
        ),
      );
      if (ok != true) return false;
      await state.deleteItem(item);
      say('${item.kind.label} supprimé${item.isTask ? 'e' : ''}');
      return true;
  }
}

/// Bouton « ⋮ » donnant accès aux actions d'un élément.
class ItemActionsButton extends StatelessWidget {
  const ItemActionsButton({super.key, required this.item, this.onDeleted});

  final Item item;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ItemAction>(
      tooltip: 'Actions',
      onSelected: (a) async {
        final gone = await runItemAction(context, a, item);
        if (gone) onDeleted?.call();
      },
      itemBuilder: (_) => [
        for (final a in ItemAction.values) ...[
          if (a == ItemAction.delete) const PopupMenuDivider(),
          PopupMenuItem(
            value: a,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(actionIcon(a)),
              title: Text(actionLabel(a, item)),
            ),
          ),
        ],
      ],
    );
  }
}
