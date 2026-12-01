import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'settings_page.dart';
import 'theme.dart';

/// Volet de navigation.
///
/// Sur PC : « Tâches » et « Mémos » en haut (une seule vue à la fois),
/// puis les listes, et « Paramètres » en bas. Sur téléphone (tiroir ☰) :
/// les listes et « Paramètres », Tâches / Mémos étant des onglets.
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

    int? countFor(String? listId) => kind == ItemKind.memo
        ? state.memoCount(listId)
        : state.openTaskCount(listId);

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: p.muted,
          fontWeight: FontWeight.w600,
        ),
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
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: [
                  const AppMark(size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Tâches et mémos',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                children: [
                  if (kind != null) ...[
                    SidebarItem(
                      key: const ValueKey('nav-task'),
                      icon: Icons.check_box_outlined,
                      label: 'Tâches',
                      count: state.openTasks.length,
                      selected: kind == ItemKind.task,
                      onTap: () => onKindChanged?.call(ItemKind.task),
                    ),
                    SidebarItem(
                      key: const ValueKey('nav-memo'),
                      icon: Icons.sticky_note_2_outlined,
                      label: 'Mémos',
                      count: state.memos.length,
                      selected: kind == ItemKind.memo,
                      onTap: () => onKindChanged?.call(ItemKind.memo),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Divider(),
                    ),
                  ],
                  header('Listes'),
                  SidebarItem(
                    icon: Icons.inbox_outlined,
                    label: 'Toutes les listes',
                    count: countFor(null),
                    selected: state.selectedListId == null,
                    subtle: kind != null,
                    onTap: () => select(null),
                  ),
                  for (final l in state.lists)
                    SidebarItem(
                      key: ValueKey(l.id),
                      icon: Icons.format_list_bulleted,
                      label: l.name,
                      count: countFor(l.id),
                      selected: state.selectedListId == l.id,
                      subtle: kind != null,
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
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 8),
              child: SidebarItem(
                icon: Icons.settings_outlined,
                label: 'Paramètres',
                onTap: () {
                  onSelected?.call();
                  openSettings(context);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Entrée du volet de navigation : icône, nom, nombre d'éléments, menu
/// (au survol sur PC). L'entrée sélectionnée a un fond gris et un trait
/// d'accent à gauche, comme dans Windows 11 ; [subtle] : texte en gras
/// seulement (choix de la liste, secondaire par rapport à Tâches / Mémos).
class SidebarItem extends StatefulWidget {
  const SidebarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count,
    this.detail,
    this.selected = false,
    this.subtle = false,
    this.muted = false,
    this.menu,
  });

  final IconData icon;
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
    final color = widget.muted ? p.muted : p.text;
    final count = widget.count;
    final bg = widget.selected && !widget.subtle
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
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            hoverColor: Colors.transparent,
            onTap: widget.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(
                children: [
                  Container(
                    width: 3,
                    height: 16,
                    decoration: BoxDecoration(
                      color: widget.selected && !widget.subtle
                          ? p.accent
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Icon(widget.icon, size: 18, color: color),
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
                    SizedBox(height: 28, width: 28, child: widget.menu)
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
