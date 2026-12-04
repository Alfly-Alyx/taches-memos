import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'link_picker.dart';
import 'theme.dart';

/// Actions du menu d'un élément.
enum ItemAction {
  transform,
  createLinked,
  link,
  rephrase,
  split,
  merge,
  delete,
}

/// Actions proposées pour un élément (« Scinder » : tâches seulement).
List<ItemAction> actionsFor(Item item) => [
  for (final a in ItemAction.values)
    if (a != ItemAction.split || item.isTask) a,
];

String actionLabel(ItemAction action, Item item) {
  final isMemo = item.kind == ItemKind.memo;
  return switch (action) {
    ItemAction.transform =>
      isMemo ? 'Transformer en tâche' : 'Transformer en mémo',
    ItemAction.createLinked =>
      isMemo ? 'Créer une tâche liée' : 'Créer un mémo lié',
    ItemAction.link => isMemo ? 'Lier à une tâche…' : 'Lier à un mémo…',
    ItemAction.rephrase => 'Reformuler (IA)',
    ItemAction.split => 'Scinder en étapes (IA)',
    ItemAction.merge =>
      isMemo
          ? 'Fusionner avec un mémo… (IA)'
          : 'Fusionner avec une tâche… (IA)',
    ItemAction.delete => 'Supprimer',
  };
}

IconData actionIcon(ItemAction action) => switch (action) {
  ItemAction.transform => Icons.swap_horiz,
  ItemAction.createLinked => Icons.add_link,
  ItemAction.link => Icons.link,
  ItemAction.rephrase => Icons.edit_note,
  ItemAction.split => Icons.call_split,
  ItemAction.merge => Icons.call_merge,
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
    case ItemAction.rephrase:
      final ai = AiScope.read(context);
      final proposal = await _guardAi(
        context,
        () => ai.run((a) => a.rephrase(item)),
      );
      if (proposal == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: 'Nouveau titre proposé',
        content: Text(proposal),
        action: 'Remplacer',
      );
      if (ok) {
        await state.updateItem(item, (i) => i.title = proposal);
        say('Titre remplacé');
      }
      return false;
    case ItemAction.split:
      final ai = AiScope.read(context);
      final steps = await _guardAi(context, () => ai.run((a) => a.split(item)));
      if (steps == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: 'Étapes proposées',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < steps.length; i++)
              Text('${i + 1}. ${steps[i]}'),
            const SizedBox(height: 12),
            const Text(
              'Chaque étape devient une tâche qui attend la précédente. La '
              'tâche d\'origine reste et attend la dernière étape.',
            ),
          ],
        ),
        action: 'Créer ${steps.length} étapes',
      );
      if (ok) {
        await state.splitTask(item, steps);
        say('${steps.length} étapes créées');
      }
      return false;
    case ItemAction.merge:
      final other = await showItemPicker(
        context,
        title: 'Fusionner avec…',
        emptyText: 'Aucun élément disponible',
        candidates: (q) => state.mergeCandidates(item, q),
      );
      if (other == null || !context.mounted) return false;
      final ai = AiScope.read(context);
      final merged = await _guardAi(
        context,
        () => ai.run((a) => a.merge(item, other)),
      );
      if (merged == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: 'Fusion proposée',
        content: Text(
          '${merged.title}\n\n${merged.body}\n\n« ${other.title} » sera '
          'supprimé ; ses liens et dépendances sont repris.',
        ),
        action: 'Fusionner',
      );
      if (ok) {
        await state.mergeItems(
          item,
          other,
          title: merged.title,
          body: merged.body,
        );
        say('Éléments fusionnés');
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

/// Lance une action d'IA ; en cas d'échec, affiche le message et renvoie
/// `null`.
Future<T?> _guardAi<T>(BuildContext context, Future<T> Function() f) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(
    const SnackBar(
      content: Text('L\'IA réfléchit…'),
      duration: Duration(minutes: 2),
    ),
  );
  try {
    return await f();
  } catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$e')));
    return null;
  } finally {
    messenger?.hideCurrentSnackBar();
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required Widget content,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Bouton « ⋮ » donnant accès aux actions d'un élément.
class ItemActionsButton extends StatelessWidget {
  const ItemActionsButton({
    super.key,
    required this.item,
    this.onDeleted,
    this.compact = false,
  });

  final Item item;
  final VoidCallback? onDeleted;

  /// Petit bouton « … » pour les lignes des listes.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ItemAction>(
      tooltip: 'Actions',
      icon: Icon(compact ? Icons.more_horiz_rounded : Icons.more_vert_rounded),
      iconSize: compact ? 18 : 20,
      padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      style: compact
          ? IconButton.styleFrom(
              minimumSize: const Size(28, 24),
              fixedSize: const Size(28, 24),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          : null,
      position: PopupMenuPosition.under,
      onSelected: (a) async {
        final gone = await runItemAction(context, a, item);
        if (gone) onDeleted?.call();
      },
      itemBuilder: (_) => [
        for (final a in actionsFor(item)) ...[
          if (a == ItemAction.delete) const PopupMenuDivider(),
          PopupMenuItem(
            value: a,
            height: 36,
            child: Row(
              children: [
                Icon(
                  actionIcon(a),
                  size: 18,
                  color: a == ItemAction.delete
                      ? Palette.of(context).danger
                      : Palette.of(context).muted,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    actionLabel(a, item),
                    style: a == ItemAction.delete
                        ? TextStyle(color: Palette.of(context).danger)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
