import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'selection.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_tile.dart';
import 'link_picker.dart';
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

    final content = ListView(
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
        Padding(
          padding: EdgeInsets.only(left: isTask ? 36 : 0, top: 2),
          child: Text(
            tr('Modifié {v}', {'v': _when(item.updatedAt)}),
            style: theme.textTheme.bodySmall?.copyWith(color: p.faint),
          ),
        ),
        const SizedBox(height: 18),
        if (isTask) ..._taskFields(context),
        _PropertyRow(
          icon: Icons.tag_rounded,
          label: tr('Liste'),
          child: _ListField(item: item),
        ),
        if (isTask) ...[const SizedBox(height: 18), StepsSection(task: item)],
        const SizedBox(height: 14),
        Divider(color: p.line),
        const SizedBox(height: 10),
        TextField(
          controller: _body,
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
          decoration: InputDecoration(
            hintText: isTask ? tr('Ajouter une note…') : tr('Écrivez ici…'),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
          ),
          minLines: isTask ? 3 : 12,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => _scheduleSave(),
        ),
        if (isTask && !item.done) ...[
          const SizedBox(height: 16),
          _SuggestionSection(task: item),
        ],
        if (isTask) ...[
          const SizedBox(height: 24),
          _DependencySection(task: item),
        ],
        const SizedBox(height: 24),
        _LinkedSection(item: item, linked: linked),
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
          Expanded(child: content),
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
      body: content,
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

  List<Widget> _taskFields(BuildContext context) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final today = DateTime.now();
    final overdue =
        item.dueDate != null &&
        !item.done &&
        DateTime.parse(item.dueDate!)
            .isBefore(DateTime(today.year, today.month, today.day));
    return [
      _PropertyRow(
        icon: Icons.calendar_today_outlined,
        label: tr('Échéance'),
        child: Row(
          children: [
            Flexible(
              child: _PropButton(
                text: item.dueDate == null
                    ? tr('Ajouter une échéance')
                    : formatDue(item.dueDate!, today),
                placeholder: item.dueDate == null,
                color: overdue ? p.danger : null,
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: item.dueDate == null
                        ? today
                        : DateTime.parse(item.dueDate!),
                    firstDate: DateTime(today.year - 5),
                    lastDate: DateTime(today.year + 10),
                  );
                  if (picked != null) {
                    await state.updateItem(
                      item,
                      (i) => i.dueDate = toIsoDate(picked),
                    );
                  }
                },
              ),
            ),
            if (item.dueDate != null)
              IconButton(
                tooltip: tr('Retirer l\'échéance'),
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded),
                onPressed: () =>
                    state.updateItem(item, (i) => i.dueDate = null),
              ),
          ],
        ),
      ),
      _PropertyRow(
        icon: Icons.flag_outlined,
        label: tr('Importance'),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final imp in Importance.values)
              _Pill(
                text: imp == Importance.none ? tr('Aucune') : imp.label,
                selected: item.importance == imp,
                onTap: () => state.updateItem(item, (i) => i.importance = imp),
              ),
          ],
        ),
      ),
      _PropertyRow(
        icon: Icons.schedule_rounded,
        label: tr('Durée'),
        child: PopupMenuButton<int?>(
          tooltip: tr('Durée estimée'),
          position: PopupMenuPosition.under,
          onSelected: (v) =>
              state.updateItem(item, (i) => i.estimateMinutes = v),
          itemBuilder: (_) => [
            PopupMenuItem(value: null, height: 36, child: Text(tr('Aucune'))),
            for (final m in {...durationChoices, ?item.estimateMinutes})
              CheckedPopupMenuItem(
                value: m,
                height: 36,
                checked: m == item.estimateMinutes,
                child: Text(formatDuration(m)),
              ),
          ],
          child: _PropButton(
            text: item.estimateMinutes == null
                ? tr('Estimer la durée')
                : formatDuration(item.estimateMinutes!),
            placeholder: item.estimateMinutes == null,
          ),
        ),
      ),
    ];
  }
}

/// Ligne de propriété du détail : icône, libellé, valeur modifiable.
class _PropertyRow extends StatelessWidget {
  const _PropertyRow({
    required this.icon,
    required this.label,
    required this.child,
  });

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 16, color: p.faint),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: p.muted),
            ),
          ),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: child),
          ),
        ],
      ),
    );
  }
}

