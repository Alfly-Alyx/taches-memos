import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'item_column.dart';
import 'list_sidebar.dart';
import 'sync_status.dart';
import 'theme.dart';

/// Largeur à partir de laquelle on affiche la disposition « PC ».
const desktopBreakpoint = 840.0;

/// Écran principal : onglets Tâches / Mémos sur téléphone, volet de
/// navigation sur PC.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= desktopBreakpoint
          ? const DesktopLayout()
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
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text(state.selectedListName),
            actions: const [SortMenuButton(), SyncButton()],
            bottom: TabBar(
              tabs: [
                Tab(text: 'Tâches (${state.openTasks.length})'),
                Tab(text: 'Mémos (${state.memos.length})'),
              ],
            ),
          ),
          drawer: Drawer(
            child: SafeArea(
              child: ListSidebar(
                onSelected: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          body: const SafeArea(
            top: false,
            child: TabBarView(
              children: [
                ItemColumn(kind: ItemKind.task),
                ItemColumn(kind: ItemKind.memo),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// PC : volet de navigation à gauche (Tâches, Mémos, listes, Paramètres)
/// et, à droite, la vue choisie : tâches OU mémos, jamais côte à côte.
/// Ctrl+1 / Ctrl+2 passent de l'une à l'autre.
class DesktopLayout extends StatefulWidget {
  const DesktopLayout({super.key});

  @override
  State<DesktopLayout> createState() => _DesktopLayoutState();
}

class _DesktopLayoutState extends State<DesktopLayout> {
  ItemKind _kind = ItemKind.task;

  void _show(ItemKind k) => setState(() => _kind = k);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Ctrl+1 : tâches ; Ctrl+2 : mémos. Actif où que soit le focus, tant
  /// que l'écran principal est affiché.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent ||
        !HardwareKeyboard.instance.isControlPressed ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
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
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 250,
            child: ListSidebar(kind: _kind, onKindChanged: _show),
          ),
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                color: p.card,
                border: Border(
                  top: BorderSide(color: p.line),
                  left: BorderSide(color: p.line),
                ),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(8),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: ItemColumn(
                key: ValueKey(_kind),
                kind: _kind,
                showHeader: true,
                headerTrailing: const SyncButton(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
