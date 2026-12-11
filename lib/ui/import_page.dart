import 'package:file_picker/file_picker.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../import/pdf_text.dart';
import '../import/text_import.dart';
import '../import/todo_graph.dart';
import '../storage/oauth.dart';
import '../storage/storage_backend.dart' show StorageException;

import 'package:url_launcher/url_launcher.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';

void openImportPage(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'importer'),
      builder: (_) => const ImportPage(),
    ),
  );
}

/// Écran « Importer » : texte collé (notes, Microsoft To Do) ou PDF, analysé
/// sur l'appareil, puis aperçu modifiable avant l'ajout.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key});

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final _text = TextEditingController();
  List<ImportCandidate>? _candidates;
  bool _createLists = true;
  bool _skipDone = true;
  String? _targetListId;
  bool _busy = false;
  String? _error;

  /// Analyse par l'IA en cours : morceaux traités / total.
  int _aiDone = 0;
  int _aiTotal = 0;
  bool _aiRunning = false;
  bool _cancel = false;

  /// Dernière case cliquée dans l'aperçu (pour Maj+clic).
  int? _anchor;

  void _toggleCandidate(List<ImportCandidate> all, int index, bool value) {
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (shift && _anchor != null && _anchor! < all.length) {
      final lo = _anchor! < index ? _anchor! : index;
      final hi = _anchor! < index ? index : _anchor!;
      for (var i = lo; i <= hi; i++) {
        all[i].include = value;
      }
    } else {
      all[index].include = value;
    }
    _anchor = index;
    setState(() {});
  }

  void _setAll(bool value) {
    for (final c in _candidates ?? const <ImportCandidate>[]) {
      c.include = value;
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _targetListId = AppScope.read(context).selectedListId;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _analyze() {
    final result = parseImportText(_text.text, DateTime.now());
    for (final c in result) {
      if (_skipDone && c.done) c.include = false;
    }
    setState(() {
      _candidates = result;
      _error = result.isEmpty ? tr('Aucune tâche ni aucun mémo trouvé.') : null;
    });
  }

  Future<void> _analyzeWithAi() async {
    final ai = AiScope.read(context);
    setState(() {
      _busy = true;
      _aiRunning = true;
      _cancel = false;
      _aiDone = 0;
      _aiTotal = 0;
      _error = null;
    });
    try {
      final result = await ai.run(
        (a) => a.detect(
          _text.text,
          DateTime.now(),
          onProgress: (done, total) {
            if (mounted) {
              setState(() {
                _aiDone = done;
                _aiTotal = total;
              });
            }
          },
          cancelled: () => _cancel,
        ),
      );
      setState(() {
        _candidates = result;
        _error = result.isEmpty
            ? tr('Aucune tâche ni aucun mémo trouvé.')
            : null;
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _aiRunning = false;
        });
      }
    }
  }

  /// Import direct depuis Microsoft To Do (compte Microsoft, lecture
  /// seule) : listes, échéances, étapes et notes repris tels quels.
  Future<void> _importTodo() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tokens = await authorizeInBrowser(
        OAuthProviders.microsoftTodo,
        openBrowser: (url) async {
          final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
          if (!ok) {
            throw StorageException(tr('Impossible d\'ouvrir le navigateur.'));
          }
        },
      );
      final result = await fetchMicrosoftTodo(FixedToken(tokens.accessToken));
      for (final c in result) {
        if (_skipDone && c.done) c.include = false;
      }
      setState(() {
        _candidates = result;
        _error = result.isEmpty
            ? tr('Aucune tâche trouvée dans Microsoft To Do.')
            : null;
      });
    } catch (e) {
      setState(() => _error = e is StorageException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text ?? '';
    if (t.isEmpty) return;
    _text.text = _text.text.isEmpty ? t : '${_text.text}\n$t';
    _analyze();
  }

  Future<void> _openPdf() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      dialogTitle: tr('Choisir un PDF'),
    );
    final path = picked.isEmpty ? null : picked.first.path;
    if (path == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await extractPdfText(path);
      if (text.trim().isEmpty) {
        setState(
          () => _error = tr(
            'Ce PDF ne contient pas de texte lisible (document scanné ?).',
          ),
        );
        return;
      }
      _text.text = text;
      _analyze();
    } catch (e) {
      setState(() => _error = tr('Lecture du PDF impossible : {e}', {'e': e}));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    final state = AppScope.read(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final n = await state.importCandidates(
      _candidates!,
      targetListId: _targetListId,
      createLists: _createLists,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(plural(n, '{n} élément ajouté', '{n} éléments ajoutés')),
      ),
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final candidates = _candidates;
    final selected = candidates?.where((c) => c.include).length ?? 0;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Importer'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _TodoCard(
                enabled: !_busy,
                onPressed: OAuthProviders.microsoftTodo.isConfigured
                    ? _importTodo
                    : _openPdf,
              ),
              const SizedBox(height: 20),
              Text(
                tr(
                  'Collez un texte (notes, e-mail, compte rendu…) ou ouvrez un PDF : l\'appli y repère les tâches et les mémos. Vous vérifiez la liste avant de l\'ajouter.',
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('import-text'),
                controller: _text,
                minLines: 5,
                maxLines: 12,
                decoration: InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: tr(
                    '- Envoyer le devis avant vendredi\n- Appeler le garage (urgent)',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.content_paste),
                    label: Text(tr('Coller')),
                    onPressed: _busy ? null : _paste,
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.picture_as_pdf_outlined),
                    label: Text(tr('Ouvrir un PDF')),
                    onPressed: _busy ? null : _openPdf,
                  ),
                  FilledButton.icon(
                    icon: const Icon(Icons.manage_search),
                    label: Text(tr('Analyser')),
                    onPressed: _busy ? null : _analyze,
                  ),
                  if (AiScope.of(context).hasModel)
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: Text(tr('Analyser avec l\'IA')),
                      onPressed: _busy ? null : _analyzeWithAi,
                    ),
                ],
              ),
              if (_busy && _aiRunning)
                _AiProgress(
                  done: _aiDone,
                  total: _aiTotal,
                  cancelling: _cancel,
                  onCancel: () => setState(() => _cancel = true),
                )
              else if (_busy)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!),
                ),
              if (candidates != null && candidates.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Divider(),
                ..._options(candidates),
                for (var i = 0; i < candidates.length; i++)
                  _CandidateTile(
                    candidate: candidates[i],
                    onChanged: () => setState(() {}),
                    onToggle: (v) => _toggleCandidate(candidates, i, v),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const ValueKey('import-confirm'),
                  onPressed: selected == 0 ? null : _import,
                  child: Text(
                    plural(
                      selected,
                      'Ajouter {n} élément',
                      'Ajouter {n} éléments',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _options(List<ImportCandidate> candidates) {
    final state = AppScope.of(context);
    final detected = {
      for (final c in candidates)
        if (c.listName != null) c.listName!,
    };
    final doneCount = candidates.where((c) => c.done).length;
    return [
      if (detected.isNotEmpty)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _createLists,
          title: Text(
            tr('Ranger dans les listes détectées : {v}', {
              'v': detected.join(', '),
            }),
          ),
          subtitle: Text(tr('Créées si elles n\'existent pas.')),
          onChanged: (v) => setState(() => _createLists = v ?? true),
        ),
      if (doneCount > 0)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _skipDone,
          title: Text(
            tr('Ignorer les tâches déjà terminées ({doneCount})', {
              'doneCount': doneCount,
            }),
          ),
          onChanged: (v) => setState(() {
            _skipDone = v ?? true;
            for (final c in candidates.where((c) => c.done)) {
              c.include = !_skipDone;
            }
          }),
        ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(
          detected.isEmpty || !_createLists
              ? tr('Ajouter dans la liste')
              : tr('Éléments sans liste détectée'),
        ),
        trailing: DropdownButton<String?>(
          value: state.listById(_targetListId)?.id,
          underline: const SizedBox.shrink(),
          items: [
            DropdownMenuItem(value: null, child: Text(tr('Aucune'))),
            for (final l in state.lists)
              DropdownMenuItem(value: l.id, child: Text(l.name)),
          ],
          onChanged: (v) => setState(() => _targetListId = v),
        ),
      ),
      const Divider(),
      CheckboxListTile(
        key: const ValueKey('import-all'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        tristate: true,
        value: candidates.every((c) => c.include)
            ? true
            : candidates.any((c) => c.include)
            ? null
            : false,
        title: Text(tr('Tout cocher')),
        subtitle: Text(tr('Maj+clic sur une case : coche toute une plage.')),
        onChanged: (_) => _setAll(!candidates.every((c) => c.include)),
      ),
    ];
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.onChanged,
    required this.onToggle,
  });

  final ImportCandidate candidate;
  final VoidCallback onChanged;
  final void Function(bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    final c = candidate;
    final meta = <String>[
      if (c.kind == ItemKind.task && c.done) tr('Terminée'),
      if (c.kind == ItemKind.task && c.dueDate != null)
        formatDue(c.dueDate!, DateTime.now()),
      if (c.kind == ItemKind.task && c.importance != Importance.none)
        tr('Importance {v}', {'v': c.importance.label.toLowerCase()}),
      if (c.kind == ItemKind.task && c.estimateMinutes != null)
        formatDuration(c.estimateMinutes!),
      if (c.listName != null) c.listName!,
      if (c.body.isNotEmpty) c.body.split('\n').first,
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Checkbox(
        value: c.include,
        onChanged: (v) => onToggle(v ?? false),
      ),
      title: Text(c.title),
      subtitle: meta.isEmpty ? null : Text(meta.join(' · ')),
      trailing: TextButton.icon(
        icon: Icon(
          c.kind == ItemKind.task ? Icons.check_box_outline_blank : Icons.notes,
        ),
        label: Text(c.kind.label),
        onPressed: () {
          c.kind = c.kind.other;
          onChanged();
        },
      ),
      onTap: () async {
        final controller = TextEditingController(text: c.title);
        final v = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Modifier le titre')),
            content: TextField(controller: controller, autofocus: true),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('Annuler')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, controller.text),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        controller.dispose();
        if (v != null && v.trim().isNotEmpty) {
          c.title = v.trim();
          onChanged();
        }
      },
    );
  }
}

