import 'package:file_picker/file_picker.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ai_controller.dart';
import '../ai/model_manager.dart';
import '../store/play_store.dart';
import 'ai_scope.dart';
import 'theme.dart';

void openAiSettings(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'ia_integree'),
      builder: (_) => const AiSettingsPage(),
    ),
  );
}

String formatBytes(int bytes) {
  if (bytes >= 1000 * 1000 * 1000) {
    final n = (bytes / 1e9).toStringAsFixed(2);
    return AppLanguage.isEnglish ? '$n GB' : '${n.replaceAll('.', ',')} Go';
  }
  return '${(bytes / 1e6).round()} ${AppLanguage.isEnglish ? 'MB' : 'Mo'}';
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
      if (mounted) setState(() => _message = tr('Échec : {e}', {'e': e}));
    }
  }

  /// L'accès à internet n'est ouvert qu'après l'avertissement.
  Future<void> _setWeb(bool v) async {
    final ai = AiScope.read(context);
    if (v) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Autoriser l\'accès à internet ?')),
          content: SingleChildScrollView(
            child: Text(
              tr(
                'Pour chaque tâche analysée, l\'IA pourra chercher le sujet sur Wikipédia.\n\n• Données exposées : jusqu\'à 4 mots du titre et votre adresse IP sont envoyés à Wikipédia. La note, les nombres, les adresses et les titres qui parlent d\'une personne (appeler, écrire à, voir…) ne sont pas envoyés. Un nom propre écrit sans majuscule peut l\'être.\n\n• Consommation : une requête par tâche, en Wi-Fi comme en données mobiles.\n\nL\'IA continue de tourner sur cet appareil. Ce réglage ne vaut que pour cet appareil et se coupe à tout moment.',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Annuler')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Autoriser')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _set(ai.config.copyWith(web: v));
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
      if (mounted) {
        setState(() => _message = tr('Échec du test : {e}', {'e': e}));
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.of(context);
    final models = ai.models;
    return Scaffold(
      appBar: AppBar(title: Text(tr('IA intégrée'))),
      body: ListenableBuilder(
        listenable: Listenable.merge([ai, ?models]),
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  tr(
                    'L\'IA fait partie de l\'application et tourne sur cet appareil : aucune donnée n\'est envoyée en ligne sans votre accord, aucun autre logiciel n\'est nécessaire. Seul le fichier du modèle est téléchargé, une fois. Sans modèle, l\'application utilise des règles simples, et les suggestions calculées par un autre appareil arrivent par la synchronisation.',
                  ),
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
                  title: Text(tr('IA activée')),
                  subtitle: Text(
                    ai.modelAvailable
                        ? tr(
                            'Le modèle est chargé à la demande puis libéré quand il ne sert plus.',
                          )
                        : tr(
                            'Elle se mettra en marche quand le modèle sera téléchargé.',
                          ),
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
                    title: Text(tr('Priorisation automatique')),
                    subtitle: Text(
                      tr(
                        'L\'IA remplit l\'échéance, l\'importance et la durée laissées vides, ce qui classe la liste. En charge, ou sur batterie à partir de 20 %, même écran verrouillé.',
                      ),
                    ),
                    onChanged: (v) => _set(ai.config.copyWith(autoSuggest: v)),
                  ),
                if (ai.config.mode == AiMode.embedded)
                  SwitchListTile(
                    key: const ValueKey('ai-web'),
                    contentPadding: EdgeInsets.zero,
                    value: ai.config.web,
                    title: Text(tr('Autoriser l\'IA à chercher sur internet')),
                    subtitle: Text(
                      tr(
                        'Désactivé par défaut. Consomme des données et envoie des mots de vos tâches à Wikipédia.',
                      ),
                    ),
                    onChanged: _setWeb,
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _threads,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: tr('Fils de calcul (vide : automatique)'),
                    helperText: tr(
                      'Automatique : un par cœur physique du processeur.',
                    ),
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
                    label: Text(tr('Utiliser un autre fichier de modèle…')),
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
                  label: Text(
                    _testing ? tr('Test en cours…') : tr('Tester l\'IA'),
                  ),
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
      ModelStatus.ready => (tr('Modèle prêt'), '${m.spec.label} · $size'),
      ModelStatus.downloading => (
        tr('Préparation de l\'IA'),
        tr('Téléchargement du modèle : {v} sur {size} ({v2} %)', {
          'v': formatBytes(m.received),
          'size': size,
          'v2': (m.progress * 100).floor(),
        }),
      ),
      ModelStatus.verifying => (
        tr('Préparation de l\'IA'),
        tr('Vérification du fichier ({size})', {'size': size}),
      ),
      ModelStatus.paused => (
        tr('Téléchargement du modèle en pause'),
        tr('{received} sur {size} · {pct} %', {
          'received': formatBytes(m.received),
          'size': size,
          'pct': (m.progress * 100).floor(),
        }),
      ),
      ModelStatus.absent => (
        tr('Modèle d\'IA non téléchargé'),
        playStore
            ? '${m.spec.label} · $size · ${tr('Wi-Fi conseillé')}'
            : '${m.spec.label} · $size · ${tr('téléchargé seul en Wi-Fi')}',
      ),
      ModelStatus.failed => (tr('Téléchargement impossible'), size),
      ModelStatus.unsupported => (
        tr('IA indisponible sur cet appareil'),
        m.spec.label,
      ),
    };
    final showBar =
        m.status == ModelStatus.downloading ||
        m.status == ModelStatus.verifying ||
        m.status == ModelStatus.paused;
    final action = switch (m.status) {
      ModelStatus.downloading => TextButton(
        onPressed: m.pause,
        child: Text(tr('Pause')),
      ),
      ModelStatus.paused || ModelStatus.failed => TextButton(
        onPressed: m.download,
        child: Text(tr('Reprendre')),
      ),
      ModelStatus.absent => TextButton(
        onPressed: m.download,
        child: Text(tr('Télécharger')),
      ),
      ModelStatus.ready when !compact => TextButton(
        style: TextButton.styleFrom(foregroundColor: p.danger),
        onPressed: () => _confirmDelete(context),
        child: Text(tr('Supprimer')),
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
        title: Text(tr('Supprimer le modèle ?')),
        content: Text(
          tr(
            'Libère {v}. L\'IA ne fonctionnera plus sur cet appareil jusqu\'au prochain téléchargement.',
            {'v': formatBytes(models.expectedBytes)},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Supprimer')),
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
            tr('Fichier utilisé à la place : {path}', {'path': path}),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: p.muted),
          ),
        ),
        TextButton(onPressed: onReset, child: Text(tr('Revenir au modèle'))),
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
        tr('Chargement du modèle'),
        b.loadTime == Duration.zero
            ? tr('déjà en mémoire')
            : _seconds(b.loadTime),
      ),
      (tr('Réponse complète'), _seconds(b.answerTime)),
      if (s != null) ...[
        (
          tr('Vitesse d\'écriture'),
          tr('{rate} jetons/s (≈ {words} mots/s)', {
            'rate': _rate(s.tokensPerSecond),
            'words': _rate(s.tokensPerSecond * 0.75),
          }),
        ),
        (
          tr('Lecture de la demande'),
          tr('{promptTokens} jetons en {v} ({v2} jetons/s)', {
            'promptTokens': s.promptTokens,
            'v': _seconds(Duration(milliseconds: s.promptMs)),
            'v2': _rate(s.promptTokensPerSecond),
          }),
        ),
        (tr('Jetons écrits'), '${s.generatedTokens}'),
      ],
      (tr('Mémoire de l\'application'), formatBytes(b.memoryBytes)),
      (tr('Fils de calcul'), '${b.threads}'),
      if (b.llamaVersion != null) (tr('Moteur'), 'llama.cpp ${b.llamaVersion}'),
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
              tr('Réponse du modèle : {answer}', {'answer': b.answer}),
              style: theme.textTheme.bodySmall?.copyWith(color: p.muted),
            ),
          ],
        ],
      ),
    );
  }
}
