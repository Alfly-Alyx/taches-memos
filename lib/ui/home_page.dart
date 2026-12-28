import 'dart:async';

import 'package:flutter/services.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../import/shared_import.dart';
import '../model/models.dart';
import '../reminders/reminder_scheduler.dart';
import 'app_scope.dart';
import 'item_column.dart';
import 'import_page.dart';
import 'item_detail.dart';
import 'list_sidebar.dart';
import 'selection.dart';
import 'sync_status.dart';
import 'theme.dart';

/// Largeur à partir de laquelle on affiche la disposition « PC ».
const desktopBreakpoint = 840.0;

/// Écran principal : onglets Tâches / Mémos sur téléphone, volet de
/// navigation sur PC.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  StreamSubscription<SharedContent>? _shares;
  StreamSubscription<String>? _reminders;
  final _desktop = GlobalKey<_DesktopLayoutState>();

  @override
  void initState() {
    super.initState();
    // Texte ou fichier partagé vers l'appli (Windows : « Ouvrir avec ») →
    // écran Importer.
    // Ici et non dans une des deux mises en page : sur téléphone, c'est
    // MobileLayout qui est affichée (le partage n'était jamais lu).
    _shares = SharedImport.incoming.listen(_openShared);
    // Notification de rappel touchée → la tâche s'ouvre.
    _reminders = ReminderChannel.opened.listen(_openReminded);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final id = await ReminderChannel.takeOpened();
      if (id != null) _openReminded(id);
      final c = await SharedImport.take();
      if (c != null) _openShared(c);
    });
  }

  void _openShared(SharedContent c) {
    if (!mounted) return;
    openImportPage(context, shared: c);
  }

  void _openReminded(String id) {
    if (!mounted) return;
    final item = AppScope.read(context).itemById(id);
    if (item == null) return;
    // PC : panneau de droite, comme par un clic dans la liste. Si une autre
    // page est ouverte (Importer…), la fiche s'affiche par-dessus.
    final desktop = _desktop.currentState;
    if (desktop != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      desktop.open(item);
    } else {
      openItem(context, item);
    }
  }

  @override
  void dispose() {
    _shares?.cancel();
    _reminders?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= desktopBreakpoint
          ? DesktopLayout(key: _desktop)
          : const MobileLayout(),
    );
  }
}

