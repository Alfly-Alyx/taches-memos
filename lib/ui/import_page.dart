import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../import/file_import.dart';
import '../import/shared_import.dart';
import '../import/text_import.dart';
import '../import/todo_graph.dart';
import '../storage/oauth.dart';
import '../storage/storage_backend.dart' show StorageException;

import 'package:url_launcher/url_launcher.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import 'app_scope.dart';
import 'format.dart';

void openImportPage(BuildContext context, {SharedContent? shared}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'importer'),
      builder: (_) => ImportPage(shared: shared),
    ),
  );
}

/// Écran « Importer » : texte collé (notes, Microsoft To Do) ou PDF, analysé
/// sur l'appareil, puis aperçu modifiable avant l'ajout.
class ImportPage extends StatefulWidget {
  const ImportPage({super.key, this.shared});

  /// Texte et fichiers partagés depuis une autre appli : lus à l'ouverture.
  final SharedContent? shared;

  @override
  State<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<ImportPage> {
  final _text = TextEditingController();
  List<ImportCandidate>? _candidates;

  /// Éléments lus directement dans des fichiers (tableau, calendrier),
  /// ajoutés à ceux de l'analyse du texte.
  final List<ImportCandidate> _fileCandidates = [];

  /// Fichiers ouverts (affichés sous les boutons).
  final List<String> _fileNames = [];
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
    final shared = widget.shared;
    if (shared != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final text = shared.text?.trim() ?? '';
        if (text.isNotEmpty) _text.text = text;
        if (shared.files.isNotEmpty) {
          await _readFiles(shared.files);
        } else if (mounted) {
          _analyze();
        }
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _analyze() {
    _show([...parseImportText(_text.text, DateTime.now()), ..._fileCandidates]);
  }

  /// Affiche l'aperçu : tâches terminées et doublons décochés.
  void _show(List<ImportCandidate> result, {String? emptyMessage}) {
    for (final c in result) {
      if (_skipDone && c.done) c.include = false;
    }
    markDuplicates(result, AppScope.read(context).importTitleKeys);
    setState(() {
      _candidates = result;
      _error = result.isEmpty
          ? emptyMessage ?? tr('Aucune tâche ni aucun mémo trouvé.')
          : null;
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
      if (!mounted) return;
      _show([...result, ..._fileCandidates]);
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
        OAuthProviders.microsoftTodoImport,
        openBrowser: (url) async {
          final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
          if (!ok) {
            throw StorageException(tr('Impossible d\'ouvrir le navigateur.'));
          }
        },
      );
      final result = await fetchMicrosoftTodo(FixedToken(tokens.accessToken));
      if (!mounted) return;
      _show(
        result,
        emptyMessage: tr('Aucune tâche trouvée dans Microsoft To Do.'),
      );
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

  /// Ouvre un ou plusieurs fichiers (PDF, texte, Word, LibreOffice, page
  /// web, tableau CSV, calendrier) : leur texte rejoint la zone de texte,
  /// les éléments des tableaux et calendriers vont directement à l'aperçu.
  Future<void> _openFiles() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: importExtensions,
      dialogTitle: tr('Choisir des fichiers'),
    );
    final paths = [
      for (final f in picked)
        if (f.path != null) f.path!,
    ];
    if (paths.isEmpty) return;
    await _readFiles(paths);
  }

  Future<void> _readFiles(List<String> paths) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final errors = <String>[];
    try {
      for (final path in paths) {
        final name = path.split(RegExp(r'[/\\]')).last;
        try {
          final content = await readImportFile(path, DateTime.now());
          final text = content.text?.trim() ?? '';
          final found = content.candidates ?? const <ImportCandidate>[];
          if (text.isEmpty && found.isEmpty) {
            errors.add(
              name.toLowerCase().endsWith('.pdf')
                  ? tr('{v} : pas de texte lisible (document scanné ?).', {
                      'v': name,
                    })
                  : tr('{v} : rien à importer.', {'v': name}),
            );
            continue;
          }
          if (text.isNotEmpty) {
            _text.text = _text.text.trim().isEmpty
                ? text
                : '${_text.text.trimRight()}\n\n$text';
          }
          _fileCandidates.addAll(found);
          _fileNames.add(name);
        } catch (e) {
          errors.add(
            tr('{v} : lecture impossible ({e}).', {'v': name, 'e': e}),
          );
        }
      }
      if (!mounted) return;
      _analyze();
      if (errors.isNotEmpty) setState(() => _error = errors.join('\n'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clear() {
    setState(() {
      _text.clear();
      _fileCandidates.clear();
      _fileNames.clear();
      _candidates = null;
      _error = null;
    });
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
            // Marge du bas : le bouton « Ajouter » reste au-dessus de la
            // barre de navigation d'Android.
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              16 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            children: [
              _TodoCard(
                enabled: !_busy,
                onPressed: OAuthProviders.microsoftTodo.isConfigured
                    ? _importTodo
                    : _openFiles,
              ),
              const SizedBox(height: 20),
              Text(
                tr(
                  'Collez un texte (notes, e-mail, liste copiée depuis To Do…) ou ouvrez des fichiers (PDF, Word, LibreOffice, texte, page web, tableau CSV, calendrier) : l\'appli y repère les tâches et les mémos. Vous vérifiez la liste avant de l\'ajouter. Les exports de Todoist, TickTick, Asana, Google Tasks, Trello, Tasks.org et Vikunja sont reconnus.',
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('import-text'),
                controller: _text,
                onChanged: (_) => setState(() {}),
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
                    key: const ValueKey('import-files'),
                    icon: const Icon(Icons.file_open_outlined),
                    label: Text(tr('Ouvrir des fichiers')),
                    onPressed: _busy ? null : _openFiles,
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
                  if (_text.text.isNotEmpty || _fileNames.isNotEmpty)
                    TextButton.icon(
                      icon: const Icon(Icons.clear),
                      label: Text(tr('Effacer')),
                      onPressed: _busy ? null : _clear,
                    ),
                ],
              ),
              if (_fileNames.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr('Fichiers ouverts : {v}', {'v': _fileNames.join(', ')}),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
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
    final dupCount = candidates.where((c) => c.duplicate).length;
    final tasks = candidates.where((c) => c.kind == ItemKind.task).length;
    final memos = candidates.length - tasks;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(
          '${plural(tasks, '{n} tâche trouvée', '{n} tâches trouvées')} · '
          '${plural(memos, '{n} mémo', '{n} mémos')}',
          key: const ValueKey('import-summary'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      if (dupCount > 0)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: candidates.where((c) => c.duplicate).every((c) => !c.include),
          title: Text(
            plural(
              dupCount,
              'Ignorer {n} élément déjà présent',
              'Ignorer {n} éléments déjà présents',
            ),
          ),
          subtitle: Text(tr('Même titre qu\'un élément de l\'appli.')),
          onChanged: (v) => setState(() {
            for (final c in candidates.where((c) => c.duplicate)) {
              c.include = !(v ?? true);
            }
          }),
        ),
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
        // Astuce clavier : seulement sur ordinateur.
        subtitle: Platform.isAndroid || Platform.isIOS
            ? null
            : Text(tr('Maj+clic sur une case : coche toute une plage.')),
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
      if (c.duplicate) tr('Déjà dans l\'appli'),
      if (c.listName != null) c.listName!,
      if (c.kind == ItemKind.task && c.steps.isNotEmpty)
        plural(c.steps.length, '{n} étape', '{n} étapes'),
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
        final changed = await showDialog<bool>(
          context: context,
          builder: (_) => _CandidateEditor(candidate: c),
        );
        if (changed == true) onChanged();
      },
    );
  }
}

/// Modification complète d'un élément avant l'ajout : titre, type,
/// échéance, importance, liste, note.
class _CandidateEditor extends StatefulWidget {
  const _CandidateEditor({required this.candidate});

  final ImportCandidate candidate;

  @override
  State<_CandidateEditor> createState() => _CandidateEditorState();
}

class _CandidateEditorState extends State<_CandidateEditor> {
  late final _title = TextEditingController(text: widget.candidate.title);
  late final _list = TextEditingController(
    text: widget.candidate.listName ?? '',
  );
  late final _body = TextEditingController(text: widget.candidate.body);
  late ItemKind _kind = widget.candidate.kind;
  late String? _due = widget.candidate.dueDate;
  late Importance _importance = widget.candidate.importance;

  @override
  void dispose() {
    _title.dispose();
    _list.dispose();
    _body.dispose();
    super.dispose();
  }

  void _save() {
    final c = widget.candidate;
    if (_title.text.trim().isNotEmpty) c.title = _title.text.trim();
    c
      ..kind = _kind
      ..dueDate = _due
      ..importance = _importance
      ..listName = _list.text.trim().isEmpty ? null : _list.text.trim()
      ..body = _body.text.trim();
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final isTask = _kind == ItemKind.task;
    return AlertDialog(
      title: Text(tr('Modifier avant l\'ajout')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('import-edit-title'),
                controller: _title,
                autofocus: true,
                decoration: InputDecoration(labelText: tr('Titre')),
              ),
              const SizedBox(height: 12),
              SegmentedButton<ItemKind>(
                segments: [
                  for (final k in ItemKind.values)
                    ButtonSegment(value: k, label: Text(k.label)),
                ],
                selected: {_kind},
                onSelectionChanged: (v) => setState(() => _kind = v.first),
              ),
              if (isTask) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_outlined),
                        label: Text(
                          _due == null
                              ? tr('Ajouter une échéance')
                              : formatDue(_due!, today),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _due == null
                                ? today
                                : DateTime.parse(_due!),
                            firstDate: DateTime(today.year - 5),
                            lastDate: DateTime(today.year + 10),
                          );
                          if (picked != null) {
                            setState(() => _due = toIsoDate(picked));
                          }
                        },
                      ),
                    ),
                    if (_due != null)
                      IconButton(
                        tooltip: tr('Retirer l\'échéance'),
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _due = null),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<Importance>(
                  initialValue: _importance,
                  decoration: InputDecoration(labelText: tr('Importance')),
                  items: [
                    for (final i in Importance.values)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          i == Importance.none ? tr('Aucune') : i.label,
                        ),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => _importance = v ?? Importance.none),
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: _list,
                decoration: InputDecoration(
                  labelText: tr('Liste'),
                  helperText: tr('Créée si elle n\'existe pas.'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _body,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(labelText: tr('Note')),
              ),
              if (isTask && widget.candidate.steps.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  tr('Étapes'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final s in widget.candidate.steps)
                  Text('${s.done ? '☑' : '☐'} ${s.title}'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          key: const ValueKey('import-edit-save'),
          onPressed: _save,
          child: const Text('OK'),
        ),
      ],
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
                  'Dans To Do, ouvrez une liste, choisissez « Imprimer la liste » (étapes et notes comprises) puis une imprimante PDF (« Microsoft Print to PDF » sur Windows), et ouvrez ce PDF ici ; plusieurs listes à la fois si vous voulez. Vous pouvez aussi copier la liste dans To Do (Ctrl+A, Ctrl+C) et la coller ci-dessous.',
                ),
        ),
        trailing: FilledButton.tonal(
          onPressed: enabled ? onPressed : null,
          child: Text(configured ? tr('Importer') : tr('Ouvrir les PDF')),
        ),
      ),
    );
  }
}
