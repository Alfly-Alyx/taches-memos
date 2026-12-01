import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ai_controller.dart';
import 'ai_scope.dart';

void openAiSettings(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const AiSettingsPage()));
}

/// Réglages de l'IA locale.
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key});

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends State<AiSettingsPage> {
  late AiMode _mode;
  late final TextEditingController _server;
  late final TextEditingController _model;
  late final TextEditingController _url;
  late final TextEditingController _threads;
  late bool _auto;
  bool _busy = false;
  String? _message;

  /// Le lancement de llama.cpp par l'appli n'est proposé que sur PC.
  static bool get _canManage =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    final c = AiScope.read(context).config;
    _mode = c.mode;
    _server = TextEditingController(text: c.serverPath);
    _model = TextEditingController(text: c.modelPath);
    _url = TextEditingController(text: c.serverUrl);
    _threads = TextEditingController(text: c.threads?.toString() ?? '');
    _auto = c.autoSuggest;
  }

  @override
  void dispose() {
    for (final c in [_server, _model, _url, _threads]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(TextEditingController target, List<String>? ext) async {
    final r = await FilePicker.pickFiles(
      type: ext == null ? FileType.any : FileType.custom,
      allowedExtensions: ext,
    );
    final path = r.isEmpty ? null : r.first.path;
    if (path != null) setState(() => target.text = path);
  }

  Future<void> _save() async {
    final ai = AiScope.read(context);
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await ai.configure(
        AiConfig(
          mode: _mode,
          serverPath: _server.text.trim(),
          modelPath: _model.text.trim(),
          serverUrl: _url.text.trim(),
          threads: int.tryParse(_threads.text.trim()),
          autoSuggest: _auto,
        ),
      );
      setState(
        () => _message = _mode == AiMode.none
            ? 'IA désactivée : les règles simples restent actives.'
            : 'Modèle prêt.',
      );
    } catch (e) {
      setState(() => _message = 'Échec : $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('IA locale')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                'L\'IA tourne sur vos appareils ; aucune donnée n\'est envoyée '
                'à un service en ligne. Sans modèle, l\'application utilise '
                'des règles simples (dates, importance, durée écrites dans le '
                'texte).',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Sans modèle sur cet appareil, les suggestions calculées par '
                'un PC qui partage le même espace de synchronisation '
                'apparaissent ici après la synchronisation.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<AiMode>(
                initialValue: _mode,
                decoration: const InputDecoration(
                  labelText: 'Moteur',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final m in AiMode.values)
                    if (m != AiMode.managed || _canManage)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                ],
                onChanged: (m) => setState(() => _mode = m!),
              ),
              const SizedBox(height: 16),
              if (_mode == AiMode.managed) ...[
                _pathField(
                  _server,
                  'Programme llama-server',
                  r'C:\llama.cpp\llama-server.exe',
                  null,
                ),
                const SizedBox(height: 12),
                _pathField(
                  _model,
                  'Modèle (fichier .gguf)',
                  r'C:\modeles\qwen2.5-3b-instruct-q4_k_m.gguf',
                  ['gguf'],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _threads,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Fils de calcul (vide : automatique)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'llama-server se télécharge depuis les « Releases » du '
                  'projet llama.cpp sur GitHub : archive Windows « cpu x64 ». '
                  'Modèle conseillé pour un portable sans carte graphique '
                  '(par exemple Latitude E5490) : Qwen2.5 3B Instruct, '
                  'fichier GGUF Q4_K_M (environ 2 Go, 2,5 Go de mémoire en '
                  'marche). Plus léger et plus rapide, moins précis : '
                  'Qwen2.5 1.5B Instruct Q4_K_M (environ 1 Go). Les modèles '
                  '7B sont trop lents sur ce type de processeur. '
                  'Fils de calcul : laisser vide (un par cœur physique).',
                  style: theme.textTheme.bodySmall,
                ),
              ],
              if (_mode == AiMode.server) ...[
                TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Adresse du serveur',
                    helperText:
                        'Cet appareil ou le réseau local uniquement, par '
                        'exemple http://192.168.1.20:8080 (le PC qui fait '
                        'tourner llama-server avec --host 0.0.0.0).',
                    helperMaxLines: 3,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_mode != AiMode.none)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _auto,
                  title: const Text('Suggestions automatiques'),
                  subtitle: const Text(
                    'Pour chaque nouvelle tâche : en charge, ou au premier '
                    'plan avec au moins 40 % de batterie. Le modèle est '
                    'déchargé de la mémoire quand il ne sert plus.',
                  ),
                  onChanged: (v) => setState(() => _auto = v),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(
                  _busy ? 'Démarrage du modèle…' : 'Enregistrer et tester',
                ),
                onPressed: _busy ? null : _save,
              ),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_message!),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pathField(
    TextEditingController c,
    String label,
    String hint,
    List<String>? ext,
  ) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: c,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      const SizedBox(width: 8),
      OutlinedButton(
        onPressed: () => _pick(c, ext),
        child: const Text('Parcourir'),
      ),
    ],
  );
}