/// Avancement de l'analyse par l'IA, avec un bouton pour l'arrêter.
class _AiProgress extends StatelessWidget {
  const _AiProgress({
    required this.done,
    required this.total,
    required this.cancelling,
    required this.onCancel,
  });

  final int done;
  final int total;
  final bool cancelling;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final label = cancelling
        ? tr('Arrêt après la partie en cours…')
        : total == 0
        ? tr('L\'IA lit le texte…')
        : tr('L\'IA lit le texte : partie {v} sur {total}', {
            'v': done + 1 > total ? total : done + 1,
            'total': total,
          });
    return Padding(
      key: const ValueKey('import-ai-progress'),
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              TextButton(
                onPressed: cancelling ? null : onCancel,
                child: Text(tr('Arrêter')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: total == 0 ? null : done / total),
        ],
      ),
    );
  }
}

/// Import direct depuis Microsoft To Do, au-dessus du texte collé.
class _TodoCard extends StatelessWidget {
  const _TodoCard({required this.enabled, required this.onPressed});

  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final configured = OAuthProviders.microsoftTodo.isConfigured;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        key: const ValueKey('import-todo'),
        leading: const Icon(Icons.checklist_rounded),
        title: Text(tr('Importer depuis Microsoft To Do')),
        subtitle: Text(
          configured
              ? tr(
                  'Connexion à votre compte Microsoft (lecture seule) : listes, échéances, étapes et notes sont repris.',
                )
              : tr(
                  'Dans To Do, ouvrez une liste, choisissez « Imprimer la liste » puis une imprimante PDF (« Microsoft Print to PDF » sur Windows), et ouvrez ce PDF ici. Une liste à la fois.',
                ),
        ),
        trailing: FilledButton.tonal(
          onPressed: enabled ? onPressed : null,
          child: Text(configured ? tr('Importer') : tr('Ouvrir le PDF')),
        ),
      ),
    );
  }
}
