import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'link_picker.dart';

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
          if (isTask && !item.done) ...[
            const SizedBox(height: 16),
            _SuggestionSection(task: item),
          ],
          if (isTask) ...[
            const SizedBox(height: 24),
            _DependencySection(task: item),
          ],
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

/// Section « Dépend de » : tâches à terminer avant celle-ci.
class _DependencySection extends StatelessWidget {
  const _DependencySection({required this.task});

  final Item task;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final deps = state.dependenciesOf(task);
    final dependents = state.dependentsOf(task);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Dépend de (${deps.length})',
                style: theme.textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              icon: const Icon(Icons.account_tree_outlined),
              label: const Text('Ajouter'),
              onPressed: () async {
                final other = await showItemPicker(
                  context,
                  title: 'Cette tâche dépend de…',
                  emptyText: 'Aucune tâche disponible',
                  candidates: (q) => state.dependencyCandidates(task, q),
                );
                if (other != null) await state.addDependency(task, other);
              },
            ),
          ],
        ),
        if (deps.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Aucune. Une tâche qui dépend d\'une autre non terminée passe '
              'après les autres dans le tri par priorité.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final d in deps)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              d.done ? Icons.check_box_outlined : Icons.check_box_outline_blank,
            ),
            title: Text(
              d.title,
              style: d.done
                  ? const TextStyle(decoration: TextDecoration.lineThrough)
                  : null,
            ),
            onTap: () => openItem(context, d),
            trailing: IconButton(
              tooltip: 'Retirer la dépendance',
              icon: const Icon(Icons.close),
              onPressed: () => state.removeDependency(task, d),
            ),
          ),
        if (dependents.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Bloque : ${dependents.map((t) => t.title).join(', ')}',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// Suggestions (IA ou règles) : échéance, importance, durée, dépendances.
/// Rien n'est appliqué sans un clic.
class _SuggestionSection extends StatefulWidget {
  const _SuggestionSection({required this.task});

  final Item task;

  @override
  State<_SuggestionSection> createState() => _SuggestionSectionState();
}

class _SuggestionSectionState extends State<_SuggestionSection> {
  bool _loading = false;
  String? _error;

  Future<void> _ask() async {
    final ai = AiScope.read(context);
    final state = AppScope.read(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await ai.run(
        (a) => a.suggest(widget.task, state.openTasks, DateTime.now()),
      );
      await ai.storeSuggestion(widget.task.id, s);
      if (s.isEmpty) _error = 'Aucune suggestion.';
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.of(context);
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final task = widget.task;
    final s = ai.suggestionFor(task.id);
    final chips = <Widget>[];
    if (s != null) {
      if (s.dueDate != null) {
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.event_outlined),
            label: Text('Échéance : ${formatDue(s.dueDate!, DateTime.now())}'),
            onPressed: () => ai.applySuggestion(
              task,
              s,
              importance: false,
              duration: false,
              deps: false,
            ),
          ),
        );
      }
      if (s.importance != null && s.importance != Importance.none) {
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.flag_outlined),
            label: Text('Importance ${s.importance!.label.toLowerCase()}'),
            onPressed: () => ai.applySuggestion(
              task,
              s,
              due: false,
              duration: false,
              deps: false,
            ),
          ),
        );
      }
      if (s.estimateMinutes != null) {
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.timer_outlined),
            label: Text(formatDuration(s.estimateMinutes!)),
            onPressed: () => ai.applySuggestion(
              task,
              s,
              due: false,
              importance: false,
              deps: false,
            ),
          ),
        );
      }
      for (final id in s.dependsOn) {
        final other = state.itemById(id);
        if (other == null) continue;
        chips.add(
          ActionChip(
            avatar: const Icon(Icons.account_tree_outlined),
            label: Text('Après : ${other.title}'),
            onPressed: () => state.addDependency(task, other),
          ),
        );
      }
    }
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ai.hasModel ? 'Suggestions de l\'IA' : 'Suggestions',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (_loading)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  TextButton(
                    onPressed: _ask,
                    child: Text(s == null ? 'Proposer' : 'Recommencer'),
                  ),
              ],
            ),
            if (s != null && s.reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(s.reason, style: theme.textTheme.bodySmall),
              ),
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: chips),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: () => ai.applySuggestion(task, s!),
                    child: const Text('Tout appliquer'),
                  ),
                  TextButton(
                    onPressed: () => ai.dismissSuggestion(task.id),
                    child: const Text('Ignorer'),
                  ),
                ],
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_error!, style: theme.textTheme.bodySmall),
              ),
            if (s == null && _error == null && !ai.hasModel)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Sans modèle d\'IA, seules les indications écrites dans le '
                  'titre sont reconnues. Voir « IA locale ».',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
