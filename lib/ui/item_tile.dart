import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_detail.dart';
import 'theme.dart';

/// Carte d'une tâche ou d'un mémo dans une liste.
///
/// Sur PC ([hoverActions] à `true`), le menu ⋮ n'apparaît qu'au survol.
class ItemTile extends StatelessWidget {
  const ItemTile({super.key, required this.item, this.hoverActions = false});

  final Item item;
  final bool hoverActions;

  @override
  Widget build(BuildContext context) =>
      _ItemCard(item: item, hoverActions: hoverActions);
}

class _ItemCard extends StatefulWidget {
  const _ItemCard({required this.item, required this.hoverActions});

  final Item item;
  final bool hoverActions;

  @override
  State<_ItemCard> createState() => _ItemCardState();
}

class _ItemCardState extends State<_ItemCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final meta = _metadata(
      item,
      state,
      hasSuggestion: AiScope.of(context).suggestionFor(item.id) != null,
    );
    final showActions = !widget.hoverActions || _hover;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Material(
          color: p.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: p.line, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openItem(context, item),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.isTask)
                    Checkbox(
                      value: item.done,
                      onChanged: (_) => state.toggleDone(item),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 10, 0),
                      child: Icon(Icons.notes, size: 20, color: p.muted),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: item.isTask
                                  ? FontWeight.w400
                                  : FontWeight.w500,
                              decoration: item.done
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: item.done ? p.muted : p.text,
                            ),
                          ),
                          if (!item.isTask && item.body.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                item.body.trim(),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: p.muted,
                                ),
                              ),
                            ),
                          if (meta.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 2,
                                children: [
                                  for (final m in meta) _Meta(m.$1, m.$2, m.$3),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 120),
                    opacity: showActions ? 1 : 0,
                    child: ItemActionsButton(item: item),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Informations affichées sous le titre : icône, texte, mise en avant.
  static List<(IconData, String, bool)> _metadata(
    Item item,
    AppState state, {
    bool hasSuggestion = false,
  }) {
    final parts = <(IconData, String, bool)>[];
    if (item.isTask) {
      if (item.dueDate != null) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final overdue =
            !item.done && DateTime.parse(item.dueDate!).isBefore(today);
        parts.add((
          Icons.event_outlined,
          formatDue(item.dueDate!, now),
          overdue,
        ));
      }
      if (item.importance != Importance.none) {
        parts.add((
          item.importance == Importance.high ? Icons.flag : Icons.outlined_flag,
          'Importance ${item.importance.label.toLowerCase()}',
          item.importance == Importance.high,
        ));
      }
      if (item.estimateMinutes != null) {
        parts.add((
          Icons.timer_outlined,
          formatDuration(item.estimateMinutes!),
          false,
        ));
      }
      if (!item.done) {
        final blockers = state.dependenciesOf(item).where((t) => !t.done);
        if (blockers.isNotEmpty) {
          parts.add((
            Icons.hourglass_empty,
            'Attend : ${blockers.map((t) => t.title).join(', ')}',
            false,
          ));
        }
      }
    }
    if (state.selectedListId == null && item.listId != null) {
      final list = state.listById(item.listId);
      if (list != null) parts.add((Icons.list, list.name, false));
    }
    final links = state.linkCount(item);
    if (links > 0) {
      parts.add((Icons.link, links == 1 ? '1 lien' : '$links liens', false));
    }
    if (hasSuggestion) {
      parts.add((Icons.auto_awesome_outlined, 'Suggestion disponible', false));
    }
    return parts;
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.icon, this.text, this.strong);

  final IconData icon;
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: strong ? p.text : p.muted,
      fontWeight: strong ? FontWeight.w600 : null,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: strong ? p.text : p.muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(text, style: style, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}
