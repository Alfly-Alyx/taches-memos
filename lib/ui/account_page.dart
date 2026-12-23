import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/task_service.dart';
import '../storage/oauth.dart';
import '../storage/storage_backend.dart';
import '../storage/subfolder_backend.dart';
import '../storage/tls_trust.dart';
import '../sync/account.dart';
import '../sync/supports.dart';
import '../sync/sync_controller.dart';
import 'sync_scope.dart';
import 'sync_status.dart';
import 'supports_section.dart';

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
      appBar: AppBar(title: Text(tr('Compte et synchronisation'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: !c.isConfigured && c.config == null
              ? const _ConnectForm()
              : _ConnectedView(controller: c),
        ),
      ),
    );
  }
}

/// Ajout d'un support (service de tâches ou stockage) à ceux déjà connectés.
class AddSupportPage extends StatelessWidget {
  const AddSupportPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Ajouter un support'))),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: const _ConnectForm(adding: true),
      ),
    ),
  );
}

class _ConnectedView extends StatelessWidget {
  const _ConnectedView({required this.controller});

  final SyncController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final config = c.config;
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
                  tr('Dernière réussite : {v}', {
                    'v': DateFormat(
                      'd MMM y, HH:mm',
                      AppLanguage.intlLocale,
                    ).format(c.lastSync!),
                  }),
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
        if (config != null && report != null)
          Text(
            tr(
              'Dernière synchronisation : {sent} envoyé(s), {received} reçu(s).',
              {'sent': report.sent, 'received': report.received},
            ),
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.sync),
          label: Text(tr('Synchroniser maintenant')),
          onPressed: c.status == SyncStatus.syncing ? null : c.syncNow,
        ),
        const SizedBox(height: 24),
        SupportsSection(
          controller: c,
          onReconnect: (s) => showDialog<void>(
            context: context,
            builder: (_) => _ChangeSecretDialog(controller: c, support: s),
          ),
        ),
        OutlinedButton.icon(
          key: const ValueKey('add-support'),
          icon: const Icon(Icons.add),
          label: Text(tr('Ajouter un support')),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: 'ajout-support'),
              builder: (_) => const AddSupportPage(),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          tr(
            'Todoist, Vikunja, Microsoft To Do, un serveur CalDAV (Nextcloud, agenda Thunderbird) ou un second stockage.',
          ),
          style: theme.textTheme.bodySmall,
        ),
        if (config != null) ..._primary(context, c, config),
      ],
    );
  }

  List<Widget> _primary(
    BuildContext context,
    SyncController c,
    AccountConfig config,
  ) => [
    const Divider(),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.storage_outlined),
      title: Text(
        c.supports.supports.isEmpty ? tr('Stockage') : tr('Stockage principal'),
      ),
      subtitle: Text(config.summary),
    ),
    if (config.hostKeyFingerprint != null)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.fingerprint),
        title: Text(
          config.type == ConnectorType.sftp
              ? tr('Empreinte du serveur (SHA-256)')
              : tr('Certificat accepté (empreinte SHA-256)'),
        ),
        subtitle: SelectableText(config.hostKeyFingerprint!),
      ),
    if (config.spaceId != null)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.tag),
        title: Text(tr('Identifiant de l\'espace')),
        subtitle: SelectableText(config.spaceId!),
      ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.devices_outlined),
      title: Text(tr('Identifiant de cet appareil')),
      subtitle: SelectableText(c.state.deviceId),
    ),
    const SizedBox(height: 16),
    if (const [
      ConnectorType.sftp,
      ConnectorType.ftps,
      ConnectorType.nextcloud,
      ConnectorType.webdav,
    ].contains(config.type)) ...[
      OutlinedButton.icon(
        key: const ValueKey('change-password'),
        icon: const Icon(Icons.key_outlined),
        label: Text(
          config.type == ConnectorType.sftp &&
                  config.auth == SftpAuth.privateKey
              ? tr('Modifier la clé privée')
              : tr('Modifier le mot de passe'),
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
      label: Text(
        c.supports.supports.isEmpty
            ? tr('Déconnecter cet appareil')
            : tr('Déconnecter le stockage principal'),
      ),
      onPressed: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Déconnecter cet appareil ?')),
            content: Text(
              tr(
                'Les tâches et mémos restent sur cet appareil et sur le serveur. La synchronisation s\'arrête, et les mots de passe enregistrés sont effacés de cet appareil.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Annuler')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Déconnecter')),
              ),
            ],
          ),
        );
        if (ok == true) await c.disconnect();
      },
    ),
  ];
}

