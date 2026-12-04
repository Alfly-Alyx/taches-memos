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
/// ([showHeader]), la vue a un grand titre (Tâches ou Mémos), une ligne
/// d'information (date, nombre, liste choisie), le champ d'ajout, puis les
/// éléments, dans une colonne centrée et aérée.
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

  /// Largeur maximale du contenu sur PC.
  static const maxContentWidth = 760.0;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final isTask = kind == ItemKind.task;
    final items = isTask ? state.openTasks : state.memos;
    final completed = isTask ? state.completedTasks : const <Item>[];

    final rows = <Widget>[
      for (final i in items)
        ItemTile(key: ValueKey(i.id), item: i, hoverActions: showHeader),
      if (completed.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 4),
          child: Row(
            children: [
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: p.muted,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: AnimatedRotation(
                  turns: state.showCompleted ? 0.25 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: const Icon(Icons.chevron_right_rounded, size: 18),
                ),
                label: Text('Terminées (${completed.length})'),
                onPressed: state.toggleShowCompleted,
              ),
              Expanded(child: Divider(color: p.line)),
            ],
          ),
        ),
        if (state.showCompleted)
          for (final i in completed)
            ItemTile(key: ValueKey(i.id), item: i, hoverActions: showHeader),
      ],
    ];

    final empty = items.isEmpty && completed.isEmpty;

    if (!showHeader) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: empty
                ? _EmptyHint(kind: kind)
                : ListView(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                    children: rows,
                  ),
          ),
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
    final count = isTask
        ? (items.isEmpty
              ? 'Rien à faire'
              : items.length == 1
              ? '1 tâche à faire'
              : '${items.length} tâches à faire')
        : (items.isEmpty
              ? 'Aucun mémo'
              : items.length == 1
              ? '1 mémo'
              : '${items.length} mémos');
    final info = [
      _capitalize(DateFormat('EEEE d MMMM', 'fr_FR').format(now)),
      count,
    ].join('  ·  ');

    Widget centered(Widget child, {EdgeInsets? padding}) => Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: maxContentWidth),
        child: Padding(
          padding: padding ?? const EdgeInsets.symmetric(horizontal: 40),
          child: child,
        ),
      ),
    );

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: centered(
            padding: const EdgeInsets.fromLTRB(48, 44, 32, 0),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _TitleIcon(kind: kind),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text.rich(
                              TextSpan(
                                text: isTask ? 'Tâches' : 'Mémos',
                                children: [
                                  if (listName != null)
                                    TextSpan(
                                      text: '  $listName',
                                      style: TextStyle(color: p.faint),
                                    ),
                                ],
                              ),
                              style: theme.textTheme.headlineMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.only(left: 44),
                        child: Text(
                          info,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: p.muted,
                          ),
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
        ),
        SliverToBoxAdapter(
          child: centered(
            padding: const EdgeInsets.fromLTRB(38, 22, 40, 10),
            _AddField(kind: kind, desktop: true),
          ),
        ),
        if (empty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyHint(kind: kind),
          )
        else
          SliverToBoxAdapter(
            child: centered(
              padding: const EdgeInsets.fromLTRB(38, 0, 40, 48),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          ),
      ],
    );
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Pastille à gauche du titre de la vue.
class _TitleIcon extends StatelessWidget {
  const _TitleIcon({required this.kind});

  final ItemKind kind;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(
        kind == ItemKind.task
            ? Icons.check_circle_outline_rounded
            : Icons.sticky_note_2_outlined,
        size: 19,
        color: p.accent,
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.kind});

  final ItemKind kind;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final isTask = kind == ItemKind.task;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 80),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: p.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                isTask ? Icons.done_all_rounded : Icons.edit_note_rounded,
                size: 30,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isTask ? 'Aucune tâche' : 'Aucun mémo',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              isTask
                  ? 'Ajoutez ce que vous avez à faire, ou profitez du calme.'
                  : 'Notez une idée, un code, une adresse…',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Champ « Nouvelle tâche » / « Nouveau mémo ».
///
/// Sur PC : une ligne discrète (bouton + et texte d'indication) qui devient
/// une carte avec ombre légère quand elle a le focus.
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
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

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
    final theme = Theme.of(context);
    final focused = _focus.hasFocus;
    final raised = focused || !widget.desktop;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: raised
              ? p.card
              : _hover
              ? p.hover
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: focused
                ? p.accent.withValues(alpha: 0.6)
                : raised
                ? p.line
                : Colors.transparent,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: p.accent.withValues(alpha: 0.12),
                    blurRadius: 0,
                    spreadRadius: 3,
                  ),
                ]
              : null,
        ),
        child: Row(
          children: [
            const SizedBox(width: 10),
            InkResponse(
              onTap: _controller.text.trim().isEmpty
                  ? () => _focus.requestFocus()
                  : _submit,
              radius: 16,
              child: Tooltip(
                message: 'Ajouter',
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: focused ? p.accent : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: focused ? p.accent : p.faint,
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: 16,
                    color: focused ? p.onAccent : p.muted,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: ValueKey('add-${widget.kind.name}'),
                controller: _controller,
                focusNode: _focus,
                textInputAction: TextInputAction.done,
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: isTask ? 'Nouvelle tâche' : 'Nouveau mémo',
                  hintStyle: theme.textTheme.bodyLarge?.copyWith(
                    color: p.faint,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.symmetric(
                    vertical: widget.desktop ? 11 : 14,
                  ),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
            ),
            if (focused && widget.desktop)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  'Entrée pour ajouter',
                  style: theme.textTheme.bodySmall?.copyWith(color: p.faint),
                ),
              )
            else
              const SizedBox(width: 12),
          ],
        ),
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
      icon: const Icon(Icons.swap_vert_rounded, size: 20),
      position: PopupMenuPosition.under,
      initialValue: state.taskSort,
      onSelected: state.setTaskSort,
      itemBuilder: (_) => [
        for (final s in TaskSort.values)
          CheckedPopupMenuItem(
            value: s,
            height: 36,
            checked: s == state.taskSort,
            child: Text(s.label),
          ),
      ],
    );
  }
}
