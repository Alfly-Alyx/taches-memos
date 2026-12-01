import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/account.dart';
import '../sync/sync_controller.dart';
import 'sync_scope.dart';
import 'sync_status.dart';

/// Écran « Compte et synchronisation ».
///
/// Un compte n'a pas de nom d'utilisateur : c'est une connexion à un espace
/// de stockage plus une phrase secrète qui chiffre les données.
class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = SyncScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Compte et synchronisation')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: c.config == null
              ? const _ConnectForm()
              : _ConnectedView(controller: c),
        ),
      ),
    );
  }
}

class _ConnectedView extends StatelessWidget {
  const _ConnectedView({required this.controller});

  final SyncController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final config = c.config!;
    final theme = Theme.of(context);
    final report = c.lastReport;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(syncStatusIcon(c)),
          title: Text(syncStatusText(c)),
          subtitle: c.lastSync == null
              ? null
              : Text(
                  'Dernière réussite : '
                  '${DateFormat('d MMM y, HH:mm', 'fr_FR').format(c.lastSync!)}',
                ),
        ),
        if (c.lastError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              c.lastError!,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        if (report != null)
          Text(
            'Dernière synchronisation : ${report.sent} envoyé(s), '
            '${report.received} reçu(s).',
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.sync),
          label: const Text('Synchroniser maintenant'),
          onPressed: c.status == SyncStatus.syncing ? null : c.syncNow,
        ),
        const SizedBox(height: 24),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.storage_outlined),
          title: const Text('Stockage'),
          subtitle: Text(config.summary),
        ),
        if (config.hostKeyFingerprint != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.fingerprint),
            title: const Text('Empreinte du serveur (SHA-256)'),
            subtitle: SelectableText(config.hostKeyFingerprint!),
          ),
        if (config.spaceId != null)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tag),
            title: const Text('Identifiant de l\'espace'),
            subtitle: SelectableText(config.spaceId!),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.devices_outlined),
          title: const Text('Identifiant de cet appareil'),
          subtitle: SelectableText(c.state.deviceId),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          label: const Text('Déconnecter cet appareil'),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Déconnecter cet appareil ?'),
                content: const Text(
                  'Les tâches et mémos restent sur cet appareil et sur le '
                  'serveur. La synchronisation s\'arrête, et les mots de '
                  'passe enregistrés sont effacés de cet appareil.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Annuler'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Déconnecter'),
                  ),
                ],
              ),
            );
            if (ok == true) await c.disconnect();
          },
        ),
      ],
    );
  }
}

class _ConnectForm extends StatefulWidget {
  const _ConnectForm();

