import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ai_controller.dart';
import '../ai/model_manager.dart';
import 'ai_scope.dart';
import 'theme.dart';

void openAiSettings(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()));
}

String formatBytes(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) {
    return '${(bytes / 1e9).toStringAsFixed(2).replaceAll('.', ',')} Go';
  }
  return '${(bytes / 1e6).round()} Mo';
}

String _seconds(Duration d) =>
    '${(d.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',')} s';

String _rate(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

/// Réglages de l'IA intégrée : modèle, mise en marche, test de vitesse.
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key});

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late final TextEditingController _threads;
  bool _testing = false;
  AiBenchmark? _bench;
  String? _message;

  @override
  void initState() {
    super.initState();
    final c = AiScope.read(context).config;
    _threads = TextEditingController(text: c.threads?.toString() ?? '');
  }

  @override
  void dispose() {
    _threads.dispose();
    super.dispose();
  }

  Future<void> _set(AiConfig c) async {
    final ai = AiScope.read(context);
    setState(() => _message = null);
    try {
      await ai.configure(c, check: false);
    } catch (e) {
      if (mounted) setState(() => _message = 'Échec : $e');
    }
  }

  Future<void> _pickModel() async {
    final r = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['gguf'],
    );
    final path = r.isEmpty ? null : r.first.path;
    if (path == null || !mounted) return;
    final ai = AiScope.read(context);
    await _set(ai.config.copyWith(modelPath: path));
  }

  Future<void> _test() async {
    final ai = AiScope.read(context);
    setState(() {
      _testing = true;
      _bench = null;
      _message = null;
    });
    try {
      final b = await ai.benchmark();
      if (mounted) setState(() => _bench = b);
    } catch (e) {
      if (mounted) setState(() => _message = 'Échec du test : $e');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.of(context);
    final models = ai.models;
    return Scaffold(
      appBar: AppBar(title: const Text('IA intégrée')),
      body: ListenableBuilder(
        listenable: Listenable.merge([ai, ?models]),
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'L\'IA fait partie de l\'application et tourne sur cet '
                  'appareil : aucune donnée n\'est envoyée en ligne, aucun '
                  'autre logiciel n\'est nécessaire. Seul le fichier du '
                  'modèle est téléchargé, une fois. Sans modèle, '
                  'l\'application utilise des règles simples, et les '
                  'suggestions calculées par un autre appareil arrivent par '
                  'la synchronisation.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                if (models != null) ModelCard(models: models),
                if (ai.config.modelPath.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _ManualModel(
                    path: ai.config.modelPath,
                    onReset: () => _set(ai.config.copyWith(modelPath: '')),
                  ),
                ],
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey('ai-enabled'),
                  contentPadding: EdgeInsets.zero,
                  value: ai.config.mode == AiMode.embedded,
                  title: const Text('IA activée'),
                  subtitle: Text(
                    ai.modelAvailable
                        ? 'Le modèle est chargé à la demande puis libéré '
                              'quand il ne sert plus.'
                        : 'Elle se mettra en marche quand le modèle sera '
                              'téléchargé.',
                  ),
                  onChanged: (v) => _set(
                    ai.config.copyWith(
                      mode: v ? AiMode.embedded : AiMode.none,
                      userDisabled: !v,
                    ),
                  ),
                ),
                if (ai.config.mode == AiMode.embedded)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ai.config.autoSuggest,
                    title: const Text('Priorisation automatique'),
                    subtitle: const Text(
                      'L\'IA remplit l\'échéance, l\'importance et la durée '
                      'laissées vides, ce qui classe la liste. En charge, ou '
                      'au premier plan avec au moins 40 % de batterie.',
                    ),
                    onChanged: (v) => _set(ai.config.copyWith(autoSuggest: v)),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _threads,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Fils de calcul (vide : automatique)',
                    helperText:
                        'Automatique : un par cœur physique du processeur.',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (v) => _set(
                    ai.config.copyWith(threads: () => int.tryParse(v.trim())),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.folder_open_outlined, size: 18),
                    label: const Text('Utiliser un autre fichier de modèle…'),
                    onPressed: _pickModel,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('ai-test'),
                  icon: _testing
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.speed_rounded),
                  label: Text(_testing ? 'Test en cours…' : 'Tester l\'IA'),
                  onPressed:
                      _testing ||
                          ai.config.mode != AiMode.embedded ||
                          !ai.modelAvailable
                      ? null
                      : _test,
                ),
                if (_bench != null) _BenchmarkView(_bench!),
                if (_message != null || ai.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _message ?? ai.lastError!,
                      style: TextStyle(color: Palette.of(context).danger),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// État du modèle et de son téléchargement.
class ModelCard extends StatelessWidget {
  const ModelCard({super.key, required this.models, this.compact = false});

  final ModelManager models;

  /// Version courte, affichée en haut de la liste pendant le premier
  /// téléchargement.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final m = models;
    final size = formatBytes(m.expectedBytes);
    final (String title, String detail) = switch (m.status) {
      ModelStatus.ready => ('Modèle prêt', '${m.spec.label} · $size'),
      ModelStatus.downloading => (
        'Préparation de l\'IA',
        'Téléchargement du modèle : ${formatBytes(m.received)} sur $size '
            '(${(m.progress * 100).floor()} %)',
      ),
      ModelStatus.verifying => (
        'Préparation de l\'IA',
        'Vérification du fichier ($size)',
      ),
      ModelStatus.paused => (
        'Téléchargement du modèle en pause',
        '${formatBytes(m.received)} sur $size · '
            '${(m.progress * 100).floor()} %',
      ),
      ModelStatus.absent => (
        'Modèle d\'IA non téléchargé',
        '${m.spec.label} · $size',
      ),
      ModelStatus.failed => ('Téléchargement impossible', size),
    };
    final showBar =
        m.status == ModelStatus.downloading ||
        m.status == ModelStatus.verifying ||
        m.status == ModelStatus.paused;
    final action = switch (m.status) {
      ModelStatus.downloading => TextButton(
        onPressed: m.pause,
        child: const Text('Pause'),
      ),
      ModelStatus.paused || ModelStatus.failed => TextButton(
        onPressed: m.download,
        child: const Text('Reprendre'),
      ),
      ModelStatus.absent => TextButton(
        onPressed: m.download,
        child: const Text('Télécharger'),
      ),
      ModelStatus.ready when !compact => TextButton(
        style: TextButton.styleFrom(foregroundColor: p.danger),
        onPressed: () => _confirmDelete(context),
        child: const Text('Supprimer'),
      ),
      _ => null,
    };
    return Container(
      key: const ValueKey('model-card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: m.isReady ? p.card : p.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                m.isReady
                    ? Icons.check_circle_rounded
                    : Icons.auto_awesome_outlined,
                size: 18,
                color: p.accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    Text(
                      detail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
              ?action,
            ],
          ),
          if (showBar) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: m.status == ModelStatus.verifying ? null : m.progress,
                  minHeight: 6,
                  backgroundColor: p.line,
                  color: p.accent,
                ),
              ),
            ),
          ],
          if (m.error != null) ...[
            const SizedBox(height: 8),
            Text(
              m.error!,
              style: theme.textTheme.bodySmall?.copyWith(color: p.danger),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer le modèle ?'),
        content: Text(
          'Libère ${formatBytes(models.expectedBytes)}. L\'IA ne fonctionnera '
          'plus sur cet appareil jusqu\'au prochain téléchargement.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok == true) await models.delete();
  }
}

class _ManualModel extends StatelessWidget {
  const _ManualModel({required this.path, required this.onReset});

  final String path;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            'Fichier utilisé à la place : $path',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: p.muted),
          ),
        ),
        TextButton(onPressed: onReset, child: const Text('Revenir au modèle')),
      ],
    );
  }
}

