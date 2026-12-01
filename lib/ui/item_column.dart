import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'app_scope.dart';
import 'item_tile.dart';
import 'theme.dart';

/// Colonne de tâches ou de mémos : liste des éléments et champ d'ajout.
///
/// Sur téléphone (onglet), le champ d'ajout est en bas. Sur PC
/// ([showHeader]), la colonne a un en-tête (nom de la liste, date,
/// bascule Tâches / Mémos) et le champ d'ajout est en haut.
class ItemColumn extends StatelessWidget {
  const ItemColumn({
    super.key,
    required this.kind,
    this.showHeader = false,
    this.headerTrailing,
    this.switcher,
  });

  final ItemKind kind;
  final bool showHeader;
  final Widget? headerTrailing;

  /// Bascule Tâches / Mémos affichée sous le titre (PC).
  final Widget? switcher;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final isTask = kind == ItemKind.task;
    final items = isTask ? state.openTasks : state.memos;
    final completed = isTask ? state.completedTasks : const <Item>[];
    final hPad = showHeader ? 28.0 : 12.0;

    final list = items.isEmpty && completed.isEmpty
        ? _EmptyHint(kind: kind)
        : ListView(
            padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 24),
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
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 24, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.selectedListName,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _capitalize(
                        DateFormat('EEEE d MMMM', 'fr_FR').format(now),
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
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
        if (switcher != null)
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 12),
            child: Align(alignment: Alignment.centerLeft, child: switcher),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
          child: _AddField(kind: kind),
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
  const _AddField({required this.kind});

  final ItemKind kind;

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
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: p.line),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Ajouter',
            icon: Icon(Icons.add, color: p.muted),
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
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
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