class _ConnectForm extends StatefulWidget {
  const _ConnectForm({this.adding = false});

  /// Dans la page « Ajouter un support », fermée une fois connecté.
  final bool adding;

  @override
  State<_ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<_ConnectForm> {
  final _form = GlobalKey<FormState>();
  ConnectorType _type = ConnectorType.sftp;

  /// Service de tâches choisi à la place d'un stockage.
  ServiceType? _service;
  SftpAuth _auth = SftpAuth.password;
  final _host = TextEditingController();
  final _port = TextEditingController(text: '22');
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _privateKey = TextEditingController();
  final _keyPassphrase = TextEditingController();
  final _localDir = TextEditingController();
  final _serverUrl = TextEditingController();
  final _pseudo = TextEditingController();
  final _appId = TextEditingController();
  final _appSecret = TextEditingController();
  bool _busy = false;
  bool _showSecrets = false;
  String? _error;

  /// FTPS : TLS dès la connexion (port 990) plutôt qu'AUTH TLS (port 21).
  bool _implicitTls = false;

  /// Empreinte d'un certificat auto-signé accepté par l'utilisateur.
  String? _trustedCert;

  /// Jeton durable obtenu après « Se connecter » (Google Drive, OneDrive).
  String? _refreshToken;
  Object? _tokenFor;

  Object get _choice => _service ?? _type;

  bool get _usesOAuth => _service == null
      ? _type.usesOAuth
      : _service == ServiceType.microsoftTodo;

  bool get _microsoft => _choice != ConnectorType.googleDrive;

  OAuthProvider get _provider => switch (_choice) {
    ServiceType.microsoftTodo => OAuthProviders.microsoftTodo,
    ConnectorType.oneDrive => OAuthProviders.oneDrive,
    _ => OAuthProviders.googleDrive,
  };

  @override
  void dispose() {
    for (final c in [
      _host,
      _port,
      _user,
      _password,
      _privateKey,
      _keyPassphrase,
      _localDir,
      _serverUrl,
      _pseudo,
      _appId,
      _appSecret,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? tr('Champ obligatoire') : null;

  Future<void> _signIn() async {
    final choice = _choice;
    final controller = SyncScope.of(context);
    if (!_provider.isConfigured && _appId.text.trim().isEmpty) {
      setState(
        () => _error = tr('Indiquez d\'abord l\'identifiant d\'application.'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_appId.text.trim().isNotEmpty) {
        await controller.setAppId(
          microsoft: _microsoft,
          id: _appId.text,
          secret: _appSecret.text,
        );
      }
      final tokens = await authorizeInBrowser(
        _provider,
        openBrowser: _openBrowser,
      );
      if (!mounted) return;
      setState(() {
        _refreshToken = tokens.refreshToken;
        _tokenFor = choice;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is StorageException ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _signedIn => _refreshToken != null && _tokenFor == _choice;

  Future<void> _submit() async {
    // Adresse collée avec « https:// », un port ou un chemin : nettoyée.
    if (_service == null &&
        (_type == ConnectorType.sftp || _type == ConnectorType.ftps)) {
      final clean = cleanServerHost(_host.text);
      if (clean != _host.text.trim()) _host.text = clean;
    }
    if (!_form.currentState!.validate()) return;
    if (_usesOAuth && !_signedIn) {
      setState(
        () => _error = tr('Connectez d\'abord le compte (« Se connecter »).'),
      );
      return;
    }
    final controller = SyncScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final service = _service;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (service != null) {
        await controller.addService(
          service,
          _usesOAuth ? _refreshToken! : _password.text.trim(),
          serverUrl: _serverUrl.text.trim(),
          username: _user.text.trim(),
          trustedCertificate: _trustedCert,
        );
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              tr('{label} est connecté.', {'label': service.label}),
            ),
          ),
        );
        if (widget.adding) navigator.pop();
        return;
      }
      final created = await controller.addStorage(
        AccountConfig(
          type: _type,
          host: _host.text.trim(),
          port: int.parse(_port.text.trim()),
          username: _user.text.trim(),
          auth: _auth,
          remoteDir: AccountConfig.appFolder,
          localDir: _localDir.text.trim(),
          serverUrl: _serverUrl.text.trim(),
          pseudo: _pseudo.text.trim(),
          implicitTls: _type == ConnectorType.ftps && _implicitTls,
          hostKeyFingerprint: _type == ConnectorType.sftp ? null : _trustedCert,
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
          ConnectorType.ftps ||
          ConnectorType.nextcloud ||
          ConnectorType.webdav => AccountSecrets(password: _password.text),
          ConnectorType.googleDrive ||
          ConnectorType.oneDrive => AccountSecrets(refreshToken: _refreshToken),
          ConnectorType.localFolder => const AccountSecrets(),
        },
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            created
                ? tr(
                    'Espace créé. Les données de cet appareil y sont envoyées.',
                  )
                : tr('Espace rejoint. Les données sont en cours de fusion.'),
          ),
        ),
      );
      if (widget.adding) navigator.pop();
    } on UntrustedCertificateException catch (e) {
      if (mounted) setState(() => _busy = false);
      if (!mounted || !await _confirmCertificate(context, e)) {
        if (mounted) setState(() => _error = e.message);
        return;
      }
      _trustedCert = e.fingerprint;
      return _submit();
    } catch (e) {
      if (!mounted) return;
      setState(
        () =>
            _error = e.toString().replaceFirst(RegExp(r'^\w+Exception: '), ''),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Port par défaut du type de stockage choisi, si l'utilisateur ne l'a
  /// pas changé.
  void _setDefaultPort() {
    const defaults = ['22', '21', '990'];
    if (!defaults.contains(_port.text.trim())) return;
    _port.text = switch (_type) {
      ConnectorType.ftps => _implicitTls ? '990' : '21',
      _ => '22',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _supportField(),
          const SizedBox(height: 16),
          Text(
            key: const ValueKey('support-privacy'),
            _service != null
                ? _serviceNote()
                : tr(
                    'Les tâches et mémos sont chiffrés automatiquement sur cet appareil avant l\'envoi. Utilisez le même pseudo et les mêmes réglages sur chacun de vos appareils.',
                  ),
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          if (_service == null) ...[
            TextFormField(
              key: const ValueKey('pseudo'),
              controller: _pseudo,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: tr('Pseudo'),
                helperText: tr(
                  'Plusieurs personnes (une famille) peuvent partager le même serveur : chacune a ses propres tâches et mémos, rangés sous son pseudo. Majuscules et accents ne comptent pas : « Alyx » et « alyx » sont le même pseudo.',
                ),
                helperMaxLines: 3,
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return tr('Champ obligatoire');
                }
                if (pseudoFolderName(v).isEmpty) {
                  return tr('Au moins une lettre ou un chiffre');
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
          ],
          ...switch (_choice) {
            ServiceType.caldav => _caldavFields(),
            ServiceType.vikunja => _vikunjaFields(),
            ServiceType.todoist => _todoistFields(),
            ConnectorType.sftp => _sftpFields(),
            ConnectorType.ftps => _ftpsFields(),
            ConnectorType.localFolder => _localFields(),
            ConnectorType.nextcloud => _nextcloudFields(),
            ConnectorType.webdav => _webdavFields(),
            _ => _oauthFields(theme),
          },
          const SizedBox(height: 8),
          if (!_usesOAuth)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _showSecrets,
              title: Text(tr('Afficher les mots de passe')),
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
            label: Text(_busy ? tr('Connexion…') : tr('Connecter')),
            onPressed: _busy ? null : _submit,
          ),
        ],
      ),
    );
  }

  Widget _supportField() => DropdownButtonFormField<Object>(
    key: const ValueKey('support-type'),
    initialValue: _choice,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: tr('Stockage ou service'),
      border: const OutlineInputBorder(),
    ),
    items: [
      for (final t in ConnectorType.values)
        if (t.offered) _choiceItem(t, t.label, t.experimental),
      for (final t in ServiceType.values)
        _choiceItem(t, t.label, t.experimental),
    ],
    onChanged: (t) => setState(() {
      _service = t is ServiceType ? t : null;
      if (t is ConnectorType) _type = t;
      _trustedCert = null;
      _error = null;
      _appId.clear();
      _appSecret.clear();
      _setDefaultPort();
    }),
  );

  DropdownMenuItem<Object> _choiceItem(
    Object value,
    String label,
    bool experimental,
  ) => DropdownMenuItem(
    value: value,
    child: Text(
      experimental ? '$label (test)' : label,
      overflow: TextOverflow.ellipsis,
    ),
  );

  /// Ce que le service reçoit et peut lire.
  String _serviceNote() {
    final m = SyncScope.of(context).supports;
    final several = m.supports.isNotEmpty || m.hasPrimary();
    return [
      several
          ? m.supports.isNotEmpty && m.mirrorAll
                ? tr(
                    'Toutes les tâches en cours seront copiées dans ce service, et les siennes dans vos autres supports.',
                  )
                : tr(
                    'Les tâches de ce service s\'ajoutent à la liste. Vous choisissez ensuite celles que vous y inscrivez.',
                  )
          : tr(
              'Toutes les tâches en cours seront copiées dans ce service, et les siennes sur cet appareil.',
            ),
      tr(
        'Le service peut lire les tâches qu\'il reçoit : elles n\'y sont pas chiffrées. Les mémos n\'y sont pas envoyés.',
      ),
    ].join(' ');
  }

  Widget _urlField(String label, String hint, {String? helper}) =>
      TextFormField(
        key: const ValueKey('serverUrl'),
        controller: _serverUrl,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helper,
          helperMaxLines: 4,
          border: const OutlineInputBorder(),
        ),
        validator: _required,
      );

  Widget _secretField(String label, {String? helper}) => TextFormField(
    key: const ValueKey('password'),
    controller: _password,
    obscureText: !_showSecrets,
    decoration: InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 6,
      border: const OutlineInputBorder(),
    ),
    validator: _required,
  );

  List<Widget> _caldavFields() => [
    _urlField(
      tr('Adresse CalDAV'),
      'https://cloud.exemple.fr',
      helper: tr(
        'Pour Nextcloud, l\'adresse du serveur suffit. Un agenda Thunderbird convient s\'il est sur un serveur CalDAV : son adresse est dans les propriétés de l\'agenda.',
      ),
    ),
    const SizedBox(height: 12),
    _userField(),
    const SizedBox(height: 12),
    _secretField(
      tr('Mot de passe'),
      helper: tr('Avec Nextcloud, utilisez un mot de passe d\'application.'),
    ),
  ];

  List<Widget> _vikunjaFields() => [
    _urlField(tr('Adresse du serveur'), 'https://vikunja.exemple.fr'),
    const SizedBox(height: 12),
    _secretField(tr('Jeton d\'API'), helper: vikunjaTokenHelp()),
  ];

  List<Widget> _todoistFields() => [
    _secretField(tr('Jeton d\'API'), helper: todoistTokenHelp()),
  ];

  List<Widget> _sftpFields() => [
    _hostPortRow(
      'ftp.cluster0XX.hosting.ovh.net',
      helper: tr(
        'Le nom du serveur seul, sans « https:// » ni « / ». Chez OVH : ftp.clusterXXX.hosting.ovh.net (XXX = votre numéro de cluster, dans l\'espace client › Hébergement › FTP-SSH). Pas l\'adresse net2ftp, qui est une page web.',
      ),
    ),
    const SizedBox(height: 12),
    _userField(),
    const SizedBox(height: 12),
    SegmentedButton<SftpAuth>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: SftpAuth.password,
          label: Text(tr('Mot de passe')),
        ),
        ButtonSegment(
          value: SftpAuth.privateKey,
          label: Text(tr('Clé privée')),
        ),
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
        decoration: InputDecoration(
          labelText: tr('Mot de passe SFTP'),
          border: OutlineInputBorder(),
        ),
        validator: _required,
      )
    else ...[
      TextFormField(
        controller: _privateKey,
        minLines: 3,
        maxLines: 6,
        decoration: InputDecoration(
          labelText: tr('Clé privée (format OpenSSH)'),
          hintText: '-----BEGIN OPENSSH PRIVATE KEY-----',
          border: OutlineInputBorder(),
        ),
        validator: _required,
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _keyPassphrase,
        obscureText: !_showSecrets,
        decoration: InputDecoration(
          labelText: tr('Mot de passe de la clé (facultatif)'),
          border: OutlineInputBorder(),
        ),
      ),
    ],
    const SizedBox(height: 12),
    _serverDirField(),
  ];

