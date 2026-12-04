import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../storage/oauth.dart';
import '../storage/storage_backend.dart';
import '../storage/subfolder_backend.dart';
import '../sync/account.dart';
import '../sync/sync_controller.dart';
import 'sync_scope.dart';
import 'sync_status.dart';

/// Écran « Compte et synchronisation ».
///
/// Un compte est un pseudo plus une connexion à un espace de stockage. Les
/// données sont chiffrées automatiquement : la clé est verrouillée par
/// l'accès au serveur, rien d'autre n'est à saisir.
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
        if (config.type == ConnectorType.sftp ||
            config.type == ConnectorType.nextcloud) ...[
          OutlinedButton.icon(
            key: const ValueKey('change-password'),
            icon: const Icon(Icons.key_outlined),
            label: Text(
              config.type == ConnectorType.sftp &&
                      config.auth == SftpAuth.privateKey
                  ? 'Modifier la clé privée'
                  : 'Modifier le mot de passe',
            ),
            onPressed: c.status == SyncStatus.syncing
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (_) => _ChangeSecretDialog(controller: c),
                  ),
          ),
          const SizedBox(height: 8),
        ],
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
  final _serverUrl = TextEditingController();
  final _pseudo = TextEditingController();
  bool _busy = false;
  bool _showSecrets = false;
  String? _error;

  /// Jeton durable obtenu après « Se connecter » (Google Drive, OneDrive).
  String? _refreshToken;
  ConnectorType? _tokenFor;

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
      _serverUrl,
      _pseudo,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Champ obligatoire' : null;

  Future<void> _signIn() async {
    final provider = _type == ConnectorType.oneDrive
        ? OAuthProviders.oneDrive
        : OAuthProviders.googleDrive;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tokens = await authorizeInBrowser(
        provider,
        openBrowser: (url) async {
          final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
          if (!ok) {
            throw StorageException('Impossible d\'ouvrir le navigateur.');
          }
        },
      );
      setState(() {
        _refreshToken = tokens.refreshToken;
        _tokenFor = _type;
      });
    } catch (e) {
      setState(() => _error = e is StorageException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _signedIn => _refreshToken != null && _tokenFor == _type;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_type.usesOAuth && !_signedIn) {
      setState(
        () => _error = 'Connectez d\'abord le compte (« Se connecter »).',
      );
      return;
    }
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
          serverUrl: _serverUrl.text.trim(),
          pseudo: _pseudo.text.trim(),
        ),
        switch (_type) {
          ConnectorType.sftp => AccountSecrets(
            password: _auth == SftpAuth.password ? _password.text : null,
            privateKey: _auth == SftpAuth.privateKey ? _privateKey.text : null,
            keyPassphrase:
                _auth == SftpAuth.privateKey && _keyPassphrase.text.isNotEmpty
                ? _keyPassphrase.text
                : null,
          ),
          ConnectorType.nextcloud => AccountSecrets(password: _password.text),
          ConnectorType.googleDrive ||
          ConnectorType.oneDrive => AccountSecrets(refreshToken: _refreshToken),
          ConnectorType.localFolder => const AccountSecrets(),
        },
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
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Les tâches et mémos sont chiffrés automatiquement sur cet '
            'appareil avant l\'envoi. Utilisez le même pseudo et les mêmes '
            'réglages sur chacun de vos appareils.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          TextFormField(
            key: const ValueKey('pseudo'),
            controller: _pseudo,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Pseudo',
              helperText:
                  'Plusieurs personnes (une famille) peuvent partager le même '
                  'serveur : chacune a ses propres tâches et mémos, rangés '
                  'sous son pseudo.',
              helperMaxLines: 3,
              border: OutlineInputBorder(),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return 'Champ obligatoire';
              if (pseudoFolderName(v).isEmpty) {
                return 'Au moins une lettre ou un chiffre';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ConnectorType>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Stockage',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final t in ConnectorType.values)
                if (t.offered)
                  DropdownMenuItem(
                    value: t,
                    enabled: t.available,
                    child: Text(
                      overflow: TextOverflow.ellipsis,
                      !t.available
                          ? '${t.label} (non disponible)'
                          : t.experimental
                          ? '${t.label} (test)'
                          : t.label,
                    ),
                  ),
            ],
            onChanged: (t) => setState(() => _type = t!),
          ),
          const SizedBox(height: 16),
          ...switch (_type) {
            ConnectorType.sftp => _sftpFields(),
            ConnectorType.localFolder => _localFields(),
            ConnectorType.nextcloud => _nextcloudFields(),
            ConnectorType.googleDrive ||
            ConnectorType.oneDrive => _oauthFields(theme),
          },
          const SizedBox(height: 8),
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

  List<Widget> _nextcloudFields() => [
    TextFormField(
      key: const ValueKey('serverUrl'),
      controller: _serverUrl,
      keyboardType: TextInputType.url,
      decoration: const InputDecoration(
        labelText: 'Adresse du serveur',
        hintText: 'https://cloud.exemple.fr',
        border: OutlineInputBorder(),
      ),
      validator: _required,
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
    TextFormField(
      key: const ValueKey('password'),
      controller: _password,
      obscureText: !_showSecrets,
      decoration: const InputDecoration(
        labelText: 'Mot de passe d\'application',
        helperText:
            'À créer dans Nextcloud : Paramètres personnels › Sécurité › '
            '« Créer un nouveau mot de passe d\'application ». Utilisez le '
            'même sur tous vos appareils : il verrouille aussi la clé de '
            'chiffrement.',
        helperMaxLines: 3,
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('remoteDir'),
      controller: _remoteDir,
      decoration: const InputDecoration(
        labelText: 'Dossier dans Nextcloud',
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
  ];

  List<Widget> _oauthFields(ThemeData theme) {
    final isMs = _type == ConnectorType.oneDrive;
    return [
      Text(
        isMs
            ? 'Connecteur en test. L\'application n\'a accès qu\'à son '
                  'propre dossier dans OneDrive (« Applications »).'
            : 'Connecteur en test. L\'application n\'a accès qu\'aux '
                  'fichiers qu\'elle a créés dans Google Drive.',
        style: theme.textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          OutlinedButton.icon(
            icon: Icon(_signedIn ? Icons.check : Icons.login),
            label: Text(
              _signedIn
                  ? 'Compte ${isMs ? 'Microsoft' : 'Google'} connecté'
                  : 'Se connecter à ${isMs ? 'Microsoft' : 'Google'}',
            ),
            onPressed: _busy ? null : _signIn,
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        'La page de connexion s\'ouvre dans le navigateur ; revenez ensuite '
        'ici.',
        style: theme.textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
      TextFormField(
        key: const ValueKey('remoteDir'),
        controller: _remoteDir,
        decoration: InputDecoration(
          labelText: isMs
              ? 'Dossier dans OneDrive'
              : 'Dossier dans Google Drive',
          border: const OutlineInputBorder(),
        ),
        validator: _required,
      ),
    ];
  }
}

/// Nouveau mot de passe (ou nouvelle clé privée) d'accès au serveur, après
/// un changement chez l'hébergeur. La clé de chiffrement est reverrouillée
/// avec le nouvel accès.
class _ChangeSecretDialog extends StatefulWidget {
  const _ChangeSecretDialog({required this.controller});

  final SyncController controller;

  @override
  State<_ChangeSecretDialog> createState() => _ChangeSecretDialogState();
}

class _ChangeSecretDialogState extends State<_ChangeSecretDialog> {
  final _secret = TextEditingController();
  final _keyPassphrase = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _isKey =>
      widget.controller.config!.type == ConnectorType.sftp &&
      widget.controller.config!.auth == SftpAuth.privateKey;

  @override
  void dispose() {
    _secret.dispose();
    _keyPassphrase.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_secret.text.trim().isEmpty) {
      setState(() => _error = 'Champ obligatoire');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.controller.updateSecrets(
        _isKey
            ? AccountSecrets(
                privateKey: _secret.text,
                keyPassphrase: _keyPassphrase.text.isEmpty
                    ? null
                    : _keyPassphrase.text,
              )
            : AccountSecrets(password: _secret.text),
      );
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Accès mis à jour.')),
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
    return AlertDialog(
      title: Text(
        _isKey ? 'Modifier la clé privée' : 'Modifier le mot de passe',
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'À faire après un changement chez l\'hébergeur, sur chaque '
              'appareil. Les données ne sont pas modifiées.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('new-secret'),
              controller: _secret,
              obscureText: !_isKey,
              minLines: _isKey ? 3 : 1,
              maxLines: _isKey ? 6 : 1,
              decoration: InputDecoration(
                labelText: _isKey
                    ? 'Nouvelle clé privée (format OpenSSH)'
                    : 'Nouveau mot de passe',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_isKey) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _keyPassphrase,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Mot de passe de la clé (facultatif)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                key: const ValueKey('change-error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Annuler'),
        ),
        FilledButton(
          key: const ValueKey('change-save'),
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Vérification…' : 'Enregistrer'),
        ),
      ],
    );
  }
}
