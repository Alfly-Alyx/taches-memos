import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'selection.dart';
import 'supports_section.dart' show supportChoices;
import 'sync_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_tile.dart';
import 'link_picker.dart';
import 'multi_select.dart' show isDesktop;
import 'reminders_sheet.dart';
import 'theme.dart';

/// Ouvre le détail d'un élément : page entière sur téléphone, fenêtre sur PC.
Future<void> openItem(BuildContext context, Item item) {
  final host = DetailHost.maybeOf(context);
  if (host != null) {
    host.value = item.id;
    return Future.value();
  }
  final wide = MediaQuery.sizeOf(context).width >= 840;
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 720),
          child: ItemDetail(item: item),
        ),
      ),
    );
  }
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'detail'),
      builder: (_) => ItemDetail(item: item),
    ),
  );
}

class ItemDetail extends StatefulWidget {
  const ItemDetail({
    super.key,
    required this.item,
    this.embedded = false,
    this.onClose,
  });

  final Item item;

  /// Affiché dans le panneau de droite (PC) plutôt que dans une page.
  final bool embedded;
  final VoidCallback? onClose;

  @override
  State<ItemDetail> createState() => _ItemDetailState();
}

class _ItemDetailState extends State<ItemDetail> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  Timer? _debounce;
  late AppState _state;

  /// Dernier titre et dernière note chargés dans les champs (ou enregistrés
  /// depuis la fiche). Un champ qui n'en diffère pas n'a pas été modifié
  /// ici : il n'est jamais réenregistré par-dessus une version plus récente
  /// (Reformuler, Fusionner, synchronisation, IA).
  late String _shownTitle;
  late String _shownBody;

  Item get item => widget.item;

  @override
  void initState() {
    super.initState();
    _shownTitle = item.title;
    _shownBody = item.body;
    _title = TextEditingController(text: item.title);
    _body = TextEditingController(text: item.body);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.read(context);
    // Appelé à chaque changement de l'état (build dépend d'AppScope.of) :
    // l'élément a pu être modifié ailleurs.
    _refreshFromItem();
  }

  /// Met les champs à jour si l'élément a changé hors de la fiche. Un champ
  /// en cours de modification garde le texte tapé ; l'autre version est
  /// proposée par un message, pour ne pas la perdre sans le dire.
  void _refreshFromItem() {
    var conflict = false;
    final title = item.title;
    if (title != _shownTitle) {
      final typed = _title.text.trim();
      if (typed == _shownTitle || typed == title) {
        if (_title.text != title) _setText(_title, title);
      } else {
        conflict = true;
      }
      _shownTitle = title;
    }
    final body = item.body;
    if (body != _shownBody) {
      final typed = _body.text;
      if (typed == _shownBody || typed == body) {
        if (typed != body) _setText(_body, body);
      } else {
        conflict = true;
      }
      _shownBody = body;
    }
    if (conflict) {
      final received = (title, body);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 10),
            content: Text(
              tr(
                'Cet élément a été modifié ailleurs pendant votre saisie. Votre texte est gardé.',
              ),
            ),
            action: SnackBarAction(
              label: tr('Autre version'),
              onPressed: () => _takeReceived(received.$1, received.$2),
            ),
          ),
        );
      });
    }
  }

  static void _setText(TextEditingController c, String text) =>
      c.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );

  /// Remplace le texte tapé par la version reçue d'ailleurs.
  void _takeReceived(String title, String body) {
    if (!mounted) return;
    _debounce?.cancel();
    _setText(_title, title);
    _setText(_body, body);
    // La saisie a peut-être déjà été enregistrée : la version reçue la
    // remplace.
    if (item.deleted || (item.title == title && item.body == body)) return;
    _shownTitle = title;
    _shownBody = body;
    _state.updateItem(item, (i) {
      i.title = title;
      i.body = body;
    });
  }

  @override
  void dispose() {
    _flushText();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _flushText);
  }

  /// Enregistre le titre et le texte modifiés dans la fiche, et eux seuls.
  void _flushText() {
    _debounce?.cancel();
    if (item.deleted) return;
    final title = _title.text.trim();
    final body = _body.text;
    final titleChanged = title.isNotEmpty && title != _shownTitle;
    final bodyChanged = body != _shownBody;
    if (!titleChanged && !bodyChanged) return;
    if (titleChanged) _shownTitle = title;
    if (bodyChanged) _shownBody = body;
    _state.updateItem(item, (i) {
      if (titleChanged) i.title = title;
      if (bodyChanged) i.body = body;
    });
  }

  /// Change le support de la tâche. Elle peut changer d'identifiant : sa
  /// fiche est alors rouverte.
  Future<void> _moveTo(String? target) async {
    _flushText();
    final navigator = Navigator.of(context);
    final host = DetailHost.maybeOf(context);
    final moved = await SyncScope.read(context).supports.move(item, target);
    if (moved.id == item.id || !mounted) return;
    if (host != null) {
      host.value = moved.id;
      return;
    }
    navigator.pop();
    await openItem(navigator.context, moved);
  }

  void _close() => widget.onClose != null
      ? widget.onClose!()
      : Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final linked = state.linkedItems(item);
    final isTask = item.isTask;

    final desktop = isDesktop(context);
    final content = ListView(
      key: const ValueKey('detail-scroll'),
      padding: EdgeInsets.fromLTRB(24, widget.embedded ? 4 : 12, 24, 32),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isTask)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 10),
                child: RoundCheck(
                  value: item.done,
                  size: 22,
                  onChanged: () => state.toggleDone(item),
                ),
              ),
            Expanded(
              child: TextField(
                controller: _title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  decoration: item.done ? TextDecoration.lineThrough : null,
                  color: item.done ? p.muted : p.text,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  hintText: tr('Titre'),
                  contentPadding: EdgeInsets.symmetric(vertical: 6),
                ),
                maxLines: null,
                onChanged: (_) => _scheduleSave(),
              ),
            ),
          ],
        ),
        // Réglages en pastilles, à toucher pour les changer (maquette
        // validée par Alyx, 23/12/2026).
        const SizedBox(height: 12),
        Wrap(
          key: const ValueKey('detail-pills'),
          spacing: 8,
          runSpacing: 8,
          children: [
            if (isTask) ...[
              _DuePill(item: item),
              _ReminderPill(item: item),
              _ImportancePill(item: item),
              _DurationPill(item: item),
            ],
            _ListPill(item: item),
            if (isTask && SyncScope.of(context).supports.choosable)
              _SupportPill(item: item, onMove: _moveTo),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            desktop
                ? tr('Cliquez sur une pastille pour la changer')
                : tr('Touchez une pastille pour la changer'),
            style: theme.textTheme.bodySmall?.copyWith(color: p.faint),
          ),
        ),
        if (isTask) ...[const SizedBox(height: 22), StepsSection(task: item)],
        const SizedBox(height: 22),
        if (isTask) _SectionTitle(tr('Note')),
        TextField(
          key: const ValueKey('detail-note'),
          controller: _body,
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
          decoration: isTask
              ? InputDecoration(
                  hintText: tr('Écrire une note…'),
                  filled: false,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.line),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.accent),
                  ),
                  contentPadding: const EdgeInsets.all(12),
                )
              : InputDecoration(
                  hintText: tr('Écrivez ici…'),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 4),
                ),
          minLines: isTask ? 2 : 12,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => _scheduleSave(),
        ),
        const SizedBox(height: 22),
        _LinksSection(item: item, linked: linked),
        if (isTask && !item.done) ...[
          const SizedBox(height: 22),
          _SuggestionSection(task: item),
        ],
        const SizedBox(height: 18),
        Text(
          tr('Modifié {v}', {'v': _when(item.updatedAt)}),
          style: theme.textTheme.bodySmall?.copyWith(color: p.faint),
        ),
      ],
    );

    // En bas : « Supprimer » et « Terminer la tâche », bien visibles.
    final footer = Container(
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.line)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            OutlinedButton.icon(
              key: const ValueKey('detail-delete'),
              style: OutlinedButton.styleFrom(
                foregroundColor: p.danger,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
              label: Text(tr('Supprimer')),
              onPressed: () async {
                final gone = await runItemAction(
                  context,
                  ItemAction.delete,
                  item,
                );
                if (gone) _close();
              },
            ),
            if (isTask) ...[
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('detail-done'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: Icon(
                    item.done ? Icons.undo_rounded : Icons.check_rounded,
                    size: 18,
                  ),
                  label: Text(
                    item.done
                        ? tr('Remettre à faire')
                        : tr('Terminer la tâche'),
                  ),
                  onPressed: () => state.toggleDone(item),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: content),
        footer,
      ],
    );

    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 12, 4),
            child: Row(
              children: [
                Icon(
                  isTask
                      ? Icons.check_circle_outline_rounded
                      : Icons.sticky_note_2_outlined,
                  size: 16,
                  color: p.muted,
                ),
                const SizedBox(width: 6),
                Text(
                  item.kind.label,
                  style: theme.textTheme.labelMedium?.copyWith(color: p.muted),
                ),
                const Spacer(),
                ItemActionsButton(item: item, onDeleted: _close),
                IconButton(
                  tooltip: tr('Fermer (Échap)'),
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: _close,
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      );
    }

    return Scaffold(
      backgroundColor: p.card,
      appBar: AppBar(
        backgroundColor: p.card,
        title: Text(item.kind.label),
        actions: [ItemActionsButton(item: item, onDeleted: _close)],
      ),
      body: body,
    );
  }

  static String _when(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final time = DateFormat.Hm(AppLanguage.intlLocale).format(d);
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return tr('aujourd\'hui à {time}', {'time': time});
    }
    return tr('le {v} à {time}', {
      'v': DateFormat('d MMMM y', AppLanguage.intlLocale).format(d),
      'time': time,
    });
  }
}