class _BenchmarkView extends StatelessWidget {
  const _BenchmarkView(this.b);

  final AiBenchmark b;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final s = b.stats;
    final rows = <(String, String)>[
      (
        'Chargement du modèle',
        b.loadTime == Duration.zero ? 'déjà en mémoire' : _seconds(b.loadTime),
      ),
      ('Réponse complète', _seconds(b.answerTime)),
      if (s != null) ...[
        (
          'Vitesse d\'écriture',
          '${_rate(s.tokensPerSecond)} jetons/s '
              '(≈ ${_rate(s.tokensPerSecond * 0.75)} mots/s)',
        ),
        (
          'Lecture de la demande',
          '${s.promptTokens} jetons en ${_seconds(Duration(milliseconds: s.promptMs))} '
              '(${_rate(s.promptTokensPerSecond)} jetons/s)',
        ),
        ('Jetons écrits', '${s.generatedTokens}'),
      ],
      ('Mémoire de l\'application', formatBytes(b.memoryBytes)),
      ('Fils de calcul', '${b.threads}'),
      if (b.llamaVersion != null) ('Moteur', 'llama.cpp ${b.llamaVersion}'),
    ];
    return Container(
      key: const ValueKey('ai-bench'),
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 190,
                    child: Text(
                      k,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: p.muted,
                      ),
                    ),
                  ),
                  Expanded(child: Text(v, style: theme.textTheme.bodySmall)),
                ],
              ),
            ),
          if (b.answer.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Réponse du modèle : ${b.answer}',
              style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
            ),
          ],
        ],
      ),
    );
  }
}
