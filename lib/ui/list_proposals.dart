import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../ai/ai_controller.dart';
import '../ai/assistant.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'theme.dart';

/// Liste proposée par l'IA, au-dessus des tâches. Rien n'est créé ni
/// déplacé sans l'accord de l'utilisateur.
class ListProposalBanner extends StatelessWidget {
  const ListProposalBanner({super.key, required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.maybeOf(context);
    if (ai == null) return const SizedBox.shrink();
    final state = AppScope.of(context);
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final l = ai.listProposals;
        if (l.isEmpty) return const SizedBox.shrink();
        final prop = l.first;
        final p = Palette.of(context);
        final theme = Theme.of(context);
        final titres = [
          for (final id in prop.itemIds)
            if (state.itemById(id) case final i? when !i.done) i.title,
        ];
        return Padding(
          padding: padding,
          child: Material(
            key: const ValueKey('list-proposal'),
            color: p.accentSoft,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_outlined,
                        size: 18,
                        color: p.accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          prop.listId == null
                              ? tr('L\'IA propose une liste : {name}', {
                                  'name': prop.name,
                                })
                              : tr('L\'IA propose de ranger dans {name}', {
                                  'name': prop.name,
                                }),
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    titres.join(', '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
                  ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => _open(context, ai, prop),
                        child: Text(
                          prop.listId == null
                              ? tr('Voir et créer')
                              : tr('Voir et ranger'),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: p.muted),
                        onPressed: () => ai.refuseList(prop),
                        child: Text(tr('Refuser')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _open(
    BuildContext context,
    AiController ai,
    ListProposal prop,
  ) => showDialog<void>(
    context: context,
    builder: (_) => _ProposalDialog(ai: ai, prop: prop),
  );
}

/// Nom de la liste et tâches à y mettre, modifiables avant de valider.
class _ProposalDialog extends StatefulWidget {
  const _ProposalDialog({required this.ai, required this.prop});

  final AiController ai;
  final ListProposal prop;

  @override
  State<_ProposalDialog> createState() => _ProposalDialogState();
}

class _ProposalDialogState extends State<_ProposalDialog> {
  late final _name = TextEditingController(text: widget.prop.name);
  late final Set<String> _ids = widget.prop.itemIds.toSet();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.ai.state;
    final nouvelle = widget.prop.listId == null;
    final items = [for (final id in widget.prop.itemIds) ?state.itemById(id)];
    return AlertDialog(
      title: Text(
        nouvelle
            ? tr('Nouvelle liste')
            : tr('Ranger dans {name}', {'name': widget.prop.name}),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (nouvelle)
                TextField(
                  key: const ValueKey('list-proposal-name'),
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Nom')),
                  onChanged: (_) => setState(() {}),
                ),
              for (final i in items)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _ids.contains(i.id),
                  title: Text(i.title),
                  subtitle: i.done ? Text(tr('Terminée')) : null,
                  onChanged: (v) =>
                      setState(() => v! ? _ids.add(i.id) : _ids.remove(i.id)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          onPressed: _ids.isEmpty || _name.text.trim().isEmpty
              ? null
              : () {
                  Navigator.pop(context);
                  widget.ai.acceptList(
                    widget.prop,
                    name: _name.text,
                    itemIds: _ids,
                  );
                },
          child: Text(nouvelle ? tr('Créer la liste') : tr('Ranger')),
        ),
      ],
    );
  }
}

/// Demande des listes à l'IA tout de suite (entrée du volet).
Future<void> askListProposals(BuildContext context) async {
  final ai = AiScope.read(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String t) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t)));
  if (ai.busy) {
    say(tr('L\'IA est déjà en train de travailler.'));
    return;
  }
  if (ai.state.unlistedTasks().where((t) => !t.done).isEmpty) {
    say(tr('Toutes les tâches sont déjà dans une liste.'));
    return;
  }
  say(tr('L\'IA cherche des listes…'));
  try {
    final n = await ai.askLists();
    say(
      n == 0
          ? tr('Aucune liste à proposer pour l\'instant.')
          : tr('Proposition affichée au-dessus des tâches.'),
    );
  } catch (e) {
    say(tr('Échec : {e}', {'e': e}));
  }
}