  Widget _hostPortRow(String hint, {String? helper}) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 3,
        child: TextFormField(
          key: const ValueKey('host'),
          controller: _host,
          decoration: InputDecoration(
            labelText: tr('Serveur'),
            hintText: hint,
            helperText: helper,
            helperMaxLines: 4,
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          onEditingComplete: () {
            final clean = cleanServerHost(_host.text);
            if (clean != _host.text) _host.text = clean;
            FocusScope.of(context).nextFocus();
          },
          validator: _required,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: TextFormField(
          controller: _port,
          decoration: InputDecoration(
            labelText: tr('Port'),
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.number,
          validator: (v) {
            final p = int.tryParse(v ?? '');
            return (p == null || p < 1 || p > 65535) ? tr('Invalide') : null;
          },
        ),
      ),
    ],
  );

  Widget _userField() => TextFormField(
    key: const ValueKey('user'),
    controller: _user,
    decoration: InputDecoration(
      labelText: tr('Utilisateur'),
      border: OutlineInputBorder(),
    ),
    validator: _required,
  );

  /// Dossier de l'appli sur le serveur : toujours le même, non modifiable,
  /// pour que tous les appareils se retrouvent sans réglage.
  Widget _serverDirField() => InputDecorator(
    key: const ValueKey('remoteDir'),
    decoration: InputDecoration(
      labelText: tr('Dossier sur le serveur'),
      helperText: tr(
        'Toujours le même, créé automatiquement à la racine de votre espace (hors du dossier public « www »).',
      ),
      helperMaxLines: 2,
      border: const OutlineInputBorder(),
      enabled: false,
    ),
    child: const Text(AccountConfig.appFolder),
  );

