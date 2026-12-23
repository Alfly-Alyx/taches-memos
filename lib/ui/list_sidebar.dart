import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'list_proposals.dart';
import '../sync/sync_controller.dart';
import 'settings_page.dart';
import 'sync_scope.dart';
import 'sync_status.dart';
import 'theme.dart';

/// Volet de navigation.
///
/// Sur PC : « Tâches » et « Mémos » en haut (une seule vue à la fois),
/// puis les listes (avec un anneau d'avancement, comme les projets de
/// Things), et en bas l'état de la synchronisation et « Paramètres ». Sur
/// téléphone (tiroir ☰) : les listes et « Paramètres ».
class ListSidebar extends StatelessWidget {
  const ListSidebar({
    super.key,
    this.onSelected,
    this.kind,
    this.onKindChanged,
  });

  /// Appelé après le choix d'une liste (ferme le tiroir sur téléphone).
  final VoidCallback? onSelected;

  /// Vue affichée (PC). `null` : pas d'entrées Tâches / Mémos.
  final ItemKind? kind;
  final ValueChanged<ItemKind>? onKindChanged;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    void select(String? id) {
      state.selectList(id);
      onSelected?.call();
    }

    int countFor(String? listId) => kind == ItemKind.memo
        ? state.memoCount(listId)
        : state.openTaskCount(listId);

