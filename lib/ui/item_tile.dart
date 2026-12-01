import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_detail.dart';

/// Ligne d'une tâche ou d'un mémo dans une liste.
///
/// Sur PC ([dragAndDrop] à `true`), la ligne peut être glissée sur un
/// élément de l'autre nature pour créer un lien.
class ItemTile extends StatelessWidget {
  const ItemTile({super.key, required this.item, this.dragAndDrop = false});

  final Item item;
  final bool dragAndDrop;

  @override
  Widget build(BuildContext context) {
    final tile = _buildTile(context, highlighted: false);
    if (!dragAndDrop) return tile;

    final state = AppScope.of(context);
    return DragTarget<Item>(
      onWillAcceptWithDetails: (d) =>
          d.data.kind != item.kind && !state.areLinked(d.data, item),
      onAcceptWithDetails: (d) async {
        await state.link(d.data, item);
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('« ${d.data.title} » lié à « ${item.title} »'),
              ),
            );
        }
      },
      builder: (context, candidates, _) {
        final highlighted = candidates.isNotEmpty;
        return Draggable<Item>(
          data: item,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.link, size: 18),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(item.title, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: tile),
          child: _buildTile(context, highlighted: highlighted),
        );
      },
    );
  }

  Widget _buildTile(BuildContext context, {required bool highlighted}) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final meta = _metadata(
      state.linkCount(item),
      state,
      hasSuggestion: AiScope.of(context).suggestionFor(item.id) != null,
    );

    final tile = ListTile(
      leading: item.isTask
          ? Checkbox(value: item.done, onChanged: (_) => state.toggleDone(item))
          : const Padding(
              padding: EdgeInsets.all(12),
              child: Icon(Icons.notes),
            ),
      title: Text(
        item.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: item.done
            ? TextStyle(
                decoration: TextDecoration.lineThrough,
                color: theme.colorScheme.onSurfaceVariant,
              )
            : null,
      ),
      subtitle: meta.isEmpty
          ? null
          : Text(meta, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: ItemActionsButton(item: item),
      onTap: () => openItem(context, item),
    );

    if (!highlighted) return tile;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outline, width: 2),
        borderRadius: BorderRadius.circular(8),
      ),
      child: tile,
    );
  }

  String _metadata(int links, AppState state, {bool hasSuggestion = false}) {
    final parts = <String>[];
    if (item.isTask) {
      if (item.dueDate != null) {
        parts.add(formatDue(item.dueDate!, DateTime.now()));
      }
      if (item.importance != Importance.none) {
        parts.add('Importance ${item.importance.label.toLowerCase()}');
      }
      if (item.estimateMinutes != null) {
        parts.add(formatDuration(item.estimateMinutes!));
      }
      if (!item.done) {
        final blockers = state.dependenciesOf(item).where((t) => !t.done);
        if (blockers.isNotEmpty) {
          parts.add('Attend : ${blockers.map((t) => t.title).join(', ')}');
        }
      }
    } else if (item.body.trim().isNotEmpty) {
      parts.add(item.body.trim().split('\n').first);
    }
    if (state.selectedListId == null && item.listId != null) {
      final list = state.listById(item.listId);
      if (list != null) parts.add(list.name);
    }
    if (links > 0) parts.add(links == 1 ? '1\u00a0lien' : '$links\u00a0liens');
    if (hasSuggestion) parts.add('Suggestion disponible');
    return parts.join(' · ');
  }
}