  List<Widget> _ftpsFields() => [
    _hostPortRow('ftp.exemple.fr'),
    const SizedBox(height: 12),
    SegmentedButton<bool>(
      key: const ValueKey('ftps-mode'),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: false, label: Text(tr('Explicite (port 21)'))),
        ButtonSegment(value: true, label: Text(tr('Implicite (port 990)'))),
      ],
      selected: {_implicitTls},
      onSelectionChanged: (v) => setState(() {
        _implicitTls = v.first;
        _setDefaultPort();
      }),
    ),
    Padding(
      padding: const EdgeInsets.only(top: 4, left: 4),
      child: Text(
        tr(
          'Explicite (AUTH TLS) est le plus courant. OVH Perso ne propose pas FTPS : utilisez SFTP.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
    const SizedBox(height: 12),
    _userField(),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('password'),
      controller: _password,
      obscureText: !_showSecrets,
      decoration: InputDecoration(
        labelText: tr('Mot de passe FTP'),
        helperText: tr(
          'Le même sur tous vos appareils : il verrouille aussi la clé de chiffrement.',
        ),
        helperMaxLines: 2,
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    _serverDirField(),
  ];

  List<Widget> _webdavFields() => [
    TextFormField(
      key: const ValueKey('serverUrl'),
      controller: _serverUrl,
      keyboardType: TextInputType.url,
      decoration: InputDecoration(
        labelText: tr('Adresse WebDAV'),
        hintText: 'https://exemple.fr/webdav/',
        helperText: tr(
          'Adresse WebDAV complète, donnée par votre hébergeur ou votre NAS. En http, le mot de passe circule en clair : préférez https.',
        ),
        helperMaxLines: 3,
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    _userField(),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('password'),
      controller: _password,
      obscureText: !_showSecrets,
      decoration: InputDecoration(
        labelText: tr('Mot de passe'),
        helperText: tr(
          'Le même sur tous vos appareils : il verrouille aussi la clé de chiffrement.',
        ),
        helperMaxLines: 2,
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    _serverDirField(),
  ];

  List<Widget> _localFields() => [
    TextFormField(
      key: const ValueKey('localDir'),
      controller: _localDir,
      decoration: InputDecoration(
        labelText: tr('Chemin du dossier'),
        hintText: r'C:\Users\…\OneDrive\taches-memos',
        helperText: tr(
          'Un dossier déjà synchronisé par un autre logiciel (OneDrive, Nextcloud…), ou un dossier de test.',
        ),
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
      decoration: InputDecoration(
        labelText: tr('Adresse du serveur'),
        hintText: 'https://cloud.exemple.fr',
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('user'),
      controller: _user,
      decoration: InputDecoration(
        labelText: tr('Utilisateur'),
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    TextFormField(
      key: const ValueKey('password'),
      controller: _password,
      obscureText: !_showSecrets,
      decoration: InputDecoration(
        labelText: tr('Mot de passe d\'application'),
        helperText: tr(
          'À créer dans Nextcloud : Paramètres personnels › Sécurité › « Créer un nouveau mot de passe d\'application ». Utilisez le même sur tous vos appareils : il verrouille aussi la clé de chiffrement.',
        ),
        helperMaxLines: 3,
        border: OutlineInputBorder(),
      ),
      validator: _required,
    ),
    const SizedBox(height: 12),
    _serverDirField(),
  ];

  List<Widget> _oauthFields(ThemeData theme) {
    final isMs = _microsoft;
    return [
      Text(
        _service == ServiceType.microsoftTodo
            ? tr(
                'Connecteur en test. L\'application lit et modifie les listes de Microsoft To Do.',
              )
            : isMs
            ? tr(
                'Connecteur en test. L\'application n\'a accès qu\'à son propre dossier dans OneDrive (« Applications »).',
              )
            : tr(
                'Connecteur en test. L\'application n\'a accès qu\'aux fichiers qu\'elle a créés dans Google Drive.',
              ),
        style: theme.textTheme.bodySmall,
      ),
      const SizedBox(height: 12),
      if (!_provider.isConfigured || _appId.text.isNotEmpty) ...[
        AppIdFields(microsoft: isMs, id: _appId, secret: _appSecret),
        const SizedBox(height: 12),
      ],
      Row(
        children: [
          OutlinedButton.icon(
            key: const ValueKey('oauth-sign-in'),
            icon: Icon(_signedIn ? Icons.check : Icons.login),
            label: Text(
              _signedIn
                  ? tr('Compte {v} connecté', {
                      'v': isMs ? 'Microsoft' : 'Google',
                    })
                  : tr('Se connecter à {v}', {
                      'v': isMs ? 'Microsoft' : 'Google',
                    }),
            ),
            onPressed: _busy ? null : _signIn,
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        tr(
          'La page de connexion s\'ouvre dans le navigateur ; revenez ensuite ici.',
        ),
        style: theme.textTheme.bodySmall,
      ),
      if (_service == null) ...[const SizedBox(height: 12), _serverDirField()],
    ];
  }
}

/// Nouveau mot de passe (ou nouvelle clé privée) d'accès au serveur, après
/// un changement chez l'hébergeur. La clé de chiffrement est reverrouillée
/// avec le nouvel accès.
class _ChangeSecretDialog extends StatefulWidget {
  const _ChangeSecretDialog({required this.controller, this.support});

  final SyncController controller;

  /// Support concerné ; `null` : le stockage principal.
  final Support? support;

  @override
  State<_ChangeSecretDialog> createState() => _ChangeSecretDialogState();
}

class _ChangeSecretDialogState extends State<_ChangeSecretDialog> {
  final _secret = TextEditingController();
  final _keyPassphrase = TextEditingController();
  bool _busy = false;
  String? _error;

  AccountConfig? get _account => widget.support == null
      ? widget.controller.config
      : widget.support!.config.account;

  ServiceType? get _service => widget.support?.config.service;

  bool get _isKey =>
      _account?.type == ConnectorType.sftp &&
      _account?.auth == SftpAuth.privateKey;

  /// Reconnexion par le navigateur au lieu d'un mot de passe.
  OAuthProvider? get _provider => switch (_service ?? _account?.type) {
    ServiceType.microsoftTodo => OAuthProviders.microsoftTodo,
    ConnectorType.oneDrive => OAuthProviders.oneDrive,
    ConnectorType.googleDrive => OAuthProviders.googleDrive,
    _ => null,
  };

  @override
  void dispose() {
    _secret.dispose();
    _keyPassphrase.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final provider = _provider;
    if (provider == null && _secret.text.trim().isEmpty) {
      setState(() => _error = tr('Champ obligatoire'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final support = widget.support;
      final access = provider != null
          ? AccountSecrets(
              refreshToken: (await authorizeInBrowser(
                provider,
                openBrowser: _openBrowser,
              )).refreshToken,
            )
          : _isKey
          ? AccountSecrets(
              privateKey: _secret.text,
              keyPassphrase: _keyPassphrase.text.isEmpty
                  ? null
                  : _keyPassphrase.text,
            )
          : AccountSecrets(
              password: _service == null ? _secret.text : _secret.text.trim(),
            );
      if (support == null) {
        await widget.controller.updateSecrets(access);
      } else {
        await widget.controller.updateSupportSecrets(support, access);
      }
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(tr('Accès mis à jour.'))));
    } catch (e) {
      if (!mounted) return;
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
        _isKey
            ? tr('Modifier la clé privée')
            : widget.support == null
            ? tr('Modifier le mot de passe')
            : tr('Accès à {label}', {'label': widget.support!.config.label}),
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _provider != null
                  ? tr(
                      'La page de connexion s\'ouvre dans le navigateur ; revenez ensuite ici.',
                    )
                  : switch (_service) {
                      ServiceType.todoist => todoistTokenHelp(),
                      ServiceType.vikunja => vikunjaTokenHelp(),
                      _ => tr(
                        'À faire après un changement chez l\'hébergeur, sur chaque appareil. Les données ne sont pas modifiées.',
                      ),
                    },
              style: theme.textTheme.bodySmall,
            ),
            if (_provider == null) ...[
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('new-secret'),
                controller: _secret,
                obscureText: !_isKey,
                minLines: _isKey ? 3 : 1,
                maxLines: _isKey ? 6 : 1,
                decoration: InputDecoration(
                  labelText: _isKey
                      ? tr('Nouvelle clé privée (format OpenSSH)')
                      : _service == ServiceType.todoist ||
                            _service == ServiceType.vikunja
                      ? tr('Jeton d\'API')
                      : tr('Nouveau mot de passe'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
            if (_isKey) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _keyPassphrase,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: tr('Mot de passe de la clé (facultatif)'),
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
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          key: const ValueKey('change-save'),
          onPressed: _busy ? null : _save,
          child: Text(
            _busy
                ? tr('Vérification…')
                : _provider == null
                ? tr('Enregistrer')
                : tr('Se connecter'),
          ),
        ),
      ],
    );
  }
}

Future<void> _openBrowser(Uri url) async {
  final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!ok) {
    throw StorageException(tr('Impossible d\'ouvrir le navigateur.'));
  }
}

/// Où trouver le jeton d'un service.
String todoistTokenHelp() => tr(
  'Dans Todoist : Paramètres › Intégrations › Développeur › « Copier le jeton d\'API ». Ce jeton donne accès à tout le compte Todoist ; il est gardé dans le coffre de cet appareil.',
);
String vikunjaTokenHelp() => tr(
  'Dans Vikunja : Paramètres › Jetons d\'API. Droits à cocher : tasks (create, delete, read_all, read_one, update), projects (create, read_all, read_one, update), tasks_relations (create) et other (user).',
);

/// Identifiant de l'application Microsoft ou Google, quand cette version de
/// l'appli n'en contient pas.
class AppIdFields extends StatelessWidget {
  const AppIdFields({
    super.key,
    required this.microsoft,
    required this.id,
    required this.secret,
  });

  static const helpUrl =
      'https://github.com/Alfly-Alyx/taches-memos/blob/main/docs/IDENTIFIANTS-APPLICATION.md';

  final bool microsoft;
  final TextEditingController id;
  final TextEditingController secret;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        microsoft
            ? tr(
                'Microsoft exige un identifiant d\'application, et cette version de l\'appli n\'en contient pas. Vous pouvez en créer un et l\'indiquer ici ; le même sert sur tous vos appareils.',
              )
            : tr(
                'Google exige un identifiant d\'application, et cette version de l\'appli n\'en contient pas. Vous pouvez en créer un et l\'indiquer ici ; le même sert sur tous vos appareils.',
              ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => _openBrowser(Uri.parse(helpUrl)),
          child: Text(tr('Comment créer cet identifiant')),
        ),
      ),
      TextField(
        key: const ValueKey('app-id'),
        controller: id,
        decoration: InputDecoration(
          labelText: tr('Identifiant d\'application (client)'),
          border: const OutlineInputBorder(),
        ),
      ),
      if (!microsoft) ...[
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('app-secret'),
          controller: secret,
          decoration: InputDecoration(
            labelText: tr('Code secret du client'),
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    ],
  );
}

/// Certificat non reconnu (auto-signé, par exemple sur un NAS) : montre
/// son empreinte et demande s'il faut lui faire confiance.
Future<bool> _confirmCertificate(
  BuildContext context,
  UntrustedCertificateException e,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Certificat non reconnu')),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Le certificat de {host} n\'est pas signé par une autorité reconnue. C\'est normal pour un serveur personnel (NAS, certificat auto-signé). Vérifiez que l\'empreinte ci-dessous est bien celle de votre serveur avant de continuer.',
                {'host': e.host},
              ),
            ),
            const SizedBox(height: 12),
            SelectableText(
              e.fingerprint,
              key: const ValueKey('cert-fingerprint'),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          key: const ValueKey('cert-trust'),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('Faire confiance')),
        ),
      ],
    ),
  );
  return ok == true;
}
