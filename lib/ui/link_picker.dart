import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';

/// Fenêtre de recherche pour choisir l'élément à lier à [item].
Future<Item?> showLinkPicker(BuildContext context, Item item) {
  return showDialog<Item>(
    context: context,
    builder: (_) => _LinkPickerDialog(item: item),
  );
}

class _LinkPickerDialog extends StatefulWidget {
  const _LinkPickerDialog({required this.item});

  final Item item;

  @override
  State<_LinkPickerDialog> createState() => _LinkPickerDialogState();
}

class _LinkPickerDialogState extends State<_LinkPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final candidates = state.linkCandidates(widget.item, _query);
    final wantMemo = widget.item.kind == ItemKind.task;
    return AlertDialog(
      title: Text(wantMemo ? 'Lier à un mémo' : 'Lier à une tâche'),
      contentPadding: const EdgeInsets.fromLTRB(0, 16, 0, 0),
      content: SizedBox(
        width: 420,
        height: 400,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Rechercher',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? Center(
                      child: Text(
                        wantMemo ? 'Aucun mémo à lier' : 'Aucune tâche à lier',
                      ),
                    )
                  : ListView.builder(
                      itemCount: candidates.length,
                      itemBuilder: (_, i) {
                        final c = candidates[i];
                        final list = state.listById(c.listId);
                        return ListTile(
                          leading: Icon(
                            c.isTask
                                ? (c.done
                                      ? Icons.check_box_outlined
                                      : Icons.check_box_outline_blank)
                                : Icons.notes,
                          ),
                          title: Text(c.title),
                          subtitle: list == null ? null : Text(list.name),
                          onTap: () => Navigator.pop(context, c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
      ],
    );
  }
}