/// Valeur cliquable d'une propriété (fond au survol).
class _PropButton extends StatelessWidget {
  const _PropButton({
    required this.text,
    this.onTap,
    this.placeholder = false,
    this.color,
  });

  final String text;
  final VoidCallback? onTap;
  final bool placeholder;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final label = Text(
      text,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: color ?? (placeholder ? p.faint : p.text),
        fontWeight: placeholder ? null : FontWeight.w500,
      ),
    );
    const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);
    if (onTap == null) return Padding(padding: padding, child: label);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Padding(padding: padding, child: label),
    );
  }
}

/// Pastille de choix (importance).
class _Pill extends StatelessWidget {
  const _Pill({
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
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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

/// Titre de section du détail, avec une action à droite.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.actionLabel,
    required this.actionIcon,
    required this.onAction,
  });

  final String title;
  final String actionLabel;
  final IconData actionIcon;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(color: p.muted),
          ),
        ),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: p.muted,
            visualDensity: VisualDensity.compact,
          ),
          icon: Icon(actionIcon, size: 16),
          label: Text(actionLabel),
          onPressed: onAction,
        ),
      ],
    );
  }
}

/// Choix de la liste d'un élément.
class _ListField extends StatelessWidget {
  const _ListField({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final current = state.listById(item.listId);
    return PopupMenuButton<String>(
      tooltip: tr('Changer de liste'),
      position: PopupMenuPosition.under,
      onSelected: (v) =>
          state.updateItem(item, (i) => i.listId = v.isEmpty ? null : v),
      itemBuilder: (_) => [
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
      child: _PropButton(
        text: current?.name ?? tr('Aucune'),
        placeholder: current == null,
      ),
    );
  }
}

/// Section « Mémos liés » / « Tâches liées ».
class _LinkedSection extends StatelessWidget {
  const _LinkedSection({required this.item, required this.linked});

  final Item item;
  final List<Item> linked;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final title = item.isTask ? tr('Mémos liés') : tr('Tâches liées');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          title: '$title (${linked.length})',
          actionLabel: tr('Lier'),
          actionIcon: Icons.link_rounded,
          onAction: () => runItemAction(context, ItemAction.link, item),
        ),
        if (linked.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tr(
                'Aucun lien. Utilisez « Lier » ou le menu ⋮ pour créer un élément lié.',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final other in linked)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            minLeadingWidth: 20,
            leading: Icon(
              other.isTask
                  ? (other.done
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded)
                  : Icons.sticky_note_2_outlined,
              size: 18,
            ),
            title: Text(
              other.title,
              style: other.done
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            subtitle: Text(other.kind.label),
            onTap: () => openItem(context, other),
            trailing: IconButton(
              tooltip: tr('Retirer le lien'),
              iconSize: 18,
              icon: const Icon(Icons.link_off_rounded),
              onPressed: () => state.unlink(item, other),
            ),
          ),
      ],
    );
  }
}

/// Section « Dépend de » : tâches à terminer avant celle-ci.
class _DependencySection extends StatelessWidget {
  const _DependencySection({required this.task});

  final Item task;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final deps = state.dependenciesOf(task);
    final dependents = state.dependentsOf(task);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          title: tr('Dépend de ({length})', {'length': deps.length}),
          actionLabel: tr('Ajouter'),
          actionIcon: Icons.account_tree_outlined,
          onAction: () async {
            final other = await showItemPicker(
              context,
              title: tr('Cette tâche dépend de…'),
              emptyText: tr('Aucune tâche disponible'),
              candidates: (q) => state.dependencyCandidates(task, q),
            );
            if (other != null) await state.addDependency(task, other);
          },
        ),
        if (deps.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tr(
                'Aucune. Une tâche qui dépend d\'une autre non terminée passe après les autres dans le tri par priorité.',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final d in deps)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            minLeadingWidth: 20,
            leading: Icon(
              d.done
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 18,
            ),
            title: Text(
              d.title,
              style: d.done
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            onTap: () => openItem(context, d),
            trailing: IconButton(
              tooltip: tr('Retirer la dépendance'),
              iconSize: 18,
              icon: const Icon(Icons.close_rounded),
              onPressed: () => state.removeDependency(task, d),
            ),
          ),
        if (dependents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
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
            Text(
              tr('Étapes'),
              style: theme.textTheme.titleSmall?.copyWith(color: p.muted),
            ),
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
