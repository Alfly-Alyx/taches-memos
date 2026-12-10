import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import 'app_scope.dart';

/// Fenêtre de recherche pour choisir l'élément à lier à [item].
Future<Item?> showLinkPicker(BuildContext context, Item item) {
  final state = AppScope.read(context);
  final wantMemo = item.kind == ItemKind.task;
  return showItemPicker(
    context,
    title: wantMemo ? tr('Lier à un mémo') : tr('Lier à une tâche'),
    emptyText: wantMemo ? tr('Aucun mémo à lier') : tr('Aucune tâche à lier'),
    candidates: (q) => state.linkCandidates(item, q),
  );
}

/// Fenêtre de recherche générique parmi des éléments.
Future<Item?> showItemPicker(
  BuildContext context, {
  required String title,
  required String emptyText,
  required List<Item> Function(String query) candidates,
}) {
  return showDialog<Item>(
    context: context,
    builder: (_) => _ItemPickerDialog(
      title: title,
      emptyText: emptyText,
      candidates: candidates,
    ),
  );
}

class _ItemPickerDialog extends StatefulWidget {
  const _ItemPickerDialog({
    required this.title,
    required this.emptyText,
    required this.candidates,
  });

  final String title;
  final String emptyText;
  final List<Item> Function(String query) candidates;

  @override
  State<_ItemPickerDialog> createState() => _ItemPickerDialogState();
}

class _ItemPickerDialogState extends State<_ItemPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final candidates = widget.candidates(_query);
    return AlertDialog(
      title: Text(widget.title),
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
                decoration: InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: tr('Rechercher'),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: candidates.isEmpty
                  ? Center(child: Text(widget.emptyText))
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
          child: Text(tr('Annuler')),
        ),
      ],
    );
  }
}
