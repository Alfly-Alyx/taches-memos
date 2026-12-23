import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_detail.dart';
import 'multi_select.dart';
import 'theme.dart';

/// Choix fait dans le menu rapide qui le ferme.
sealed class _Choice {
  const _Choice();
}

class _Run extends _Choice {
  const _Run(this.action);
  final ItemAction action;
}

class _Open extends _Choice {
  const _Open();
}

class _Select extends _Choice {
  const _Select();
}

class _ToggleDone extends _Choice {
  const _ToggleDone();
}

/// Menu d'un élément ouvert par appui long (téléphone) ou clic droit (PC)
/// (demande d'Alyx, 19/12/2026) : échéance, importance, durée et liste se
/// changent sur place, sans ouvrir la fiche ; dessous, les actions du
/// menu « … » et, sur téléphone, « Sélectionner » (l'appui long servait
/// avant à commencer la sélection multiple).
///
/// [position] : point du clic droit (PC). Sans position, le menu s'ouvre
/// en panneau depuis le bas de l'écran.
Future<void> showItemQuickMenu(
  BuildContext context,
  Item item, {
  Offset? position,
}) async {
  final selection = MultiSelectScope.maybeOf(context);
  // « Sélectionner » : dans le menu du clic droit (PC). Sur téléphone,
  // l'appui long sélectionne directement.
  final canSelect = selection != null && position != null;
  _Choice? choice;
  if (position != null) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    choice = await showMenu<_Choice>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 340),
      items: [
        _BodyEntry(
          child: _QuickMenuBody(itemId: item.id, canSelect: canSelect),
        ),
      ],
    );
  } else {
    choice = await showModalBottomSheet<_Choice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      // L'appli s'affiche sous la barre de navigation d'Android : sans
      // cette marge, « Supprimer » passait dessous (Pixel, 0.3.1).
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom:
              12 +
              MediaQuery.viewPaddingOf(ctx).bottom +
              MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: _QuickMenuBody(itemId: item.id, canSelect: false),
      ),
    );
  }
  if (choice == null || !context.mounted) return;
  final state = AppScope.read(context);
  final current = state.itemById(item.id);
  if (current == null) return;
  switch (choice) {
    case _Run(:final action):
      await runItemAction(context, action, current);
    case _Open():
      await openItem(context, current);
    case _Select():
      selection?.toggle(current.id);
    case _ToggleDone():
      await state.toggleDone(current);
  }
}

/// Entrée de menu qui contient tout le panneau (PC).
class _BodyEntry extends PopupMenuEntry<_Choice> {
  const _BodyEntry({required this.child});

  final Widget child;

  @override
  double get height => 0;

  @override
  bool represents(_Choice? value) => false;

  @override
  State<_BodyEntry> createState() => _BodyEntryState();
}

class _BodyEntryState extends State<_BodyEntry> {
  @override
  Widget build(BuildContext context) => widget.child;
}

class _QuickMenuBody extends StatelessWidget {
  const _QuickMenuBody({required this.itemId, required this.canSelect});

