import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import 'ai_settings_page.dart';
import 'app_scope.dart';
import 'import_page.dart';
import 'sync_scope.dart';
import 'sync_status.dart';
import 'theme.dart';

/// Barre des listes : « Tout » puis les listes de l'utilisateur, et en bas
/// les réglages.
///
/// Barre latérale sur PC, tiroir (menu ☰) sur téléphone.
class ListSidebar extends StatelessWidget {
  const ListSidebar({super.key, this.onSelected});

  /// Appelé après le choix d'une liste (ferme le tiroir sur téléphone).
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final p = Palette.of(context);
    void select(String? id) {
      state.selectList(id);
      onSelected?.call();
    }

    return Material(
      color: p.sidebar,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 20, 12, 16),
              child: Row(
                children: [
                  const AppMark(size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tâches et mémos',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  SidebarItem(
                    icon: Icons.inbox_outlined,
                    label: 'Tout',
                    count: state.openTaskCount(null),
                    selected: state.selectedListId == null,
                    onTap: () => select(null),
                  ),
                  if (state.lists.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
                      child: Text(
                        'LISTES',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: p.muted,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  for (final l in state.lists)
                    SidebarItem(
                      key: ValueKey(l.id),
                      icon: Icons.format_list_bulleted,
                      label: l.name,
                      count: state.openTaskCount(l.id),
                      selected: state.selectedListId == l.id,
                      onTap: () => select(l.id),
                      menu: _ListMenu(list: l),
                    ),
                  SidebarItem(
                    icon: Icons.add,
                    label: 'Nouvelle liste',
                    muted: true,
                    onTap: () async {
                      final name = await askName(
                        context,
                        title: 'Nouvelle liste',
                      );
                      if (name != null) {
                        await state.createList(name);
                        onSelected?.call();
                      }
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Builder(
                    builder: (context) {
                      final sync = SyncScope.of(context);
                      return SidebarItem(
                        icon: syncStatusIcon(sync),
                        label: 'Compte et synchronisation',
                        detail: syncStatusText(sync),
                        onTap: () {
                          onSelected?.call();
                          openAccountPage(context);
                        },
                      );
                    },
                  ),
                  Builder(
                    builder: (context) {
                      final ai = AiScope.of(context);
                      return SidebarItem(
                        icon: Icons.auto_awesome_outlined,
                        label: 'IA locale',
                        detail: ai.hasModel ? 'Modèle actif' : 'Règles simples',
                        onTap: () {
                          onSelected?.call();
                          openAiSettings(context);
                        },
                      );
                    },
                  ),
                  SidebarItem(
                    icon: Icons.download_outlined,
                    label: 'Importer',
                    detail: 'Texte, To Do, PDF',
                    onTap: () {
                      onSelected?.call();
                      openImportPage(context);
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

/// Entrée de la barre latérale : icône, nom, nombre de tâches ouvertes,
/// menu (au survol sur PC).
class SidebarItem extends StatefulWidget {
  const SidebarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.detail,
    this.selected = false,
    this.muted = false,
    this.menu,
  });

  final IconData icon;
  final String label;
  final String? detail;
  final int? count;
  final bool selected;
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
    final color = widget.muted ? p.muted : p.text;
    final count = widget.count;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: widget.selected ? p.selected : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: widget.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  children: [
                    Icon(widget.icon, size: 20, color: color),
                    const SizedBox(width: 12),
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
                                    : null,
                              ),
                            ),
                            if (widget.detail != null)
                              Text(
                                widget.detail!,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: p.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (widget.menu != null && (_hover || widget.selected))
                      SizedBox(height: 32, width: 32, child: widget.menu)
                    else if (count != null && count > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '$count',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: p.muted,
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
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final bg = Paint()..color = const Color(0xFF2A2A2E);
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
      ..color = const Color(0xFFA8A8AC)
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
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ListMenu extends StatelessWidget {
  const _ListMenu({required this.list});

  final TaskList list;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    return PopupMenuButton<String>(
      tooltip: 'Options de la liste',
      padding: EdgeInsets.zero,
      iconSize: 18,
      onSelected: (v) async {
        if (v == 'rename') {
          final name = await askName(
            context,
            title: 'Renommer la liste',
            initial: list.name,
          );
          if (name != null) await state.renameList(list.id, name);
        } else if (v == 'delete') {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text('Supprimer la liste « ${list.name} » ?'),
              content: const Text(
                'Ses tâches et ses mémos seront supprimés aussi.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Supprimer'),
                ),
              ],
            ),
          );
          if (ok == true) await state.deleteList(list.id);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'rename', child: Text('Renommer')),
        PopupMenuItem(value: 'delete', child: Text('Supprimer')),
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
          decoration: const InputDecoration(hintText: 'Nom'),
          onSubmitted: (_) => submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(onPressed: submit, child: const Text('OK')),
        ],
      );
    },
  ).whenComplete(controller.dispose);
}
