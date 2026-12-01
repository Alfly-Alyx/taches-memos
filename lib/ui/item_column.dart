import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'app_scope.dart';
import 'item_tile.dart';
import 'theme.dart';

/// Colonne de tâches ou de mémos : liste des éléments et champ d'ajout.
///
/// Sur téléphone (onglet), les éléments sont des cartes et le champ
/// d'ajout est en bas. Sur PC ([showHeader]), la vue a un en-tête (Tâches
/// ou Mémos, liste choisie, date), une barre avec le champ d'ajout, puis
/// une liste de lignes séparées par un trait, comme une appli de bureau.
class ItemColumn extends StatelessWidget {
  const ItemColumn({
    super.key,
    required this.kind,
    this.showHeader = false,
    this.headerTrailing,
  });

  final ItemKind kind;
  final bool showHeader;
  final Widget? headerTrailing;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final isTask = kind == ItemKind.task;
    final items = isTask ? state.openTasks : state.memos;
    final completed = isTask ? state.completedTasks : const <Item>[];
    final hPad = showHeader ? 24.0 : 12.0;

    final list = items.isEmpty && completed.isEmpty
        ? _EmptyHint(kind: kind)
        : ListView(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 24),
            children: [
              for (final i in items)
                ItemTile(
                  key: ValueKey(i.id),
                  item: i,
                  hoverActions: showHeader,
                ),
              if (completed.isNotEmpty) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: 12,
                      bottom: showHeader ? 0 : 4,
                    ),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: p.muted),
                      icon: Icon(
                        state.showCompleted
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                      label: Text('Terminées (${completed.length})'),
                      onPressed: state.toggleShowCompleted,
                    ),
                  ),
                ),
                if (state.showCompleted)
                  for (final i in completed)
                    ItemTile(
                      key: ValueKey(i.id),
                      item: i,
                      hoverActions: showHeader,
                    ),
              ],
            ],
          );

    if (!showHeader) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: list),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: _AddField(kind: kind),
          ),
        ],
      );
    }

    final now = DateTime.now();
    final listName = state.selectedListId == null
        ? null
        : state.selectedListName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 18, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        text: isTask ? 'Tâches' : 'Mémos',
                        children: [
                          if (listName != null)
                            TextSpan(
                              text: '  ›  $listName',
                              style: TextStyle(
                                color: p.muted,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                        ],
                      ),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      _capitalize(
                        DateFormat('EEEE d MMMM', 'fr_FR').format(now),
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (isTask) const SortMenuButton(),
              ?headerTrailing,
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
          child: _AddField(kind: kind, desktop: true),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: const Divider(),
        ),
        Expanded(child: list),
      ],
    );
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.kind});

  final ItemKind kind;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          kind == ItemKind.task ? 'Aucune tâche' : 'Aucun mémo',
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: Palette.of(context).muted),
        ),
      ),
    );
  }
}

/// Champ « Ajouter une tâche » / « Ajouter un mémo ».
class _AddField extends StatefulWidget {
  const _AddField({required this.kind, this.desktop = false});

  final ItemKind kind;
  final bool desktop;

  @override
  State<_AddField> createState() => _AddFieldState();
}

class _AddFieldState extends State<_AddField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    await AppScope.read(context).addItem(widget.kind, text);
    _controller.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final isTask = widget.kind == ItemKind.task;
    final p = Palette.of(context);
    return Material(
      color: widget.desktop ? p.background : p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(widget.desktop ? 4 : 8),
        side: BorderSide(color: p.line),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Ajouter',
            icon: Icon(Icons.add, color: p.accent),
            onPressed: _submit,
          ),
          Expanded(
            child: TextField(
              key: ValueKey('add-${widget.kind.name}'),
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: isTask ? 'Ajouter une tâche' : 'Ajouter un mémo',
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: EdgeInsets.symmetric(
                  vertical: widget.desktop ? 10 : 14,
                ),
              ),
              onSubmitted: (_) => _submit(),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }
}

/// Choix de l'ordre des tâches.
class SortMenuButton extends StatelessWidget {
  const SortMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return PopupMenuButton<TaskSort>(
      tooltip: 'Trier : ${state.taskSort.label}',
      icon: const Icon(Icons.sort),
      initialValue: state.taskSort,
      onSelected: state.setTaskSort,
      itemBuilder: (_) => [
        for (final s in TaskSort.values)
          CheckedPopupMenuItem(
            value: s,
            checked: s == state.taskSort,
            child: Text(s.label),
          ),
      ],
    );
  }
}