  final String itemId;
  final bool canSelect;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final item = state.itemById(itemId);
    if (item == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    // Lundi suivant (jamais aujourd'hui).
    final nextMonday = today.add(Duration(days: 8 - today.weekday));
    final due = item.dueDate;

    Future<void> setDue(DateTime? d) => state.updateItem(
      item,
      (i) => i.dueDate = d == null ? null : toIsoDate(d),
    );

    final durations = {15, 30, 60, 120, 240, ?item.estimateMinutes}.toList()
      ..sort();

    Widget action(
      IconData icon,
      String label,
      _Choice value, {
      bool danger = false,
    }) {
      final color = danger ? p.danger : p.muted;
      return InkWell(
        onTap: () => Navigator.pop(context, value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: danger ? p.danger : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget groupTitle(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: p.muted,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall,
          ),
        ),
        if (item.isTask) ...[
          _Section(
            icon: Icons.calendar_today_outlined,
            label: tr('Échéance'),
            children: [
              _Chip(
                text: tr('Aujourd\'hui'),
                selected: due == toIsoDate(today),
                onTap: () => setDue(today),
              ),
              _Chip(
                text: tr('Demain'),
                selected: due == toIsoDate(tomorrow),
                onTap: () => setDue(tomorrow),
              ),
              _Chip(
                text: tr('Lundi prochain'),
                selected: due == toIsoDate(nextMonday),
                onTap: () => setDue(nextMonday),
              ),
              _Chip(
                key: const ValueKey('quick-due-pick'),
                text:
                    due != null &&
                        due != toIsoDate(today) &&
                        due != toIsoDate(tomorrow) &&
                        due != toIsoDate(nextMonday)
                    ? formatDue(due, now)
                    : tr('Choisir une date…'),
                selected:
                    due != null &&
                    due != toIsoDate(today) &&
                    due != toIsoDate(tomorrow) &&
                    due != toIsoDate(nextMonday),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: due == null ? today : DateTime.parse(due),
                    firstDate: DateTime(today.year - 5),
                    lastDate: DateTime(today.year + 10),
                  );
                  if (picked != null) await setDue(picked);
                },
              ),
              _Chip(
                text: tr('Aucune'),
                selected: due == null,
                onTap: () => setDue(null),
              ),
            ],
          ),
          _Section(
            icon: Icons.flag_outlined,
            label: tr('Importance'),
            children: [
              for (final imp in Importance.values.reversed)
                _Chip(
                  text: imp == Importance.none ? tr('Aucune') : imp.label,
                  selected: item.importance == imp,
                  onTap: () =>
                      state.updateItem(item, (i) => i.importance = imp),
                ),
            ],
          ),
          _Section(
            icon: Icons.schedule_rounded,
            label: tr('Durée'),
            children: [
              for (final m in durations)
                _Chip(
                  text: formatDuration(m),
                  selected: item.estimateMinutes == m,
                  onTap: () =>
                      state.updateItem(item, (i) => i.estimateMinutes = m),
                ),
              _Chip(
                text: tr('Aucune'),
                selected: item.estimateMinutes == null,
                onTap: () =>
                    state.updateItem(item, (i) => i.estimateMinutes = null),
              ),
            ],
          ),
        ],
        if (state.lists.isNotEmpty)
          _Section(
            icon: Icons.tag_rounded,
            label: tr('Liste'),
            children: [
              _Chip(
                text: tr('Aucune'),
                selected: item.listId == null,
                onTap: () => state.updateItem(item, (i) => i.listId = null),
              ),
              for (final l in state.lists)
                _Chip(
                  text: l.name,
                  selected: item.listId == l.id,
                  onTap: () => state.updateItem(item, (i) => i.listId = l.id),
                ),
            ],
          ),
        const Divider(height: 16),
        groupTitle(tr('Actions courantes')),
        if (item.isTask)
          action(
            item.done ? Icons.undo_rounded : Icons.check_circle_outline,
            item.done ? tr('Marquer comme à faire') : tr('Marquer comme faite'),
            const _ToggleDone(),
          ),
        action(Icons.open_in_new_rounded, tr('Ouvrir'), const _Open()),
        if (canSelect)
          action(Icons.checklist_rounded, tr('Sélectionner'), const _Select()),
        action(
          actionIcon(ItemAction.delete),
          actionLabel(ItemAction.delete, item),
          const _Run(ItemAction.delete),
          danger: true,
        ),
        // Transformations et IA à part des actions courantes (demande
        // d'Alyx, 22/12/2026).
        const Divider(height: 16),
        groupTitle(tr('Transformer et IA')),
        for (final a in actionsFor(item).where(isTransformOrAi))
          action(actionIcon(a), actionLabel(a, item), _Run(a)),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.label,
    required this.children,
  });

  final IconData icon;
  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: p.muted),
              const SizedBox(width: 6),
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: p.muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: children),
        ],
      ),
    );
  }
}

/// Pastille de choix, comme dans la fiche (plus grande pour le doigt).
class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Material(
      color: selected ? p.accentSoft : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? p.accent.withValues(alpha: 0.35) : p.line,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: selected ? p.accent : p.muted,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
