import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';

/// Ouvre le détail d'un élément : page entière sur téléphone, fenêtre sur PC.
Future<void> openItem(BuildContext context, Item item) {
  final wide = MediaQuery.sizeOf(context).width >= 840;
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 720),
          child: ItemDetail(item: item),
        ),
      ),
    );
  }
  return Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => ItemDetail(item: item)));
}

class ItemDetail extends StatefulWidget {
  const ItemDetail({super.key, required this.item});

  final Item item;

  @override
  State<ItemDetail> createState() => _ItemDetailState();
}

class _ItemDetailState extends State<ItemDetail> {
  late final TextEditingController _title;
  late final TextEditingController _body;
  Timer? _debounce;
  late AppState _state;

  Item get item => widget.item;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _state = AppScope.read(context);
  }

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: item.title);
    _body = TextEditingController(text: item.body);
  }

  @override
  void dispose() {
    _flushText();
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _flushText);
  }

  /// Enregistre le titre et le texte s'ils ont changé.
  void _flushText() {
    _debounce?.cancel();
    final title = _title.text.trim();
    final changed =
        (title.isNotEmpty && title != item.title) || _body.text != item.body;
    if (!changed || item.deleted) return;
    _state.updateItem(item, (i) {
      if (title.isNotEmpty) i.title = title;
      i.body = _body.text;
    });
  }

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final linked = state.linkedItems(item);
    final isTask = item.isTask;

    return Scaffold(
      appBar: AppBar(
        title: Text(item.kind.label),
        actions: [ItemActionsButton(item: item, onDeleted: _close)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isTask)
                Checkbox(
                  value: item.done,
                  onChanged: (_) => state.toggleDone(item),
                ),
              Expanded(
                child: TextField(
                  controller: _title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    decoration: item.done ? TextDecoration.lineThrough : null,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: 'Titre',
                  ),
                  maxLines: null,
                  onChanged: (_) => _scheduleSave(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (isTask) ..._taskFields(context),
          _ListField(item: item),
          const SizedBox(height: 16),
          TextField(
            controller: _body,
            decoration: InputDecoration(
              labelText: isTask ? 'Note' : 'Texte du mémo',
              alignLabelWithHint: true,
              border: const OutlineInputBorder(),
            ),
            minLines: isTask ? 3 : 8,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            onChanged: (_) => _scheduleSave(),
          ),
          const SizedBox(height: 24),
          _LinkedSection(item: item, linked: linked),
        ],
      ),
    );
  }

  List<Widget> _taskFields(BuildContext context) {
    final state = AppScope.of(context);
    final today = DateTime.now();
    return [
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.event_outlined),
        title: Text(
          item.dueDate == null
              ? 'Ajouter une échéance'
              : 'Échéance : ${formatDue(item.dueDate!, today)}',
        ),
        trailing: item.dueDate == null
            ? null
            : IconButton(
                tooltip: 'Retirer l\'échéance',
                icon: const Icon(Icons.close),
                onPressed: () =>
                    state.updateItem(item, (i) => i.dueDate = null),
              ),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: item.dueDate == null
                ? today
                : DateTime.parse(item.dueDate!),
            firstDate: DateTime(today.year - 5),
            lastDate: DateTime(today.year + 10),
          );
          if (picked != null) {
            await state.updateItem(item, (i) => i.dueDate = toIsoDate(picked));
          }
        },
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.flag_outlined),
        title: const Text('Importance'),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: SegmentedButton<Importance>(
            showSelectedIcon: false,
            segments: [
              for (final imp in Importance.values)
                ButtonSegment(
                  value: imp,
                  label: Text(imp == Importance.none ? 'Aucune' : imp.label),
                ),
            ],
            selected: {item.importance},
            onSelectionChanged: (s) =>
                state.updateItem(item, (i) => i.importance = s.first),
          ),
        ),
      ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.timer_outlined),
        title: const Text('Durée estimée'),
        trailing: DropdownButton<int?>(
          value: item.estimateMinutes,
          underline: const SizedBox.shrink(),
          items: [
            const DropdownMenuItem(value: null, child: Text('Non définie')),
            for (final m in {...durationChoices, ?item.estimateMinutes})
              DropdownMenuItem(value: m, child: Text(formatDuration(m))),
          ],
          onChanged: (v) =>
              state.updateItem(item, (i) => i.estimateMinutes = v),
        ),
      ),
    ];
  }
}

/// Choix de la liste d'un élément.
class _ListField extends StatelessWidget {
  const _ListField({required this.item});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final current = state.listById(item.listId);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.list),
      title: const Text('Liste'),
      trailing: DropdownButton<String?>(
        value: current?.id,
        underline: const SizedBox.shrink(),
        items: [
          const DropdownMenuItem(value: null, child: Text('Aucune')),
          for (final l in state.lists)
            DropdownMenuItem(value: l.id, child: Text(l.name)),
        ],
        onChanged: (v) => state.updateItem(item, (i) => i.listId = v),
      ),
    );
  }
}

/// Section « Mémos liés » / « Tâches liées ».
class _LinkedSection extends StatelessWidget {
  const _LinkedSection({required this.item, required this.linked});

  final Item item;
  final List<Item> linked;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final title = item.isTask ? 'Mémos liés' : 'Tâches liées';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$title (${linked.length})',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.link),
              label: const Text('Lier'),
              onPressed: () => runItemAction(context, ItemAction.link, item),
            ),
          ],
        ),
        if (linked.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Aucun lien. Utilisez « Lier » ou le menu ⋮ pour créer un '
              'élément lié.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final other in linked)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              other.isTask
                  ? (other.done
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank)
                  : Icons.notes,
            ),
            title: Text(
              other.title,
              style: other.done
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            subtitle: Text(other.kind.label),
            onTap: () => openItem(context, other),
            trailing: IconButton(
              tooltip: 'Retirer le lien',
              icon: const Icon(Icons.link_off),
              onPressed: () => state.unlink(item, other),
            ),
          ),
      ],
    );
  }
}