    double progressFor(String? listId) {
      final open = state.openTaskCount(listId);
      final done = state.doneTaskCount(listId);
      return open + done == 0 ? 0 : done / (open + done);
    }

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 6),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(color: p.faint),
      ),
    );

    return Material(
      color: p.sidebar,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 12, 12),
              child: Row(
                children: [
                  const AppMark(size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('Tâches et mémos'),
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  if (kind != null) ...[
                    SidebarItem(
                      key: const ValueKey('nav-task'),
                      icon: Icons.check_circle_outline_rounded,
                      label: tr('Tâches'),
                      count: state.openTasks.length,
                      selected: kind == ItemKind.task,
                      onTap: () => onKindChanged?.call(ItemKind.task),
                    ),
                    SidebarItem(
                      key: const ValueKey('nav-memo'),
                      icon: Icons.sticky_note_2_outlined,
                      label: tr('Mémos'),
                      count: state.memos.length,
                      selected: kind == ItemKind.memo,
                      onTap: () => onKindChanged?.call(ItemKind.memo),
                    ),
                  ],
                  header(tr('LISTES')),
                  SidebarItem(
                    icon: Icons.all_inbox_outlined,
                    label: tr('Toutes les listes'),
                    count: countFor(null),
                    selected: !state.planned && state.selectedListId == null,
                    subtle: kind != null,
                    onTap: () => select(null),
                  ),
                  // Comme « Planifié » dans Microsoft To Do (19/12/2026).
                  SidebarItem(
                    key: const ValueKey('nav-planned'),
                    icon: Icons.event_note_outlined,
                    label: tr('Planifié'),
                    count: state.plannedCount,
                    selected: state.planned,
                    subtle: kind != null,
                    onTap: () {
                      state.selectPlanned();
                      onSelected?.call();
                    },
                  ),
                  for (final l in state.lists)
                    SidebarItem(
                      key: ValueKey(l.id),
                      leading: ProgressRing(value: progressFor(l.id)),
                      label: l.name,
                      count: countFor(l.id),
                      selected: state.selectedListId == l.id,
                      subtle: kind != null,
                      onTap: () => select(l.id),
                      menu: _ListMenu(list: l),
                    ),
                  SidebarItem(
                    icon: Icons.add_rounded,
                    label: tr('Nouvelle liste'),
                    muted: true,
                    onTap: () async {
                      final name = await askName(
                        context,
                        title: tr('Nouvelle liste'),
                      );
                      if (name != null) {
                        await state.createList(name);
                        onSelected?.call();
                      }
                    },
                  ),
                  if (AiScope.maybeOf(context)?.hasModel ?? false)
                    SidebarItem(
                      key: const ValueKey('ask-lists'),
                      icon: Icons.auto_awesome_outlined,
                      label: tr('Proposer des listes (IA)'),
                      muted: true,
                      onTap: () {
                        askListProposals(context);
                        onSelected?.call();
                      },
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (kind != null) const _SyncRow(),
                  SidebarItem(
                    icon: Icons.settings_outlined,
                    label: tr('Paramètres'),
                    onTap: () {
                      onSelected?.call();
                      openSettings(context);
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// État de la synchronisation en bas du volet (PC). Un clic synchronise,
/// ou ouvre l'écran Compte si rien n'est configuré.
class _SyncRow extends StatelessWidget {
  const _SyncRow();

  @override
  Widget build(BuildContext context) {
    final c = SyncScope.of(context);
    return SidebarItem(
      icon: syncStatusIcon(c),
      label: syncStatusText(c),
      muted: true,
      onTap: () {
        if (c.status == SyncStatus.syncing) return;
        if (c.isConfigured && c.status != SyncStatus.error) {
          c.syncNow();
        } else {
          openAccountPage(context);
        }
      },
    );
  }
}

/// Anneau d'avancement d'une liste : part des tâches terminées.
class ProgressRing extends StatelessWidget {
  const ProgressRing({super.key, required this.value, this.size = 16});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return CustomPaint(
      size: Size.square(size),
      painter: _RingPainter(value, p.faint, p.muted),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.track, this.fill);

  final double value;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 1;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (value > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r - 2.5),
        -1.5708,
        6.28318 * value.clamp(0, 1),
        true,
        Paint()..color = fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.value != value || old.track != track || old.fill != fill;
}

/// Entrée du volet de navigation : icône, nom, nombre d'éléments, menu
/// (au survol sur PC). Sélection : fond gris, icône et texte accentués ;
/// [subtle] : texte en gras seulement (choix de la liste, secondaire par
/// rapport à Tâches / Mémos).
class SidebarItem extends StatefulWidget {
  const SidebarItem({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    required this.onTap,
    this.count,
    this.detail,
    this.selected = false,
    this.subtle = false,
    this.muted = false,
    this.menu,
  });

  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? detail;
  final int? count;
  final bool selected;
  final bool subtle;
  final bool muted;
  final VoidCallback onTap;
  final Widget? menu;

  @override
  State<SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final theme = Theme.of(context);
    final strong = widget.selected && !widget.subtle;
    final color = widget.muted ? p.muted : p.text;
    final count = widget.count;
    final bg = strong
        ? p.selected
        : _hover
        ? p.hover
        : Colors.transparent;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(7),
          child: InkWell(
            borderRadius: BorderRadius.circular(7),
            hoverColor: Colors.transparent,
            onTap: widget.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 34),
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 20,
                    child: Center(
                      child:
                          widget.leading ??
                          Icon(
                            widget.icon,
                            size: 18,
                            color: strong ? p.accent : p.muted,
                          ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.label,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: color,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                          if (widget.detail != null)
                            Text(
                              widget.detail!,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.menu != null && (_hover || widget.selected))
                    SizedBox(height: 28, width: 28, child: widget.menu)
                  else if (count != null && count > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '$count',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: p.faint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                  else
                    const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Logo de l'application, dessiné (même motif que l'icône) : carré
/// arrondi foncé, coche et deux lignes de note.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _MarkPainter(
      Palette.of(context).markTop,
      Palette.of(context).markBottom,
    ),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.top, this.bottom);

  final Color top;
  final Color bottom;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final bg = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [top, bottom],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.24)),
      bg,
    );
    final pen = Paint()
      ..color = const Color(0xFFF5F5F2)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = s * 0.085;
    final check = Path()
      ..moveTo(s * 0.22, s * 0.45)
      ..lineTo(s * 0.36, s * 0.59)
      ..lineTo(s * 0.58, s * 0.31);
    canvas.drawPath(check, pen);
    final thin = Paint()
      ..color = const Color(0xB3FFFFFF)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * 0.075;
    canvas.drawLine(
      Offset(s * 0.67, s * 0.40),
      Offset(s * 0.79, s * 0.40),
      thin,
    );
    canvas.drawLine(
      Offset(s * 0.22, s * 0.72),
      Offset(s * 0.79, s * 0.72),
      thin,
    );
  }

  @override
  bool shouldRepaint(covariant _MarkPainter old) =>
      old.top != top || old.bottom != bottom;
}

class _ListMenu extends StatelessWidget {
  const _ListMenu({required this.list});

  final TaskList list;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    return PopupMenuButton<String>(
      tooltip: tr('Options de la liste'),
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: const Icon(Icons.more_horiz_rounded),
      position: PopupMenuPosition.under,
      onSelected: (v) async {
        if (v == 'rename') {
          final name = await askName(
            context,
            title: tr('Renommer la liste'),
            initial: list.name,
          );
          if (name != null) await state.renameList(list.id, name);
        } else if (v == 'delete') {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(
                tr('Supprimer la liste « {name} » ?', {'name': list.name}),
              ),
              content: Text(
                tr('Ses tâches et ses mémos seront supprimés aussi.'),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr('Annuler')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr('Supprimer')),
                ),
              ],
            ),
          );
          if (ok == true) await state.deleteList(list.id);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: 'rename', child: Text(tr('Renommer'))),
        PopupMenuItem(value: 'delete', child: Text(tr('Supprimer'))),
      ],
    );
  }
}

/// Demande un nom ; renvoie `null` si l'utilisateur annule.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      void submit() {
        final v = controller.text.trim();
        if (v.isNotEmpty) Navigator.pop(ctx, v);
      }

      return AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('Nom')),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Annuler')),
          ),
          FilledButton(onPressed: submit, child: const Text('OK')),
        ],
      );
    },
  ).whenComplete(controller.dispose);
}
