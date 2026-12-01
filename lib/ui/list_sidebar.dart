import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import 'ai_settings_page.dart';
import 'app_scope.dart';
import 'import_page.dart';
import 'sync_scope.dart';
import 'sync_status.dart';

/// Barre des listes : « Tout » puis les listes de l'utilisateur.
///
/// Barre latérale sur PC, tiroir (menu ☰) sur téléphone.
class ListSidebar extends StatelessWidget {
  const ListSidebar({super.key, this.onSelected});

  /// Appelé après le choix d'une liste (ferme le tiroir sur téléphone).
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    void select(String? id) {
      state.selectList(id);
      onSelected?.call();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            children: [
              ListTile(
                leading: const Icon(Icons.inbox_outlined),
                title: const Text('Tout'),
                selected: state.selectedListId == null,
                onTap: () => select(null),
              ),
              const Divider(),
              for (final l in state.lists)
                ListTile(
                  key: ValueKey(l.id),
                  leading: const Icon(Icons.list),
                  title: Text(l.name),
                  selected: state.selectedListId == l.id,
                  onTap: () => select(l.id),
                  trailing: _ListMenu(list: l),
                ),
            ],
          ),
        ),
        const Divider(),
        Builder(
          builder: (context) {
            final sync = SyncScope.of(context);
            return ListTile(
              leading: Icon(syncStatusIcon(sync)),
              title: const Text('Compte et synchronisation'),
              subtitle: Text(syncStatusText(sync)),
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
            return ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('IA locale'),
              subtitle: Text(
                ai.hasModel ? ai.config.mode.label : 'Règles simples',
              ),
              onTap: () {
                onSelected?.call();
                openAiSettings(context);
              },
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('Importer'),
          subtitle: const Text('Texte, To Do, PDF'),
          onTap: () {
            onSelected?.call();
            openImportPage(context);
          },
        ),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('Nouvelle liste'),
          onTap: () async {
            final name = await askName(context, title: 'Nouvelle liste');
            if (name != null) {
              await state.createList(name);
              onSelected?.call();
            }
          },
        ),
      ],
    );
  }
}

class _ListMenu extends StatelessWidget {
  const _ListMenu({required this.list});

  final TaskList list;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    return PopupMenuButton<String>(
      tooltip: 'Options de la liste',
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
