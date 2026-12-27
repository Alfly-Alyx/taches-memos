import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import '../store/play_store.dart';
import '../ai/model_manager.dart';
import 'ai_scope.dart';
import 'ai_settings_page.dart' show ModelCard;
import 'app_scope.dart';
import 'fly_in.dart';
import 'format.dart';
import 'item_tile.dart';
import 'list_proposals.dart';
import 'multi_select.dart';
import 'supports_section.dart' show supportChoices;
import 'sync_scope.dart';
import 'theme.dart';
import 'update_ui.dart';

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
    final isTask = kind == ItemKind.task;
    final items = isTask ? state.shownOpenTasks : state.shownMemos;
    final completed = isTask ? state.shownCompletedTasks : const <Item>[];
    return _SelectionHost(
      order: [
        for (final i in items) i.id,
        if (state.showCompleted)
          for (final i in completed) i.id,
      ],
      child: Builder(builder: (context) => _build(context, items, completed)),
    );
  }

  /// Vue « Planifié » : un titre par période, puis ses tâches.
  List<Widget> _plannedRows(BuildContext context, List<Item> items) {
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final now = DateTime.now();
    final rows = <Widget>[];
    PlannedPeriod? current;
    for (final i in items) {
      final period = AppState.plannedPeriod(i.dueDate!, now);
      if (period != current) {
        current = period;
        final n = items
            .where((t) => AppState.plannedPeriod(t.dueDate!, now) == period)
            .length;
        rows.add(
          Padding(
            key: ValueKey('planned-${period.name}'),
            padding: EdgeInsets.fromLTRB(4, rows.isEmpty ? 4 : 16, 4, 4),
            child: Text(
              '${plannedPeriodLabel(period)}  $n',
              style: theme.textTheme.labelLarge?.copyWith(
                color: period == PlannedPeriod.overdue ? p.danger : p.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      }
      rows.add(
        ItemTile(key: ValueKey(i.id), item: i, hoverActions: showHeader),
      );
    }
    return rows;
  }

  Widget _build(BuildContext context, List<Item> items, List<Item> completed) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final isTask = kind == ItemKind.task;
    final filtered = state.filterActive;

    final rows = <Widget>[
      if (isTask && state.planned) const _PlannedFilter(),
      if (isTask && state.planned && items.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 24, 8, 8),
          child: Text(
            tr('Aucune tâche dans cette période.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
          ),
        ),
      if (isTask && state.planned)
        ..._plannedRows(context, items)
      else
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
                label: Text(
                  tr('Terminées ({length})', {'length': completed.length}),
                ),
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

    final empty =
        items.isEmpty &&
        completed.isEmpty &&
        !(isTask && state.planned && state.plannedFilter != null);
    final selecting = MultiSelectScope.maybeOf(context)?.active ?? false;

    if (!showHeader) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.filterOpen || filtered)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
              child: FilterBar(kind: kind),
            ),
          const _ModelBanner(padding: EdgeInsets.fromLTRB(12, 10, 12, 0)),
          if (isTask)
            const ListProposalBanner(
              padding: EdgeInsets.fromLTRB(12, 10, 12, 0),
            ),
          Expanded(
            // Barre de sélection PAR-DESSUS la liste, en bas : les lignes ne
            // bougent pas (demande d'Alyx, 22/12/2026).
            child: Stack(
              children: [
                Positioned.fill(
                  child: empty
                      ? _EmptyHint(kind: kind, filtered: filtered)
                      // Toutes les lignes sont construites (pas de liste
                      // paresseuse) : une tâche ajoutée hors de l'écran peut
                      // ainsi être amenée à la vue pour qu'on voie son
                      // arrivée.
                      : SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            8,
                            8,
                            8,
                            selecting ? 200 : 24,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: rows,
                          ),
                        ),
                ),
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: 8,
                  child: SelectionBar(kind: kind),
                ),
              ],
            ),
          ),
          // Barre d'ajout séparée de la liste, bien visible en bas.
          DecoratedBox(
            decoration: BoxDecoration(
              color: Palette.of(context).background,
              border: Border(top: BorderSide(color: Palette.of(context).line)),
            ),
            child: SafeArea(
              top: false,
              child: _ReportHeight(
                notifier: mobileAddBarHeight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  // Mise à jour disponible : juste au-dessus du champ
                  // d'ajout, là où le regard se pose (11/12/2026).
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const UpdateBanner(padding: EdgeInsets.only(bottom: 10)),
                      _AddField(kind: kind),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    final now = DateTime.now();
    final listName = state.planned
        ? (isTask ? state.selectedListName : null)
        : state.selectedListId == null
        ? null
        : state.selectedListName;
    final count = filtered
        ? (items.length + completed.length <= 1
              ? tr('{v} résultat', {'v': items.length + completed.length})
              : tr('{v} résultats', {'v': items.length + completed.length}))
        : isTask
        ? (items.isEmpty
              ? tr('Rien à faire')
              : items.length == 1
              ? tr('1 tâche à faire')
              : tr('{length} tâches à faire', {'length': items.length}))
        : (items.isEmpty
              ? tr('Aucun mémo')
              : items.length == 1
              ? tr('1 mémo')
              : tr('{length} mémos', {'length': items.length}));
    final info = [
      _capitalize(DateFormat.MMMMEEEEd(AppLanguage.intlLocale).format(now)),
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

    final scroll = CustomScrollView(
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
                                text: isTask ? tr('Tâches') : tr('Mémos'),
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
                          // Une ligne : la colonne rétrécit quand le détail
                          // s'ouvre, la liste ne doit pas descendre.
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
            padding: EdgeInsets.zero,
            const _ModelBanner(padding: EdgeInsets.fromLTRB(48, 20, 40, 0)),
          ),
        ),
        if (isTask)
          SliverToBoxAdapter(
            child: centered(
              padding: EdgeInsets.zero,
              const ListProposalBanner(
                padding: EdgeInsets.fromLTRB(48, 18, 40, 0),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: centered(
            padding: const EdgeInsets.fromLTRB(48, 18, 40, 0),
            FilterBar(kind: kind, oneLine: true),
          ),
        ),
        SliverToBoxAdapter(
          child: centered(
            padding: EdgeInsets.zero,
            const UpdateBanner(padding: EdgeInsets.fromLTRB(48, 18, 40, 0)),
          ),
        ),
        SliverToBoxAdapter(
          child: centered(
            padding: const EdgeInsets.fromLTRB(38, 12, 40, 10),
            _AddField(kind: kind, desktop: true),
          ),
        ),
        if (empty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _EmptyHint(kind: kind, filtered: filtered),
          )
        else
          SliverToBoxAdapter(
            child: centered(
              padding: EdgeInsets.fromLTRB(38, 0, 40, selecting ? 160 : 48),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          ),
      ],
    );
    // Barre de sélection par-dessus la liste, en bas de la colonne.
    return Stack(
      children: [
        Positioned.fill(child: scroll),
        Positioned(
          left: 0,
          right: 0,
          bottom: 16,
          child: centered(
            padding: const EdgeInsets.fromLTRB(38, 0, 40, 0),
            SelectionBar(kind: kind),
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
  const _EmptyHint({required this.kind, this.filtered = false});

  final ItemKind kind;
  final bool filtered;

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
                filtered
                    ? Icons.filter_alt_off_outlined
                    : isTask
                    ? Icons.done_all_rounded
                    : Icons.edit_note_rounded,
                size: 30,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              filtered
                  ? tr('Aucun résultat')
                  : isTask
                  ? tr('Aucune tâche')
                  : tr('Aucun mémo'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              filtered
                  ? tr('Rien ne correspond au filtre.')
                  : isTask
                  ? tr(
                      'Ajoutez ce que vous avez à faire, ou profitez du calme.',
                    )
                  : tr('Notez une idée, un code, une adresse…'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
            ),
            if (filtered)
              TextButton(
                onPressed: AppScope.read(context).clearFilter,
                child: Text(tr('Effacer le filtre')),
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
/// une carte avec ombre légère quand elle a le focus. Sur téléphone : une
/// carte toujours visible (bord de la couleur d'accent, bouton + plein).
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
  final _fieldKey = GlobalKey();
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
    final state = AppScope.read(context);
    // Où est le texte dans le champ : il partira de là vers sa ligne.
    final from = AddFlight.textOrigin(_fieldKey);
    // Vue « Planifié » : une nouvelle tâche est pour aujourd'hui, sinon
    // elle n'apparaîtrait pas (comme dans To Do).
    final now = DateTime.now();
    // Filtre de période qui cacherait la nouvelle tâche (datée
    // d'aujourd'hui) : on revient à « Toutes ».
    if (state.planned &&
        widget.kind == ItemKind.task &&
        state.plannedFilter != null &&
        state.plannedFilter != PlannedPeriod.today) {
      state.setPlannedFilter(null);
    }
    final item = await state.addItem(
      widget.kind,
      text,
      dueDate: state.planned && widget.kind == ItemKind.task
          ? toIsoDate(DateTime(now.year, now.month, now.day))
          : null,
    );
    var cleared = false;
    void clear() {
      if (cleared || !mounted) return;
      cleared = true;
      // Seulement si rien n'a été retapé entre-temps.
      if (_controller.text.trim() == text) _controller.clear();
    }

    ItemTile.markJustAdded(
      item.id,
      flight: from == null
          ? null
          : AddFlight(text: item.title, from: from, onLaunch: clear),
    );
    if (from == null) {
      clear();
    } else {
      // Filet : le champ se vide même si le vol n'a pas lieu (ligne non
      // affichée, animations coupées), une image plus tard au plus.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => WidgetsBinding.instance.addPostFrameCallback((_) => clear()),
      );
      WidgetsBinding.instance.scheduleFrame();
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final isTask = widget.kind == ItemKind.task;
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final focused = _focus.hasFocus;
    final mobile = !widget.desktop;
    final raised = focused || mobile;
    final strong = focused || mobile;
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
                : mobile
                ? p.accent.withValues(alpha: 0.45)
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
              : mobile
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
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
                message: tr('Ajouter'),
                child: Container(
                  width: mobile ? 28 : 22,
                  height: mobile ? 28 : 22,
                  decoration: BoxDecoration(
                    color: strong ? p.accent : Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: strong ? p.accent : p.faint,
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    Icons.add_rounded,
                    size: mobile ? 20 : 16,
                    color: strong ? p.onAccent : p.muted,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: KeyedSubtree(
                key: _fieldKey,
                child: TextField(
                  key: ValueKey('add-${widget.kind.name}'),
                  controller: _controller,
                  focusNode: _focus,
                  textInputAction: TextInputAction.done,
                  style: theme.textTheme.bodyLarge,
                  decoration: InputDecoration(
                    hintText: isTask
                        ? tr('Nouvelle tâche')
                        : tr('Nouveau mémo'),
                    hintStyle: theme.textTheme.bodyLarge?.copyWith(
                      color: mobile ? p.muted : p.faint,
                      fontWeight: mobile ? FontWeight.w500 : null,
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
                  // Sans ce rappel, « OK » du clavier retire le focus (le
                  // clavier se ferme) puis _submit le redonne : le clavier
                  // disparaissait un instant sur téléphone. Le focus reste.
                  onEditingComplete: () {},
                  onSubmitted: (_) => _submit(),
                ),
              ),
            ),
            if (isTask && SyncScope.of(context).supports.choosable)
              const _SupportChoice()
            else if (focused && widget.desktop)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  tr('Entrée pour ajouter'),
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

/// Support où vont les nouvelles tâches (mode combiné), au bout du champ.
class _SupportChoice extends StatelessWidget {
  const _SupportChoice();

  @override
  Widget build(BuildContext context) {
    final c = SyncScope.of(context);
    final p = Palette.of(context);
    final current = c.supports.defaultSupport;
    final choices = supportChoices(c);
    final label = choices.firstWhere((e) => e.$1 == current).$2;
    return PopupMenuButton<String>(
      key: const ValueKey('add-support-choice'),
      tooltip: tr('Où inscrire la tâche'),
      onSelected: (v) => c.setDefaultSupport(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        for (final (key, name) in choices)
          CheckedPopupMenuItem(
            value: key ?? '',
            height: 40,
            checked: key == current,
            child: Text(name),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: p.muted, fontWeight: FontWeight.w600),
              ),
            ),
            Icon(Icons.expand_more_rounded, size: 18, color: p.muted),
          ],
        ),
      ),
    );
  }
}

/// Filtre de la vue « Planifié » : toutes les périodes ou une seule.
class _PlannedFilter extends StatelessWidget {
  const _PlannedFilter();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    Widget chip(String key, String label, PlannedPeriod? period) {
      final on = state.plannedFilter == period;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          key: ValueKey('planned-filter-$key'),
          label: Text(label),
          selected: on,
          showCheckmark: false,
          labelStyle: TextStyle(
            color: on
                ? p.accent
                : period == PlannedPeriod.overdue
                ? p.danger
                : p.muted,
            fontWeight: on ? FontWeight.w600 : FontWeight.w500,
          ),
          onSelected: (_) => state.setPlannedFilter(period),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            chip('all', tr('Toutes'), null),
            for (final period in PlannedPeriod.values)
              chip(period.name, plannedPeriodLabel(period), period),
          ],
        ),
      ),
    );
  }
}

String plannedPeriodLabel(PlannedPeriod p) => switch (p) {
  PlannedPeriod.overdue => tr('En retard'),
  PlannedPeriod.today => tr('Aujourd\'hui'),
  PlannedPeriod.tomorrow => tr('Demain'),
  PlannedPeriod.thisWeek => tr('Cette semaine'),
  PlannedPeriod.later => tr('Plus tard'),
};

/// Hauteur de la barre d'ajout du téléphone (hors barre de navigation
/// d'Android) : les messages « Tâche supprimée / Annuler » s'affichent
/// juste au-dessus au lieu de la cacher (capture d'Alyx, 19/12/2026).
final mobileAddBarHeight = ValueNotifier<double>(0);

/// Écrit la hauteur de [child] dans [notifier] après chaque mise en page
/// où elle change.
class _ReportHeight extends SingleChildRenderObjectWidget {
  const _ReportHeight({required this.notifier, super.child});

  final ValueNotifier<double> notifier;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReportHeight(notifier);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderReportHeight renderObject,
  ) => renderObject.notifier = notifier;
}

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(this.notifier);

  ValueNotifier<double> notifier;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (notifier.value != h) {
      // Hors de la mise en page : la valeur reconstruit d'autres widgets.
      WidgetsBinding.instance.addPostFrameCallback((_) => notifier.value = h);
    }
  }
}

/// Choix de l'ordre des tâches.
class SortMenuButton extends StatelessWidget {
  const SortMenuButton({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return PopupMenuButton<TaskSort>(
      tooltip: tr('Trier : {label}', {'label': state.taskSort.label}),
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

/// Carte du modèle d'IA en haut de la liste, le temps du premier
/// téléchargement : elle disparaît une fois le modèle prêt.
class _ModelBanner extends StatelessWidget {
  const _ModelBanner({required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.maybeOf(context);
    final m = ai?.models;
    if (ai == null || m == null) return const SizedBox.shrink();
    // Version Google Play : le téléchargement attend l'utilisateur, il faut
    // donc le lui proposer.
    final offer = playStore && !ai.config.userDisabled;
    return ListenableBuilder(
      listenable: m,
      builder: (context, _) =>
          m.status == ModelStatus.ready ||
              (m.status == ModelStatus.absent && !offer)
          ? const SizedBox.shrink()
          : Padding(
              padding: padding,
              child: ModelCard(models: m, compact: true),
            ),
    );
  }
}

/// Filtre de la liste : mot-clé (titre et texte) et, pour les tâches,
/// niveaux d'importance. Les deux se combinent.
class FilterBar extends StatefulWidget {
  const FilterBar({super.key, required this.kind, this.oneLine = false});

  final ItemKind kind;

  /// PC : toujours sur une ligne. Sinon, quand le détail d'une tâche
  /// s'ouvre, la colonne rétrécit, la barre passe sur deux lignes et les
  /// tâches descendent (retour d'Alyx, 22/12/2026).
  final bool oneLine;

  @override
  State<FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<FilterBar> {
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: AppScope.read(context).filterText);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final theme = Theme.of(context);
    if (_text.text != state.filterText) _text.text = state.filterText;
    // Sur PC (large), barre plus haute, à l'échelle du reste de la fenêtre.
    Widget field(bool large) => SizedBox(
      height: large ? 42 : 34,
      child: TextField(
        key: const ValueKey('filter-text'),
        controller: _text,
        onChanged: state.setFilterText,
        style: large ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium,
        decoration: InputDecoration(
          isDense: true,
          // Le fond gris prend toute la hauteur voulue (sans cela, il
          // gardait sa taille naturelle, ~34 px, quelle que soit la boîte).
          constraints: BoxConstraints.tightFor(height: large ? 42 : 34),
          hintText: tr('Filtrer par mot-clé'),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: large ? 20 : 18,
            color: p.muted,
          ),
          prefixIconConstraints: BoxConstraints(minWidth: large ? 40 : 34),
          suffixIcon: state.filterText.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('Effacer'),
                  iconSize: 16,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => state.setFilterText(''),
                ),
          contentPadding: EdgeInsets.symmetric(vertical: large ? 13 : 8),
          filled: true,
          fillColor: p.hover,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: p.accent, width: 1.2),
          ),
        ),
      ),
    );
    List<Widget> chips(bool large) => [
      if (widget.kind == ItemKind.task)
        for (final level in const [
          Importance.high,
          Importance.normal,
          Importance.low,
          Importance.none,
        ])
          _LevelChip(
            level: level,
            large: large,
            selected: state.filterImportance.contains(level),
            onTap: () => state.toggleFilterImportance(level),
          ),
      if (state.filterActive)
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: p.muted,
            visualDensity: VisualDensity.compact,
          ),
          onPressed: state.clearFilter,
          child: Text(tr('Tout afficher')),
        ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final wide = widget.oneLine || c.maxWidth >= 620;
        if (wide) {
          // PC : grande taille, à l'échelle du reste de la fenêtre. La
          // colonne de contenu est limitée à [maxContentWidth] : la barre
          // ne fait jamais plus de ~670 px, d'où la taille fixée ici et
          // non selon la largeur. Si la place manque (« Tout afficher »
          // en plus), les boutons se réduisent au lieu de déborder.
          final big = chips(true);
          return Row(
            children: [
              Expanded(child: field(true)),
              const SizedBox(width: 10),
              ConstrainedBox(
                // Le champ garde au moins 220 px.
                constraints: BoxConstraints(
                  maxWidth: (c.maxWidth - 230).clamp(0.0, double.infinity),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < big.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        big[i],
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        final small = chips(false);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(false),
            if (small.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: small,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _LevelChip extends StatelessWidget {
  const _LevelChip({
    required this.level,
    required this.selected,
    required this.onTap,
    this.large = false,
  });

  final Importance level;
  final bool large;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final label = level == Importance.none ? tr('Sans') : level.label;
    return Semantics(
      selected: selected,
      button: true,
      label: tr('Importance {label}', {'label': label}),
      child: Material(
        key: ValueKey('filter-${level.name}'),
        color: selected ? p.accentSoft : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(large ? 21 : 16),
          side: BorderSide(color: selected ? p.accent : p.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(large ? 21 : 16),
          onTap: onTap,
          child: Padding(
            padding: large
                ? const EdgeInsets.symmetric(horizontal: 14, vertical: 10)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  level == Importance.high
                      ? Icons.flag_rounded
                      : level == Importance.none
                      ? Icons.remove_rounded
                      : Icons.outlined_flag_rounded,
                  size: large ? 16 : 14,
                  color: selected ? p.accent : p.muted,
                ),
                SizedBox(width: large ? 6 : 4),
                Text(
                  label,
                  style:
                      (large
                              ? theme.textTheme.bodyMedium
                              : theme.textTheme.bodySmall)
                          ?.copyWith(
                            color: selected ? p.accent : p.text,
                            fontWeight: selected ? FontWeight.w600 : null,
                          ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Porte la sélection multiple d'une liste et ses raccourcis clavier.
class _SelectionHost extends StatefulWidget {
  const _SelectionHost({required this.order, required this.child});

  final List<String> order;
  final Widget child;

  @override
  State<_SelectionHost> createState() => _SelectionHostState();
}

class _SelectionHostState extends State<_SelectionHost> {
  final _selection = MultiSelection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _selection.order = widget.order;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _selection.retainVisible();
    });
    return MultiSelectScope(
      selection: _selection,
      child: SelectionShortcuts(selection: _selection, child: widget.child),
    );
  }
}
