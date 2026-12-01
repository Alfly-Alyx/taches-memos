import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'item_column.dart';
import 'list_sidebar.dart';
import 'sync_status.dart';

/// Largeur à partir de laquelle on affiche la disposition « PC ».
const desktopBreakpoint = 840.0;

/// Écran principal : onglets Tâches / Mémos sur téléphone, barre latérale
/// et bascule Tâches / Mémos sur PC.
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

/// PC : listes à gauche, puis tâches OU mémos (bascule sous le titre,
/// comme les onglets du téléphone). Les réglages sont dans « Paramètres ».
class DesktopLayout extends StatefulWidget {
  const DesktopLayout({super.key});

  @override
  State<DesktopLayout> createState() => _DesktopLayoutState();
}

class _DesktopLayoutState extends State<DesktopLayout> {
  ItemKind _kind = ItemKind.task;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: 260, child: ListSidebar()),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: ItemColumn(
                  key: ValueKey(_kind),
                  kind: _kind,
                  showHeader: true,
                  headerTrailing: const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SyncButton(),
                  ),
                  switcher: SegmentedButton<ItemKind>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: ItemKind.task,
                        icon: const Icon(Icons.check_circle_outline),
                        label: Text('Tâches (${state.openTasks.length})'),
                      ),
                      ButtonSegment(
                        value: ItemKind.memo,
                        icon: const Icon(Icons.notes),
                        label: Text('Mémos (${state.memos.length})'),
                      ),
                    ],
                    selected: {_kind},
                    onSelectionChanged: (s) => setState(() => _kind = s.first),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