  @override
  State<_ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<_ConnectForm> {
  final _form = GlobalKey<FormState>();
  ConnectorType _type = ConnectorType.sftp;
  SftpAuth _auth = SftpAuth.password;
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _privateKey = TextEditingController();
  final _keyPassphrase = TextEditingController();
  final _remoteDir = TextEditingController(text: 'taches-memos');
  final _localDir = TextEditingController();
  final _phrase = TextEditingController();
  final _phrase2 = TextEditingController();
  bool _busy = false;
  bool _showSecrets = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [
      _host,
      _port,
      _user,
      _password,
      _privateKey,
      _keyPassphrase,
      _remoteDir,
      _localDir,
      _phrase,
      _phrase2,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Champ obligatoire' : null;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final controller = SyncScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await controller.connect(
        AccountConfig(
          type: _type,
          host: _host.text.trim(),
          port: int.parse(_port.text.trim()),
          username: _user.text.trim(),
          auth: _auth,
          remoteDir: _remoteDir.text.trim(),
          localDir: _localDir.text.trim(),
        ),
        AccountSecrets(
          password: _auth == SftpAuth.password ? _password.text : null,
          privateKey: _auth == SftpAuth.privateKey ? _privateKey.text : null,
          keyPassphrase:
              _auth == SftpAuth.privateKey && _keyPassphrase.text.isNotEmpty
              ? _keyPassphrase.text
              : null,
        ),
        _phrase.text,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            created
                ? 'Espace créé. Les données de cet appareil y sont envoyées.'
                : 'Espace rejoint. Les données sont en cours de fusion.',
          ),
        ),
      );
    } catch (e) {
      setState(
        () =>
            _error = e.toString().replaceFirst(RegExp(r'^\w+Exception: '), ''),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isSftp = _type == ConnectorType.sftp;
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Les tâches et mémos sont chiffrés sur cet appareil avant '
            'l\'envoi. Le serveur ne stocke que des fichiers illisibles. '
            'Utilisez les mêmes réglages et la même phrase secrète sur '
            'chaque appareil.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ConnectorType>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: 'Stockage',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final t in ConnectorType.values)
                DropdownMenuItem(
                  value: t,
                  enabled: t.available,
                  child: Text(
                    t.available
                        ? t.label
                        : '${t.label} (à venir${t.experimental ? ', test' : ''})',
                  ),
                ),
            ],
            onChanged: (t) => setState(() => _type = t!),
          ),
          const SizedBox(height: 16),
          if (isSftp) ..._sftpFields() else ..._localFields(),
          const SizedBox(height: 24),
          Text('Phrase secrète', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Elle chiffre les données et n\'est jamais envoyée. Sans elle, '
            'les données du serveur sont irrécupérables : notez-la.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: const ValueKey('phrase'),
            controller: _phrase,
            obscureText: !_showSecrets,
            decoration: const InputDecoration(
              labelText: 'Phrase secrète (8 caractères minimum)',
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                (v == null || v.length < 8) ? 'Au moins 8 caractères' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const ValueKey('phrase2'),
            controller: _phrase2,
            obscureText: !_showSecrets,
            decoration: const InputDecoration(
              labelText: 'Confirmer la phrase secrète',
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                v != _phrase.text ? 'Les deux phrases diffèrent' : null,
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _showSecrets,
            title: const Text('Afficher les mots de passe'),
            onChanged: (v) => setState(() => _showSecrets = v ?? false),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      key: const ValueKey('connect-error'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.link),
            label: Text(_busy ? 'Connexion…' : 'Connecter'),
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }

  List<Widget> _sftpFields() => [
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: TextFormField(
            key: const ValueKey('host'),
            controller: _host,
            decoration: const InputDecoration(
              labelText: 'Serveur',
              hintText: 'ftp.cluster0XX.hosting.ovh.net',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.url,
            validator: _required,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            controller: _port,
            decoration: const InputDecoration(
              labelText: 'Port',
              border: OutlineInputBorder(),
            ),
            keyboardType: TextInputType.number,
            validator: (v) {
              final p = int.tryParse(v ?? '');
              return (p == null || p < 1 || p > 65535) ? 'Invalide' : null;
            },
          ),
        ),
      ],
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('user'),
      controller: _user,
      decoration: const InputDecoration(
        labelText: 'Utilisateur',
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    SegmentedButton<SftpAuth>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: SftpAuth.password, label: Text('Mot de passe')),
        ButtonSegment(value: SftpAuth.privateKey, label: Text('Clé privée')),
      ],
      selected: {_auth},
      onSelectionChanged: (s) => setState(() => _auth = s.first),
    ),
    const SizedBox(height: 12),
    if (_auth == SftpAuth.password)
      TextFormField(
        key: const ValueKey('password'),
        controller: _password,
        obscureText: !_showSecrets,
        decoration: const InputDecoration(
          labelText: 'Mot de passe SFTP',
          border: OutlineInputBorder(),
        ),
        validator: _required,
      )
    else ...[
      TextFormField(
        controller: _privateKey,
        minLines: 3,
        maxLines: 6,
        decoration: const InputDecoration(
          labelText: 'Clé privée (format OpenSSH)',
          hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
          border: OutlineInputBorder(),
        ),
        validator: _required,
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _keyPassphrase,
        obscureText: !_showSecrets,
        decoration: const InputDecoration(
          labelText: 'Mot de passe de la clé (facultatif)',
          border: OutlineInputBorder(),
        ),
      ),
    ],
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('remoteDir'),
      controller: _remoteDir,
      decoration: const InputDecoration(
        labelText: 'Dossier sur le serveur',
        helperText:
            'Hors du dossier public « www », pour qu\'il ne soit pas '
            'accessible depuis Internet.',
        helperMaxLines: 2,
        border: OutlineInputBorder(),
      ),
      validator: (v) {
        final t = v?.trim() ?? '';
        if (t.isEmpty) return 'Champ obligatoire';
        final first = t.replaceFirst(RegExp(r'^/+'), '').split('/').first;
        if (first == 'www' || first == 'public_html') {
          return 'Ce dossier est public : choisissez-en un autre';
        }
        return null;
      },
    ),
  ];

  List<Widget> _localFields() => [
    TextFormField(
      key: const ValueKey('localDir'),
      controller: _localDir,
      decoration: const InputDecoration(
        labelText: 'Chemin du dossier',
        hintText: r'C:\Users\…\OneDrive\taches-memos',
        helperText:
            'Un dossier déjà synchronisé par un autre logiciel (OneDrive, '
            'Nextcloud…), ou un dossier de test.',
        helperMaxLines: 2,
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
  ];
}
