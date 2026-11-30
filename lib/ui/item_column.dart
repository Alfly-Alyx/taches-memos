import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'app_scope.dart';
import 'item_tile.dart';

/// Colonne de tâches ou de mémos : liste des éléments et champ d'ajout.
///
/// Utilisée dans un onglet sur téléphone et comme colonne sur PC.
class ItemColumn extends StatelessWidget {
  const ItemColumn({
    super.key,
    required this.kind,
    this.showHeader = false,
    this.dragAndDrop = false,
    this.headerTrailing,
  });

  final ItemKind kind;
  final bool showHeader;
  final bool dragAndDrop;
  final Widget? headerTrailing;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final isTask = kind == ItemKind.task;
    final items = isTask ? state.openTasks : state.memos;
    final completed = isTask ? state.completedTasks : const <Item>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    isTask ? 'Tâches' : 'Mémos',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                if (isTask) const SortMenuButton(),
                ?headerTrailing,
              ],
            ),
          ),
        Expanded(
          child: items.isEmpty && completed.isEmpty
              ? _EmptyHint(kind: kind)
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    for (final i in items)
                      ItemTile(
                        key: ValueKey(i.id),
                        item: i,
                        dragAndDrop: dragAndDrop,
                      ),
                    if (completed.isNotEmpty) ...[
                      ListTile(
                        leading: Icon(
                          state.showCompleted
                              ? Icons.expand_less
                              : Icons.expand_more,
                        ),
                        title: Text('Terminées (${completed.length})'),
                        onTap: state.toggleShowCompleted,
                      ),
                      if (state.showCompleted)
                        for (final i in completed)
                          ItemTile(
                            key: ValueKey(i.id),
                            item: i,
                            dragAndDrop: dragAndDrop,
                          ),
                    ],
                  ],
                ),
        ),
        const Divider(),
        _AddField(kind: kind),
      ],
    );
  }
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
          style: Theme.of(context).textTheme.bodyLarge,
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: ValueKey('add-${widget.kind.name}'),
              controller: _controller,
              focusNode: _focus,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: isTask ? 'Ajouter une tâche' : 'Ajouter un mémo',
                border: InputBorder.none,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ),
          IconButton(
            tooltip: 'Ajouter',
            icon: const Icon(Icons.add),
            onPressed: _submit,
          ),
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
