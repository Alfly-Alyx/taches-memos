import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import '../sync/supports.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';
import 'fly_in.dart';
import 'item_detail.dart';
import 'item_quick_menu.dart';
import 'multi_select.dart';
import 'selection.dart';
import 'sync_scope.dart';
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

  /// Éléments que l'on vient de créer par le champ d'ajout, avec la
  /// position de leur texte dans le champ (vol du texte vers la ligne).
  static final Map<String, AddFlight?> _justAdded = {};

  /// Annonce qu'un élément vient d'être créé par l'utilisateur.
  static void markJustAdded(String id, {AddFlight? flight}) =>
      _justAdded[id] = flight;

  @override
  State<ItemTile> createState() => _ItemTileState();
}

class _ItemTileState extends State<ItemTile>
    with SingleTickerProviderStateMixin {
  bool _hover = false;

  /// Animation d'arrivée : créée seulement pour un élément tout juste
  /// ajouté, puis libérée (rien ne tourne ensuite).
  ///
  /// Depuis la 0.3.8 (demande d'Alyx, 21/12/2026) : la ligne s'ouvre, la
  /// liste défile jusqu'à elle, puis le texte saisi quitte le champ d'ajout
  /// et vole jusqu'à sa place ; la ligne garde ensuite une teinte verte qui
  /// s'efface. Avant, seule une teinte presque blanche signalait l'arrivée
  /// et passait inaperçue (0.3.2 à 0.3.7).
  AnimationController? _enter;
  AddFlight? _flight;
  FlyingText? _flying;
  final _titleKey = GlobalKey();

  /// Mouvement coupé (animations désactivées dans le système) : pas de
  /// vol ni de glissement, seule la teinte s'efface.
  bool _noMotion = false;

  static const _plainDuration = Duration(milliseconds: 1400);
  static const _flightDuration = Duration(milliseconds: 1000);

  /// La ligne s'ouvre (0,2 s environ).
  static const _motion = Interval(0, 0.2, curve: Curves.easeOutCubic);

  /// Vol du texte, jusqu'à 45 % de l'animation (0,45 s : Alyx le voulait
  /// « plus rapide, plus fluide », 24/12/2026).
  static const _flightPart = Interval(0, 0.45);

  /// La teinte s'efface ensuite.
  Interval get _fade => _flying != null || _flight != null
      ? const Interval(0.45, 1, curve: Curves.easeIn)
      : const Interval(0.35, 1, curve: Curves.easeIn);

  /// La ligne a été amenée à la vue (une seule fois).
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    if (ItemTile._justAdded.containsKey(widget.item.id)) {
      _flight = ItemTile._justAdded.remove(widget.item.id);
      _enter =
          AnimationController(
              vsync: this,
              duration: _flight != null ? _flightDuration : _plainDuration,
            )
            ..addListener(_revealWhenGrown)
            ..addListener(_landWhenArrived)
            ..addStatusListener((s) {
              if (s == AnimationStatus.completed && mounted) {
                _flying?.remove();
                setState(() {
                  _flying = null;
                  _flight = null;
                  _enter?.dispose();
                  _enter = null;
                });
              }
            });
    }
  }

  /// Le texte volant est arrivé : il laisse la place au titre de la ligne.
  void _landWhenArrived() {
    final enter = _enter;
    if (_flying == null || enter == null || !mounted) return;
    if (enter.value < _flightPart.end) return;
    _flying!.remove();
    setState(() => _flying = null);
  }

  /// Une tâche ajoutée se range souvent en bas de la liste, hors de
  /// l'écran : la liste défile juste assez pour la montrer.
  void _revealWhenGrown() {
    final enter = _enter;
    if (_revealed || enter == null || !mounted) return;
    if (!_noMotion && !_flew && enter.value < _motion.end) return;
    _revealed = true;
    // Après la mise en page de cette image : la ligne a alors sa taille
    // finale (sinon il manquait quelques pixels en bas).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reveal();
    });
  }

  void _reveal() {
    Scrollable.ensureVisible(
      context,
      duration: _noMotion || _flew
          ? Duration.zero
          : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    );
    Scrollable.ensureVisible(
      context,
      duration: _noMotion || _flew
          ? Duration.zero
          : const Duration(milliseconds: 300),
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
    final flight = _flight;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (flight != null && !_noMotion && overlay != null) {
      _flew = true;
      _flying = FlyingText(
        overlay: overlay,
        text: flight.text,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: Palette.of(context).text),
        from: flight.from,
        target: _titleKey,
        onLaunch: flight.onLaunch,
        animation: CurvedAnimation(parent: enter, curve: _flightPart),
      );
      // L'overlay ne peut pas changer pendant la construction.
      final flying = _flying!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_flying, flying)) flying.show();
      });
    } else {
      _flight = null;
    }
    enter.forward();
  }

  @override
  void dispose() {
    _flying?.remove();
    _enter?.dispose();
    super.dispose();
  }

  /// Glisse depuis le bas en apparaissant ; la place s'ouvre en même
  /// temps, pour que les lignes voisines se décalent sans saut.
  Widget _animateIn(Widget child) {
    final enter = _enter;
    if (enter == null || _noMotion) return child;
    final curve = CurvedAnimation(parent: enter, curve: _motion);
    if (_flew) {
      // Le texte arrive en volant : la ligne est là tout de suite et la
      // liste ne bouge plus pendant le vol (sinon le texte semblait
      // sauter, 24/12/2026).
      return child;
    }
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

  /// Teinte d'arrivée : vert franc, bien visible (l'ancien vert très pâle
  /// ne se distinguait pas du blanc).
  static Color _arrivalTint(Palette p) =>
      Color.lerp(p.accentSoft, p.accent, 0.3) ?? p.accentSoft;

  /// Après un vol, la ligne n'a qu'un léger reflet vert au moment où le
  /// texte se pose : c'est le texte qui montre l'arrivée.
  Color _tintFor(Palette p) => _flew ? p.accentSoft : _arrivalTint(p);

  /// Ce nouvel élément est arrivé par le vol de son texte.
  bool _flew = false;

  /// Teinte d'accent qui s'efface sur la ligne qui vient d'arriver.
  Widget _tinted(Color base, Widget Function(Color) build) {
    final enter = _enter;
    if (enter == null) return build(base);
    final p = Palette.of(context);
    final fade = CurvedAnimation(parent: enter, curve: _fade);
    return AnimatedBuilder(
      animation: fade,
      builder: (context, _) => build(
        // Après un vol : rien tant que le texte n'est pas posé.
        _flew && enter.value < _flightPart.end
            ? base
            : Color.lerp(_tintFor(p), base, fade.value) ?? base,
      ),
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
      supports: SyncScope.of(context).supports,
      hasSuggestion: AiScope.of(context).suggestionFor(item.id) != null,
    );
    final preview = item.body.trim().replaceAll(RegExp(r'\s+'), ' ');

    final titleText = Text(
      item.title,
      key: _titleKey,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: item.isTask ? FontWeight.w400 : FontWeight.w600,
        decoration: item.done ? TextDecoration.lineThrough : null,
        decorationColor: p.faint,
        color: item.done ? p.faint : p.text,
      ),
    );
    // Pendant le vol, le titre de la ligne attend le texte qui arrive.
    final enter = _enter;
    final Widget title = _flying == null || enter == null
        ? titleText
        : AnimatedBuilder(
            animation: enter,
            builder: (context, child) => Opacity(
              opacity: enter.value < _flightPart.end ? 0 : 1,
              child: child,
            ),
            child: titleText,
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
                child: Stack(
                  children: [
                    Padding(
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
                          const SizedBox(width: 20),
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
                                // Étapes visibles sous la tâche, cochables sans
                                // l'ouvrir (demande d'Alyx, 21/12/2026).
                                if (item.isTask && item.steps.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: _StepsPreview(item: item),
                                  ),
                              ],
                            ),
                          ),
                          // Plus de « … » en bout de ligne (demande d'Alyx,
                          // 22/12/2026) : ses actions sont dans le menu ⋮ de la
                          // barre de sélection et dans celui du clic droit.
                          const SizedBox(width: 6),
                        ],
                      ),
                    ),
                    // Zone de clic du rond agrandie à toute la marge gauche de
                    // la ligne, sur toute sa hauteur (demande d'Alyx, 23/12/2026).
                    if (item.isTask)
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: checkHitWidth,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            key: ValueKey('check-zone-${item.id}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => state.toggleDone(item),
                          ),
                        ),
                      ),
                  ],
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
    required SupportManager supports,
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
        final rules = item.reminders?.rules ?? const [];
        if (!item.done && rules.isNotEmpty) {
          parts.add(
            _MetaData(
              Icons.notifications_outlined,
              rules.length == 1
                  ? formatReminder(rules.single)
                  : tr('{n} rappels', {'n': rules.length}),
            ),
          );
        }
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
            // « Importance haute » en rouge (demande d'Alyx, 19/12/2026).
            alert: item.importance == Importance.high,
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
    // Mode combiné : support de la tâche, sauf le stockage principal.
    if (item.isTask && supports.choosable) {
      final on = state.supportsOf(item.id);
      if (on.isNotEmpty) {
        parts.add(
          _MetaData(Icons.cloud_outlined, on.map(supports.nameOf).join(', ')),
        );
      }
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

/// Étapes d'une tâche dans la liste : en retrait, plus petites, cochables
/// sur place ; les étapes faites sont barrées.
class _StepsPreview extends StatelessWidget {
  const _StepsPreview({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final style = Theme.of(context).textTheme.bodySmall;
    return Column(
      key: ValueKey('steps-${item.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Toute la ligne d'une étape la coche ou la décoche, avec une
        // hauteur confortable pour le doigt (Alyx, 26/12/2026 : « les
        // sous-tâches ne sont pas pratiques à cliquer »).
        for (final s in item.steps)
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('step-row-${s.id}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => state.toggleStep(item, s.id),
              child: Padding(
                padding: const EdgeInsets.only(left: 2, top: 6, bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RoundCheck(
                      key: ValueKey('step-check-${s.id}'),
                      size: 16,
                      value: s.done,
                      onChanged: () => state.toggleStep(item, s.id),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          s.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: style?.copyWith(
                            color: s.done ? p.faint : p.muted,
                            decoration: s.done
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: p.faint,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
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

  /// Échéance dépassée ou importance haute : rouge et gras.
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

/// Largeur de la zone, à gauche d'une ligne de tâche, où un clic coche la
/// tâche : marge (12) + rond (22) + l'espace avant le titre (20). Élargie
/// le 26/12/2026 (Alyx : « légèrement trop faible »).
const double checkHitWidth = 54;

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