/// Titre de section du détail (Étapes, Note, Liens).
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: sectionTitleStyle(context)),
  );
}

TextStyle? sectionTitleStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .labelMedium
    ?.copyWith(
      color: Palette.of(context).muted,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );

/// Pastille d'un réglage : remplie quand il a une valeur, discrète
/// (« + Durée ») quand il est vide.
class _DetailPill extends StatelessWidget {
  const _DetailPill({
    required this.icon,
    required this.text,
    required this.empty,
    this.danger = false,
  });

  final IconData icon;
  final String text;
  final bool empty;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final fg = empty
        ? p.muted
        : danger
        ? p.danger
        : p.accent;
    final bg = empty
        ? Colors.transparent
        : danger
        ? p.danger.withValues(alpha: 0.08)
        : p.accentSoft;
    final border = empty
        ? p.line
        : (danger ? p.danger : p.accent).withValues(alpha: 0.35);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: ShapeDecoration(
        color: bg,
        shape: StadiumBorder(side: BorderSide(color: border)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              empty ? '+ $text' : text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: fg,
                fontWeight: empty ? FontWeight.w500 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Menu déroulant ouvert par une pastille.
class _PillMenu<T> extends StatelessWidget {
  const _PillMenu({
    super.key,
    required this.tooltip,
    required this.items,
    required this.onSelected,
    required this.child,
  });

  final String tooltip;
  final List<PopupMenuEntry<T>> items;
  final void Function(T) onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    tooltip: tooltip,
    position: PopupMenuPosition.under,
    onSelected: onSelected,
    itemBuilder: (_) => items,
    child: child,
  );
}

class _DuePill extends StatelessWidget {
  const _DuePill({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = item.dueDate;
    final overdue =
        due != null && !item.done && DateTime.parse(due).isBefore(today);
    return _PillMenu<int>(
      key: const ValueKey('detail-due'),
      tooltip: tr('Échéance'),
      onSelected: (c) async {
        DateTime? date;
        switch (c) {
          case 0:
            date = today;
          case 1:
            date = today.add(const Duration(days: 1));
          case 2:
            date = today.add(Duration(days: 8 - today.weekday));
          case 3:
            date = await showDatePicker(
              context: context,
              initialDate: due == null ? today : DateTime.parse(due),
              firstDate: DateTime(today.year - 5),
              lastDate: DateTime(today.year + 10),
            );
            if (date == null) return;
          default:
            date = null;
        }
        await state.updateItem(
          item,
          (i) => i.dueDate = date == null ? null : toIsoDate(date),
        );
      },
      items: [
        PopupMenuItem(value: 0, height: 38, child: Text(tr('Aujourd\'hui'))),
        PopupMenuItem(value: 1, height: 38, child: Text(tr('Demain'))),
        PopupMenuItem(value: 2, height: 38, child: Text(tr('Lundi prochain'))),
        PopupMenuItem(
          value: 3,
          height: 38,
          child: Text(tr('Choisir une date…')),
        ),
        if (due != null)
          PopupMenuItem(value: 4, height: 38, child: Text(tr('Aucune'))),
      ],
      child: _DetailPill(
        icon: Icons.calendar_today_outlined,
        text: due == null ? tr('Échéance') : formatDue(due, now),
        empty: due == null,
        danger: overdue,
      ),
    );
  }
}

class _ReminderPill extends StatelessWidget {
  const _ReminderPill({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final rules = item.reminders?.rules ?? const [];
    return Tooltip(
      message: tr('Rappels'),
      child: InkWell(
        key: const ValueKey('detail-reminders'),
        customBorder: const StadiumBorder(),
        onTap: () => showReminders(context, item),
        child: _DetailPill(
          icon: Icons.notifications_outlined,
          text: switch (rules.length) {
            0 => tr('Rappel'),
            1 => formatReminder(rules.single),
            final n => tr('{n} rappels', {'n': n}),
          },
          // Sans échéance, les rappels réglés sont en attente.
          empty: rules.isEmpty || item.dueDate == null,
        ),
      ),
    );
  }
}

class _ImportancePill extends StatelessWidget {
  const _ImportancePill({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final imp = item.importance;
    return _PillMenu<Importance>(
      key: const ValueKey('detail-importance'),
      tooltip: tr('Importance'),
      onSelected: (v) => state.updateItem(item, (i) => i.importance = v),
      items: [
        for (final v in Importance.values.reversed)
          CheckedPopupMenuItem(
            value: v,
            height: 38,
            checked: v == imp,
            child: Text(v == Importance.none ? tr('Aucune') : v.label),
          ),
      ],
      child: _DetailPill(
        icon: imp == Importance.high
            ? Icons.flag_rounded
            : Icons.outlined_flag_rounded,
        text: imp == Importance.none
            ? tr('Importance')
            : tr('Importance {v}', {'v': imp.label.toLowerCase()}),
        empty: imp == Importance.none,
        // « Importance haute » en rouge, comme dans la liste.
        danger: imp == Importance.high,
      ),
    );
  }
}

class _DurationPill extends StatelessWidget {
  const _DurationPill({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final m = item.estimateMinutes;
    return _PillMenu<int>(
      key: const ValueKey('detail-duration'),
      tooltip: tr('Durée estimée'),
      onSelected: (v) =>
          state.updateItem(item, (i) => i.estimateMinutes = v < 0 ? null : v),
      items: [
        for (final c in {...durationChoices, ?m})
          CheckedPopupMenuItem(
            value: c,
            height: 36,
            checked: c == m,
            child: Text(formatDuration(c)),
          ),
        if (m != null)
          PopupMenuItem(value: -1, height: 36, child: Text(tr('Aucune'))),
      ],
      child: _DetailPill(
        icon: Icons.schedule_rounded,
        text: m == null ? tr('Durée') : formatDuration(m),
        empty: m == null,
      ),
    );
  }
}

class _ListPill extends StatelessWidget {
  const _ListPill({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final current = state.listById(item.listId);
    return _PillMenu<String>(
      key: const ValueKey('detail-list'),
      tooltip: tr('Changer de liste'),
      onSelected: (v) =>
          state.updateItem(item, (i) => i.listId = v.isEmpty ? null : v),
      items: [
        CheckedPopupMenuItem(
          value: '',
          height: 36,
          checked: current == null,
          child: Text(tr('Aucune')),
        ),
        for (final l in state.lists)
          CheckedPopupMenuItem(
            value: l.id,
            height: 36,
            checked: current?.id == l.id,
            child: Text(l.name),
          ),
      ],
      child: _DetailPill(
        icon: Icons.tag_rounded,
        text: current?.name ?? tr('Liste'),
        empty: current == null,
      ),
    );
  }
}

/// Support où est la tâche (mode combiné).
class _SupportPill extends StatelessWidget {
  const _SupportPill({required this.item, required this.onMove});

  final Item item;
  final Future<void> Function(String? target) onMove;

  @override
  Widget build(BuildContext context) {
    final c = SyncScope.of(context);
    final on = AppScope.of(context).supportsOf(item.id);
    bool here(String? key) => key == null ? on.isEmpty : on.contains(key);
    return _PillMenu<String>(
      key: const ValueKey('detail-support'),
      tooltip: tr('Changer de support'),
      onSelected: (v) {
        final target = v.isEmpty ? null : v;
        if (here(target) && on.length < 2) return;
        onMove(target);
      },
      items: [
        for (final (key, name) in supportChoices(c))
          CheckedPopupMenuItem(
            value: key ?? '',
            height: 36,
            checked: here(key),
            child: Text(name),
          ),
      ],
      child: _DetailPill(
        icon: Icons.cloud_outlined,
        text: on.isEmpty
            ? c.mainStorageLabel
            : on.map(c.supports.nameOf).join(', '),
        empty: false,
      ),
    );
  }
}

/// Section « Liens » : mémos (ou tâches) liés et, pour une tâche, les
/// tâches qu'elle attend (avant : « Dépend de »).
class _LinksSection extends StatelessWidget {
  const _LinksSection({required this.item, required this.linked});

  final Item item;
  final List<Item> linked;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final isTask = item.isTask;
    final deps = isTask ? state.dependenciesOf(item) : const <Item>[];
    final dependents = isTask ? state.dependentsOf(item) : const <Item>[];

    Widget row(Item other, {required bool dep}) => ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      minLeadingWidth: 20,
      leading: Icon(
        dep
            ? Icons.hourglass_empty_rounded
            : other.isTask
            ? (other.done
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded)
            : Icons.sticky_note_2_outlined,
        size: 18,
        color: p.muted,
      ),
      title: Text(
        other.title,
        style: other.done
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: Text(dep ? tr('Attend cette tâche') : other.kind.label),
      onTap: () => openItem(context, other),
      trailing: IconButton(
        tooltip: dep ? tr('Ne plus attendre') : tr('Retirer le lien'),
        iconSize: 18,
        icon: Icon(dep ? Icons.close_rounded : Icons.link_off_rounded),
        onPressed: () => dep
            ? state.removeDependency(item, other)
            : state.unlink(item, other),
      ),
    );

    Widget add(String key, IconData icon, String text, VoidCallback onTap) =>
        InkWell(
          key: ValueKey(key),
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: _DetailPill(icon: icon, text: text, empty: true),
        );

    return Column(
      key: const ValueKey('detail-links'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionTitle(tr('Liens')),
        for (final o in linked) row(o, dep: false),
        for (final d in deps) row(d, dep: true),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            add(
              'detail-link',
              Icons.link_rounded,
              isTask ? tr('Lier un mémo') : tr('Lier une tâche'),
              () => runItemAction(context, ItemAction.link, item),
            ),
            if (isTask)
              add(
                'detail-wait',
                Icons.hourglass_empty_rounded,
                tr('Attend une autre tâche'),
                () async {
                  final other = await showItemPicker(
                    context,
                    title: tr('Cette tâche attend…'),
                    emptyText: tr('Aucune tâche disponible'),
                    candidates: (q) => state.dependencyCandidates(item, q),
                  );
                  if (other != null) await state.addDependency(item, other);
                },
              ),
          ],
        ),
        if (dependents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('Bloque : {v}', {
                'v': dependents.map((t) => t.title).join(', '),
              }),
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// Suggestions (IA ou règles) : échéance, importance, durée, dépendances.
/// Rien n'est appliqué sans un clic.
class _SuggestionSection extends StatefulWidget {
  const _SuggestionSection({required this.task});

  final Item task;

  @override
  State<_SuggestionSection> createState() => _SuggestionSectionState();
}

class _SuggestionSectionState extends State<_SuggestionSection> {
  bool _loading = false;
  String? _error;

  Future<void> _ask() async {
    final ai = AiScope.read(context);
    final state = AppScope.read(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await ai.run(
        (a) => a.suggest(widget.task, state.allOpenTasks, DateTime.now()),
      );
      await ai.storeSuggestion(widget.task.id, s);
      if (s.isEmpty) _error = tr('Aucune suggestion.');
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.of(context);
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final task = widget.task;
    final s = ai.suggestionFor(task.id);
    final chips = <Widget>[];
    if (s != null) {
      if (s.dueDate != null) {
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.event_outlined),
            label: Text(
              tr('Échéance : {v}', {
                'v': formatDue(s.dueDate!, DateTime.now()),
              }),
            ),
            onPressed: () => ai.applySuggestion(
              task,
              s,
              importance: false,
              duration: false,
              deps: false,
            ),
          ),
        );
      }
      if (s.importance != null && s.importance != Importance.none) {
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.flag_outlined),
            label: Text(
              tr('Importance {v}', {'v': s.importance!.label.toLowerCase()}),
            ),
            onPressed: () => ai.applySuggestion(
              task,
              s,
              due: false,
              duration: false,
              deps: false,
            ),
          ),
        );
      }
      if (s.estimateMinutes != null) {
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.timer_outlined),
            label: Text(formatDuration(s.estimateMinutes!)),
            onPressed: () => ai.applySuggestion(
              task,
              s,
              due: false,
              importance: false,
              deps: false,
            ),
          ),
        );
      }
      for (final id in s.dependsOn) {
        final other = state.itemById(id);
        if (other == null) continue;
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.account_tree_outlined),
            label: Text(tr('Après : {title}', {'title': other.title})),
            onPressed: () => state.addDependency(task, other),
          ),
        );
      }
    }
    // Suggestion déjà appliquée par l'IA : l'explication et le premier pas
    // restent lisibles.
    final note = s == null ? state.aiNote(task.id) : const <String, dynamic>{};
    final raison = s?.reason ?? (note['raison'] as String? ?? '');
    final pas = s?.firstStep ?? note['premier_pas'] as String?;
    final pasPris =
        pas == null || task.done || task.steps.any((x) => x.title == pas);
    final p = Palette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_outlined, size: 18, color: p.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ai.hasModel
                        ? tr('Suggestions de l\'IA')
                        : tr('Suggestions'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (_loading)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  TextButton(
                    onPressed: _ask,
                    child: Text(s == null ? tr('Proposer') : tr('Recommencer')),
                  ),
              ],
            ),
            if (raison.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(raison, style: theme.textTheme.bodySmall),
              ),
            if (ai.wasBoosted(task))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr('Échéance dépassée : l\'IA a relevé l\'importance.'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (!pasPris) ...[
              const SizedBox(height: 6),
              Text(
                tr('Pour démarrer : {pas}', {'pas': pas}),
                style: theme.textTheme.bodyMedium,
              ),
              TextButton.icon(
                key: const ValueKey('first-step'),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(tr('Ajouter comme étape')),
                onPressed: () => state.addStep(task, pas),
              ),
            ],
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: chips),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () => ai.applySuggestion(task, s!),
                    child: Text(tr('Tout appliquer')),
                  ),
                  TextButton(
                    onPressed: () => ai.dismissSuggestion(task.id),
                    child: Text(tr('Ignorer')),
                  ),
                ],
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_error!, style: theme.textTheme.bodySmall),
              ),
            if (s == null && _error == null && !ai.hasModel)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr(
                    'Sans modèle d\'IA, seules les indications écrites dans le titre sont reconnues. Voir « IA locale ».',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Étapes d'une tâche : à cocher, renommer, supprimer, réordonner, et
/// champ « Ajouter une étape ».
class StepsSection extends StatelessWidget {
  const StepsSection({super.key, required this.task});

  final Item task;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final steps = task.steps;
    return Column(
      key: const ValueKey('steps'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(tr('Étapes'), style: sectionTitleStyle(context)),
            if (steps.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                tr('{done} sur {total}', {
                  'done': task.stepsDone,
                  'total': steps.length,
                }),
                style: theme.textTheme.bodySmall?.copyWith(color: p.faint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: task.stepsDone / steps.length,
                    minHeight: 4,
                    backgroundColor: p.line,
                    color: p.accent,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          padding: EdgeInsets.zero,
          onReorderItem: (from, to) => state.moveStep(task, from, to),
          children: [
            for (var i = 0; i < steps.length; i++)
              _StepRow(
                key: ValueKey(steps[i].id),
                task: task,
                step: steps[i],
                index: i,
              ),
          ],
        ),
        _AddStepField(task: task),
      ],
    );
  }
}

class _StepRow extends StatefulWidget {
  const _StepRow({
    super.key,
    required this.task,
    required this.step,
    required this.index,
  });

  final Item task;
  final TaskStep step;
  final int index;

  @override
  State<_StepRow> createState() => _StepRowState();
}

class _StepRowState extends State<_StepRow> {
  late final TextEditingController _text = TextEditingController(
    text: widget.step.title,
  );
  final _focus = FocusNode();
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(_StepRow old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != widget.step.title) {
      _text.text = widget.step.title;
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (_text.text.trim() == widget.step.title) return;
    AppScope.read(context).renameStep(widget.task, widget.step.id, _text.text);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final done = widget.step.done;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        decoration: BoxDecoration(
          color: _hover ? p.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: widget.index,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 16,
                    color: _hover || !isDesktopPlatform
                        ? p.faint
                        : Colors.transparent,
                  ),
                ),
              ),
            ),
            RoundCheck(
              value: done,
              size: 16,
              onChanged: () => state.toggleStep(widget.task, widget.step.id),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _text,
                focusNode: _focus,
                style: theme.textTheme.bodyMedium?.copyWith(
                  decoration: done ? TextDecoration.lineThrough : null,
                  decorationColor: p.faint,
                  color: done ? p.muted : p.text,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                ),
                onSubmitted: (_) => _commit(),
              ),
            ),
            IconButton(
              tooltip: tr('Supprimer l\'étape'),
              iconSize: 16,
              visualDensity: VisualDensity.compact,
              color: _hover || !isDesktopPlatform
                  ? p.faint
                  : Colors.transparent,
              icon: const Icon(Icons.close_rounded),
              onPressed: () => state.removeStep(widget.task, widget.step.id),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddStepField extends StatefulWidget {
  const _AddStepField({required this.task});

  final Item task;

  @override
  State<_AddStepField> createState() => _AddStepFieldState();
}

class _AddStepFieldState extends State<_AddStepField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final t = _text.text;
    if (t.trim().isEmpty) return;
    _text.clear();
    await AppScope.read(context).addStep(widget.task, t);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Row(
      children: [
        const SizedBox(width: 20),
        Icon(Icons.add_rounded, size: 18, color: p.accent),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            key: const ValueKey('add-step'),
            controller: _text,
            focusNode: _focus,
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(
              isDense: true,
              hintText: tr('Ajouter une étape'),
              hintStyle: TextStyle(color: p.accent),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
            ),
            textInputAction: TextInputAction.done,
            // Garde le focus : le clavier ne se ferme pas entre deux étapes.
            onEditingComplete: () {},
            onSubmitted: (_) => _add(),
          ),
        ),
      ],
    );
  }
}
