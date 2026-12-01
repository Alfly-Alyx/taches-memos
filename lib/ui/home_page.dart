import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'item_column.dart';
import 'list_sidebar.dart';
import 'sync_status.dart';

/// Largeur à partir de laquelle on affiche la disposition « PC ».
const desktopBreakpoint = 840.0;

/// Écran principal : deux onglets sur téléphone, colonnes sur PC.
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

/// PC : listes à gauche, tâches au centre, mémos à droite (repliables).
/// Glisser un élément sur un élément de l'autre colonne crée un lien.
class DesktopLayout extends StatefulWidget {
  const DesktopLayout({super.key});

  @override
  State<DesktopLayout> createState() => _DesktopLayoutState();
}

class _DesktopLayoutState extends State<DesktopLayout> {
  bool _memosVisible = true;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(state.selectedListName),
        actions: [
          IconButton(
            tooltip: _memosVisible ? 'Masquer les mémos' : 'Afficher les mémos',
            icon: Icon(
              _memosVisible ? Icons.view_sidebar : Icons.view_sidebar_outlined,
            ),
            onPressed: () => setState(() => _memosVisible = !_memosVisible),
          ),
          const SyncButton(),
          const SizedBox(width: 8),
        ],
      ),
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(width: 240, child: ListSidebar()),
          const VerticalDivider(width: 1),
          const Expanded(
            flex: 3,
            child: ItemColumn(
              kind: ItemKind.task,
              showHeader: true,
              dragAndDrop: true,
            ),
          ),
          if (_memosVisible) ...[
            const VerticalDivider(width: 1),
            const Expanded(
              flex: 2,
              child: ItemColumn(
                kind: ItemKind.memo,
                showHeader: true,
                dragAndDrop: true,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
