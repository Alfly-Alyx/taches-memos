import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_detail.dart';
import 'item_quick_menu.dart';
import 'multi_select.dart';
import 'selection.dart';
import 'theme.dart';

/// Une tâche ou un mémo dans une liste.
///
/// Carte à fond légèrement teinté et coins arrondis, pour voir où chaque
/// élément commence et finit (demande, 06/12/2026) ; plus foncée au
/// survol, teintée d'accent quand l'élément est ouvert dans le panneau de
/// détail. Sur PC ([hoverActions] à `true`), le
/// menu ⋮ n'apparaît qu'au survol.
class ItemTile extends StatefulWidget {
  const ItemTile({super.key, required this.item, this.hoverActions = false});

  final Item item;
  final bool hoverActions;

  /// Éléments que l'on vient de créer par le champ du bas : leur ligne
  /// apparaît avec une courte animation (demande d'Alyx, 19/12/2026).
  static final Set<String> _justAdded = {};

  /// Annonce qu'un élément vient d'être créé par l'utilisateur.
  static void markJustAdded(String id) => _justAdded.add(id);

  @override
  State<ItemTile> createState() => _ItemTileState();
}

class _ItemTileState extends State<ItemTile>
    with SingleTickerProviderStateMixin {
  bool _hover = false;

  /// Animation d'arrivée : créée seulement pour un élément tout juste
  /// ajouté, puis libérée (rien ne tourne ensuite). 0,9 s en tout : la
  /// ligne glisse en place pendant 0,4 s, puis sa teinte d'accent
  /// s'efface. La 0.3.2 (0,28 s, sans teinte) passait inaperçue sur le
  /// Pixel 8.
  AnimationController? _enter;

  /// Mouvement coupé (animations désactivées dans Android) : seule la
  /// teinte s'efface, sans déplacement.
  bool _noMotion = false;

  static const _enterDuration = Duration(milliseconds: 1600);
  static const _motion = Interval(0, 0.25, curve: Curves.easeOutCubic);
  static const _fade = Interval(0.45, 1, curve: Curves.easeIn);

  /// La ligne a été amenée à la vue (une seule fois).
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    if (ItemTile._justAdded.remove(widget.item.id)) {
      _enter = AnimationController(vsync: this, duration: _enterDuration)
        ..addListener(_revealWhenGrown)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed && mounted) {
            setState(() {
              _enter?.dispose();
              _enter = null;
            });
          }
        });
    }
  }

  /// Une tâche ajoutée se range souvent en bas de la liste, hors de
  /// l'écran : sans défilement, son arrivée ne se voyait pas (0.3.2 à
  /// 0.3.4). Une fois la ligne à sa taille, la liste défile juste assez
  /// pour la montrer, pendant que sa teinte est encore visible.
  void _revealWhenGrown() {
    final enter = _enter;
    if (_revealed || enter == null || !mounted) return;
    if (!_noMotion && enter.value < _motion.end) return;
    _revealed = true;
    Scrollable.ensureVisible(
      context,
      duration: _noMotion ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    Scrollable.ensureVisible(
      context,
      duration: _noMotion ? Duration.zero : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enter = _enter;
    if (enter == null || enter.isAnimating || enter.value > 0) return;
    _noMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    enter.forward();
  }

  @override
  void dispose() {
    _enter?.dispose();
    super.dispose();
  }

  /// Glisse depuis le bas en apparaissant ; la place s'ouvre en même
  /// temps, pour que les lignes voisines se décalent sans saut.
  Widget _animateIn(Widget child) {
    final enter = _enter;
    if (enter == null || _noMotion) return child;
    final curve = CurvedAnimation(parent: enter, curve: _motion);
    return SizeTransition(
      sizeFactor: curve,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: curve,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(curve),
          child: child,
        ),
      ),
    );
  }

  /// Teinte d'accent qui s'efface sur la ligne qui vient d'arriver.
  Widget _tinted(Color base, Widget Function(Color) build) {
    final enter = _enter;
    if (enter == null) return build(base);
    final p = Palette.of(context);
    final fade = CurvedAnimation(parent: enter, curve: _fade);
    return AnimatedBuilder(
      animation: fade,
      builder: (context, _) =>
          build(Color.lerp(p.accentSoft, base, fade.value) ?? base),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final open = DetailHost.maybeOf(context)?.value == item.id;
    final selection = MultiSelectScope.maybeOf(context);
    final selected = selection?.contains(item.id) ?? false;
    final meta = _metadata(
      item,
      state,
      hasSuggestion: AiScope.of(context).suggestionFor(item.id) != null,
    );
    final showActions = !widget.hoverActions || _hover || open;
    final preview = item.body.trim().replaceAll(RegExp(r'\s+'), ' ');

    final title = Text(
      item.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: item.isTask ? FontWeight.w400 : FontWeight.w600,
        decoration: item.done ? TextDecoration.lineThrough : null,
        decorationColor: p.faint,
        color: item.done ? p.faint : p.text,
      ),
    );

    final Widget? second = item.isTask
        ? (meta.isEmpty
              ? null
              : Wrap(
                  spacing: 14,
                  runSpacing: 2,
                  children: [for (final m in meta) _Meta(m)],
                ))
        : Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _shortDate(item.updatedAt),
                  style: TextStyle(color: p.text, fontWeight: FontWeight.w500),
                ),
                const TextSpan(text: '   '),
                TextSpan(text: preview.isEmpty ? tr('Pas de texte') : preview),
              ],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(color: p.muted),
          );

    return _animateIn(
      MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: _tinted(
            open || selected
                ? p.accentSoft
                : _hover
                ? p.tileHover
                : p.tile,
            (color) => Material(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: selected
                    ? BorderSide(color: p.accent, width: 1.5)
                    : BorderSide.none,
              ),
              color: color,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                hoverColor: Colors.transparent,
                onTap: () {
                  Focus.maybeOf(context)?.requestFocus();
                  if (!handleSelectionTap(context, item)) {
                    openItem(context, item);
                  }
                },
                // Clic droit (PC) : menu rapide (échéance, importance,
                // durée, liste, actions).
                onLongPress: () {
                  // Appui long = sélection multiple, sur téléphone comme
                  // sur PC (demande d'Alyx, 20/12/2026) ; le menu rapide
                  // s'ouvre par clic droit, ou par « Modifier » dans la
                  // barre de sélection quand un seul élément est choisi.
                  if (selection != null) {
                    selection.toggle(item.id);
                  } else {
                    showItemQuickMenu(context, item);
                  }
                },
                onSecondaryTapUp: (d) => showItemQuickMenu(
                  context,
                  item,
                  position: d.globalPosition,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.isTask)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: RoundCheck(
                            value: item.done,
                            onChanged: () => state.toggleDone(item),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(top: 2, left: 1),
                          child: Icon(
                            Icons.sticky_note_2_outlined,
                            size: 18,
                            color: p.faint,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            title,
                            if (second != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: second,
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 24,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 120),
                          opacity: showActions ? 1 : 0,
                          child: ItemActionsButton(item: item, compact: true),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _shortDate(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return DateFormat.Hm(AppLanguage.intlLocale).format(d);
    }
    return DateFormat(
      d.year == now.year ? 'd MMM' : 'd MMM y',
      AppLanguage.intlLocale,
    ).format(d);
  }

  /// Informations affichées sous le titre d'une tâche.
  static List<_MetaData> _metadata(
    Item item,
    AppState state, {
    bool hasSuggestion = false,
  }) {
    final parts = <_MetaData>[];
    if (item.isTask) {
      if (item.dueDate != null) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final overdue =
            !item.done && DateTime.parse(item.dueDate!).isBefore(today);
        parts.add(
          _MetaData(
            Icons.calendar_today_outlined,
            formatDue(item.dueDate!, now),
            alert: overdue,
          ),
        );
      }
      if (item.steps.isNotEmpty) {
        parts.add(
          _MetaData(
            Icons.checklist_rounded,
            '${item.stepsDone}/${item.steps.length}',
          ),
        );
      }
      if (item.importance != Importance.none) {
        parts.add(
          _MetaData(
            item.importance == Importance.high
                ? Icons.flag_rounded
                : Icons.outlined_flag_rounded,
            tr('Importance {v}', {'v': item.importance.label.toLowerCase()}),
            strong: item.importance == Importance.high,
          ),
        );
      }
      if (item.estimateMinutes != null) {
        parts.add(
          _MetaData(
            Icons.schedule_rounded,
            formatDuration(item.estimateMinutes!),
          ),
        );
      }
      if (!item.done) {
        final blockers = state.blockersOf(item);
        if (blockers.isNotEmpty) {
          parts.add(
            _MetaData(
              Icons.hourglass_empty_rounded,
              tr('Attend : {v}', {
                'v': blockers.map((t) => t.title).join(', '),
              }),
            ),
          );
        }
      }
    }
    if (state.selectedListId == null && item.listId != null) {
      final list = state.listById(item.listId);
      if (list != null) parts.add(_MetaData(Icons.tag_rounded, list.name));
    }
    final links = state.linkCount(item);
    if (links > 0) {
      parts.add(
        _MetaData(Icons.link_rounded, plural(links, '{n} lien', '{n} liens')),
      );
    }
    if (hasSuggestion) {
      parts.add(
        _MetaData(
          Icons.auto_awesome_outlined,
          tr('Suggestion disponible'),
          accent: true,
        ),
      );
    }
    return parts;
  }
}

class _MetaData {
  const _MetaData(
    this.icon,
    this.text, {
    this.strong = false,
    this.alert = false,
    this.accent = false,
  });

  final IconData icon;
  final String text;
  final bool strong;

  /// Échéance dépassée : rouge et gras.
  final bool alert;
  final bool accent;
}

class _Meta extends StatelessWidget {
  const _Meta(this.data);

  final _MetaData data;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = data.alert
        ? p.danger
        : data.accent
        ? p.accent
        : data.strong
        ? p.text
        : p.muted;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: color,
      fontWeight: data.strong || data.alert ? FontWeight.w600 : null,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(data.icon, size: 13, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(data.text, style: style, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

/// Case ronde, comme dans Things ou Apple Rappels : contour fin, remplie
/// d'accent avec une coche quand la tâche est faite.
class RoundCheck extends StatefulWidget {
  const RoundCheck({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 18,
  });

  final bool value;
  final VoidCallback onChanged;
  final double size;

  @override
  State<RoundCheck> createState() => _RoundCheckState();
}

class _RoundCheckState extends State<RoundCheck> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final on = widget.value;
    return Semantics(
      checked: on,
      button: true,
      label: on ? tr('Marquer comme à faire') : tr('Marquer comme faite'),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onChanged,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? p.accent : Colors.transparent,
                border: Border.all(
                  color: on
                      ? p.accent
                      : _hover
                      ? p.accent
                      : p.faint,
                  width: 1.5,
                ),
              ),
              child: AnimatedScale(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutBack,
                scale: on || _hover ? 1 : 0,
                child: Icon(
                  Icons.check_rounded,
                  size: widget.size - 6,
                  color: on ? p.onAccent : p.accent,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