/// Téléphone : onglets « Tâches » et « Mémos » en haut, passage de l'un à
/// l'autre en touchant l'onglet ou en glissant horizontalement.
class MobileLayout extends StatelessWidget {
  const MobileLayout({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) => _SnackBarAboveAddBar(
          child: Scaffold(
            appBar: AppBar(
              title: Text(state.selectedListName),
              actions: [
                IconButton(
                  key: const ValueKey('filter-toggle'),
                  tooltip: tr('Filtrer'),
                  isSelected: state.filterOpen || state.filterActive,
                  icon: const Icon(Icons.search_rounded),
                  onPressed: () => state.setFilterOpen(
                    !(state.filterOpen || state.filterActive),
                  ),
                ),
                const SortMenuButton(),
                const SyncButton(),
              ],
              bottom: TabBar(
                tabs: [
                  Tab(
                    text: tr('Tâches ({length})', {
                      'length': state.openTasks.length,
                    }),
                  ),
                  Tab(
                    text: tr('Mémos ({length})', {
                      'length': state.memos.length,
                    }),
                  ),
                ],
              ),
            ),
            // Bande de bord plus large que par défaut (20) : en navigation
            // par gestes, Android garde le tout bord pour « Retour ».
            drawerEdgeDragWidth: 40 + MediaQuery.paddingOf(context).left,
            drawer: Drawer(
              child: SafeArea(
                child: ListSidebar(
                  onSelected: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
            body: const SafeArea(
              top: false,
              child: _SwipeToMenu(
                child: TabBarView(
                  children: [
                    ItemColumn(kind: ItemKind.task),
                    ItemColumn(kind: ItemKind.memo),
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

/// Messages en bas de l'écran (« Tâche supprimée / Annuler »…) posés
/// au-dessus de la barre « Nouvelle tâche » au lieu de la recouvrir
/// (capture d'Alyx, Pixel 8, 0.3.2).
class _SnackBarAboveAddBar extends StatelessWidget {
  const _SnackBarAboveAddBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: mobileAddBarHeight,
      builder: (context, h, child) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(
              behavior: SnackBarBehavior.floating,
              insetPadding: EdgeInsets.fromLTRB(12, 0, 12, h + 8),
            ),
          ),
          child: child!,
        );
      },
      child: child,
    );
  }
}

/// Glisser de gauche à droite sur l'onglet « Tâches » (le premier) ouvre
/// le menu des listes. Sur « Mémos », le même geste revient d'abord aux
/// tâches.
class _SwipeToMenu extends StatefulWidget {
  const _SwipeToMenu({required this.child});

  final Widget child;

  @override
  State<_SwipeToMenu> createState() => _SwipeToMenuState();
}

class _SwipeToMenuState extends State<_SwipeToMenu> {
  /// Distance glissée au-delà du premier onglet.
  double _pulled = 0;

  static const _threshold = 48.0;

  bool _onNotification(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.horizontal) return false;
    if (n is ScrollStartNotification) {
      _pulled = 0;
    } else if (n is OverscrollNotification &&
        n.dragDetails != null &&
        n.overscroll < 0 &&
        n.metrics.pixels <= n.metrics.minScrollExtent) {
      _pulled -= n.overscroll;
      if (_pulled >= _threshold) {
        _pulled = double.negativeInfinity;
        Scaffold.of(context).openDrawer();
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: _onNotification,
        child: widget.child,
      );
}

/// PC : trois zones, comme Apple Notes ou Linear. À gauche le volet de
/// navigation (Tâches, Mémos, listes, Paramètres) ; au centre la vue
/// choisie, tâches OU mémos ; à droite, le détail de l'élément ouvert.
/// Ctrl+1 / Ctrl+2 passent des tâches aux mémos, Échap ferme le détail.
class DesktopLayout extends StatefulWidget {
  const DesktopLayout({super.key});

  @override
  State<DesktopLayout> createState() => _DesktopLayoutState();
}

class _DesktopLayoutState extends State<DesktopLayout> {
  ItemKind _kind = ItemKind.task;
  final _selection = ValueNotifier<String?>(null);

  void _show(ItemKind k) {
    if (k == _kind) return;
    _selection.value = null;
    setState(() => _kind = k);
  }

  /// Affiche la fiche de [item] dans le panneau de droite.
  void open(Item item) {
    _show(item.kind);
    _selection.value = item.id;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _selection.dispose();
    super.dispose();
  }

  /// Ctrl+1 : tâches ; Ctrl+2 : mémos ; Échap : ferme le détail. Actif où
  /// que soit le focus, tant que l'écran principal est affiché.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && _selection.value != null) {
      _selection.value = null;
      return true;
    }
    if (!HardwareKeyboard.instance.isControlPressed) return false;
    final k = switch (e.logicalKey) {
      LogicalKeyboardKey.digit1 || LogicalKeyboardKey.numpad1 => ItemKind.task,
      LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => ItemKind.memo,
      _ => null,
    };
    if (k == null) return false;
    _show(k);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final state = AppScope.of(context);
    return DetailHost(
      selection: _selection,
      child: Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 248,
              child: ListSidebar(kind: _kind, onKindChanged: _show),
            ),
            VerticalDivider(width: 1, color: p.line),
            Expanded(
              child: ItemColumn(
                key: ValueKey(_kind),
                kind: _kind,
                showHeader: true,
              ),
            ),
            ValueListenableBuilder<String?>(
              valueListenable: _selection,
              builder: (context, id, _) {
                final item = id == null ? null : state.itemById(id);
                if (id != null && (item == null || item.kind != _kind)) {
                  // Élément supprimé ou transformé : on ferme le détail.
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _selection.value = null,
                  );
                }
                final open = item != null && item.kind == _kind;
                return AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.centerLeft,
                  child: open
                      ? SizedBox(
                          width: 420,
                          child: Material(
                            color: p.card,
                            shape: Border(left: BorderSide(color: p.line)),
                            child: ItemDetail(
                              key: ValueKey(item.id),
                              item: item,
                              embedded: true,
                              onClose: () => _selection.value = null,
                            ),
                          ),
                        )
                      : const SizedBox(width: 0),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
