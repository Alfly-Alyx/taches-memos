import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:taches_memos/l10n/tr.dart';

import '../data/database.dart';
import '../diag/usage_journal.dart';
import '../model/models.dart';
import '../services/caldav_service.dart';
import '../services/microsoft_todo_service.dart';
import '../services/task_service.dart';
import '../services/todoist_service.dart';
import '../services/vikunja_service.dart';
import '../state/app_state.dart';
import '../storage/oauth.dart';
import '../storage/storage_backend.dart';
import 'account.dart';
import 'crypto.dart';
import 'service_sync.dart';
import 'space.dart';
import 'sync_engine.dart';

/// Répartition des tâches quand plusieurs supports sont connectés (demande
/// d'Alyx, 23/12/2026).
enum SyncMode {
  /// Les tâches de tous les supports dans une seule liste ; chaque nouvelle
  /// tâche va dans le support choisi.
  combined,

  /// Toutes les tâches dans tous les supports.
  cloned,
}

/// Support connecté en plus du stockage principal : un service de tâches
/// ([service]) ou un stockage de fichiers chiffrés ([account]).
class SupportConfig {
  SupportConfig({
    required this.key,
    this.service,
    this.account,
    this.serverUrl = '',
    this.username = '',
    this.preferredList,
    this.trustedCertificate,
  });

  /// Le même sur tous les appareils reliés au même compte.
  final String key;
  final ServiceType? service;
  final AccountConfig? account;
  final String serverUrl;
  final String username;

  /// Liste du service où vont les tâches sans liste.
  final String? preferredList;
  final String? trustedCertificate;

  String get label => service?.label ?? account!.type.label;

  String get summary => switch (service) {
    null => account!.summary,
    ServiceType.caldav => '$username@${_host(serverUrl)}',
    ServiceType.vikunja => _host(serverUrl),
    ServiceType.todoist || ServiceType.microsoftTodo => tr('Compte en ligne'),
  };

  static String _host(String url) =>
      Uri.tryParse(url.contains('://') ? url : 'https://$url')?.host ?? url;

  Map<String, Object?> toJson() => {
    'key': key,
    'service': service?.name,
    'account': account?.toJson(),
    'server_url': serverUrl,
    'username': username,
    'preferred_list': preferredList,
    'trusted_certificate': trustedCertificate,
  };

  factory SupportConfig.fromJson(Map<String, dynamic> j) => SupportConfig(
    key: j['key'] as String,
    service: j['service'] == null
        ? null
        : ServiceType.values.byName(j['service'] as String),
    account: j['account'] == null
        ? null
        : AccountConfig.fromJson(j['account'] as Map<String, dynamic>),
    serverUrl: j['server_url'] as String? ?? '',
    username: j['username'] as String? ?? '',
    preferredList: j['preferred_list'] as String?,
    trustedCertificate: j['trusted_certificate'] as String?,
  );
}

/// Clé d'un support : son type, et une empreinte du compte.
String supportKey(String type, String identity) =>
    '$type:${sha256.convert(utf8.encode('$type|$identity')).toString().substring(0, 16)}';

/// Nom lisible d'un support d'après sa clé, même s'il n'est pas connecté
/// sur cet appareil.
String supportLabel(String key) {
  final type = key.split(':').first;
  for (final s in ServiceType.values) {
    if (s.name == type) return s.label;
  }
  for (final c in ConnectorType.values) {
    if (c.name == type) return c.label;
  }
  return type;
}

/// Un support connecté et son état.
class Support {
  Support(this.config);

  final SupportConfig config;
  TaskService? service;
  StorageBackend? backend;
  SpaceCipher? cipher;

  String? lastError;
  DateTime? lastSync;

  /// Suppressions en nombre à confirmer (voir [ServiceSync]).
  int heldDeletions = 0;
  bool allowMassDeletion = false;

  String get key => config.key;
}

/// Construit le connecteur d'un service.
typedef ServiceBuilder = TaskService Function(
  SupportConfig config,
  String secret,
  Future<void> Function(String) saveSecret,
);

TaskService buildService(
  SupportConfig c,
  String secret,
  Future<void> Function(String) saveSecret,
) => switch (c.service!) {
  ServiceType.caldav => CalDavService(
    serverUrl: c.serverUrl,
    username: c.username,
    password: secret,
    preferredList: c.preferredList,
    trustedCertificate: c.trustedCertificate,
  ),
  ServiceType.todoist => TodoistService(secret),
  ServiceType.vikunja => VikunjaService(
    serverUrl: c.serverUrl,
    token: secret,
    preferredList: c.preferredList,
    trustedCertificate: c.trustedCertificate,
  ),
  ServiceType.microsoftTodo => MicrosoftTodoService(
    OAuthSession(
      OAuthProviders.microsoftTodo,
      secret,
      onRefreshTokenChanged: saveSecret,
    ),
  ),
};

/// Supports connectés en plus du stockage principal.
class SupportManager {
  SupportManager({
    required this.db,
    required this.state,
    required this.secrets,
    required this.buildBackend,
    required this.closeBackend,
    required this.hasPrimary,
    required this.newKdfParams,
    this.serviceBuilder = buildService,
  });

  final AppDatabase db;
  final AppState state;
  final SecretStore secrets;
  final Future<StorageBackend> Function(
    AccountConfig,
    AccountSecrets, {
    void Function(String)? onNewHostKey,
    Future<void> Function(String)? saveRefreshToken,
  })
  buildBackend;
  final Future<void> Function(StorageBackend?) closeBackend;
  final bool Function() hasPrimary;
  final KdfParams Function() newKdfParams;
  ServiceBuilder serviceBuilder;

  final List<Support> supports = [];
  SyncMode mode = SyncMode.combined;

  static const _listKey = 'supports';
  static const _modeKey = 'support_mode';
  static const _defaultKey = 'support_default';
  static const _aloneKey = 'support_alone_chosen';

  /// Un seul support, sans stockage principal : seules les tâches choisies
  /// y vont. Sinon toutes celles de l'appareil.
  bool aloneChosen = false;

  static String _secretKey(String support, String name) =>
      'support:$support:$name';

  /// Plus d'un support : le mode choisi s'applique.
  bool get several => supports.length + (hasPrimary() ? 1 : 0) > 1;

  /// Toutes les tâches vont dans tous les supports.
  bool get mirrorAll => several ? mode == SyncMode.cloned : !aloneChosen;

  /// Le support d'une nouvelle tâche se choisit.
  bool get choosable => supports.isNotEmpty && !mirrorAll;

  Support? byKey(String key) => supports.where((s) => s.key == key).firstOrNull;

  Future<void> init() async {
    supports.clear();
    aloneChosen = await db.getMeta(_aloneKey) != null;
    mode = SyncMode.values.byName(
      await db.getMeta(_modeKey) ?? SyncMode.combined.name,
    );
    final raw = await db.getMeta(_listKey);
    for (final j in raw == null ? const [] : jsonDecode(raw) as List) {
      final s = Support(SupportConfig.fromJson(j as Map<String, dynamic>));
      supports.add(s);
      final last = int.tryParse(
        await db.getMeta(AppDatabase.supportMeta(s.key, 'last')) ?? '',
      );
      if (last != null) s.lastSync = DateTime.fromMillisecondsSinceEpoch(last);
      try {
        await _open(s);
      } on StorageException catch (e) {
        s.lastError = e.message;
      }
    }
    await _applyDefault();
  }

  Future<void> _save() => db.setMeta(
    _listKey,
    supports.isEmpty
        ? null
        : jsonEncode([for (final s in supports) s.config.toJson()]),
  );

  Future<void> _open(Support s) async {
    final c = s.config;
    if (c.service != null) {
      final secret = await secrets.read(_secretKey(s.key, 'secret'));
      if (secret == null) {
        throw StorageException(
          tr('Accès à {label} perdu : déconnectez puis reconnectez-le.', {
            'label': c.label,
          }),
        );
      }
      s.service = serviceBuilder(
        c,
        secret,
        (v) => secrets.write(_secretKey(s.key, 'secret'), v),
      )..cache = await db.getMeta(AppDatabase.supportMeta(s.key, 'cache'));
      return;
    }
    final key = await secrets.read(_secretKey(s.key, 'space'));
    if (key == null) {
      throw StorageException(
        tr('Accès à {label} perdu : déconnectez puis reconnectez-le.', {
          'label': c.label,
        }),
      );
    }
    s.cipher = SpaceCipher.fromKeyBytes(base64Decode(key));
    s.backend = await buildBackend(
      c.account!,
      AccountSecrets(
        password: await secrets.read(_secretKey(s.key, 'password')),
        privateKey: await secrets.read(_secretKey(s.key, 'private_key')),
        keyPassphrase: await secrets.read(_secretKey(s.key, 'passphrase')),
        refreshToken: await secrets.read(_secretKey(s.key, 'refresh_token')),
      ),
      saveRefreshToken: (t) =>
          secrets.write(_secretKey(s.key, 'refresh_token'), t),
    );
  }

  // ------------------------------------------------------------ Réglages

  /// Support des nouvelles tâches ; `null` : stockage principal (ou cet
  /// appareil).
  String? get defaultSupport => state.newTaskSupport;

  Future<void> setDefault(String? key) async {
    await db.setMeta(_defaultKey, key ?? '');
    await _applyDefault();
  }

  Future<void> _applyDefault() async {
    if (!choosable) {
      state.newTaskSupport = null;
      return;
    }
    final saved = await db.getMeta(_defaultKey);
    state.newTaskSupport = saved != null && byKey(saved) != null
        ? saved
        : saved == null && !hasPrimary()
        ? supports.first.key
        : null;
  }

  /// À rappeler quand le stockage principal est connecté ou déconnecté.
  Future<void> primaryChanged() async {
    if (!hasPrimary()) await _leftAlone();
    await _applyDefault();
  }

  /// Un support reste seul après une déconnexion. En mode combiné, il ne
  /// reçoit pas pour autant toutes les tâches : elles n'étaient pas toutes
  /// pour lui.
  Future<void> _leftAlone() async {
    if (supports.length == 1 && !hasPrimary() && mode == SyncMode.combined) {
      await setAloneChosen(true);
    }
  }

  Future<void> setAloneChosen(bool value) async {
    if (value && !aloneChosen && !several) {
      for (final s in supports.where((s) => s.config.account != null)) {
        await _keepStored(s.key);
      }
    }
    aloneChosen = value;
    await db.setMeta(_aloneKey, value ? '1' : null);
    await _applyDefault();
  }

  Future<void> setMode(SyncMode m) async {
    if (m == mode) return;
    // Cloné → combiné : chaque tâche reste où elle est déjà.
    if (m == SyncMode.combined) {
      for (final s in supports.where((s) => s.config.account != null)) {
        await _keepStored(s.key);
      }
    }
    mode = m;
    await db.setMeta(_modeKey, m.name);
    await _applyDefault();
  }

  /// Note que les éléments déjà envoyés à un stockage lui appartiennent.
  Future<void> _keepStored(String key) => state.batch(() async {
    for (final id in (await db.sentSignatures(key, 'items')).keys) {
      if (state.itemById(id) == null || state.refOf(key, id) != null) continue;
      await state.setRef(key, id, RefState.live, remoteId: id);
    }
  });

  // ------------------------------------------- Connexion, déconnexion

  void _refuseDuplicate(String key) {
    if (byKey(key) != null) {
      throw StorageException(tr('Ce compte est déjà connecté.'));
    }
  }

  /// Connecte un service de tâches. [secret] : mot de passe, jeton
  /// personnel, ou jeton durable (Microsoft).
  Future<Support> addService(
    ServiceType type,
    String secret, {
    String serverUrl = '',
    String username = '',
    String? trustedCertificate,
  }) async {
    SupportConfig config(String key, {String? preferred}) => SupportConfig(
      key: key,
      service: type,
      serverUrl: serverUrl.trim(),
      username: username.trim(),
      trustedCertificate: trustedCertificate,
      preferredList: preferred,
    );
    // Microsoft peut remplacer le jeton dès la première requête.
    var current = secret;
    final probe = serviceBuilder(config(''), secret, (v) async => current = v);
    final String key;
    try {
      key = supportKey(type.name, await probe.identify());
    } finally {
      probe.close();
    }
    _refuseDuplicate(key);
    await secrets.write(_secretKey(key, 'secret'), current);
    return _add(Support(config(key)));
  }

  Future<Support> _add(Support s) async {
    await _open(s);
    supports.add(s);
    await _save();
    // Premier support : mode « un seul support ».
    if (!several) await setAloneChosen(false);
    await _applyDefault();
    return s;
  }

  /// Nouvel accès à un support déjà connecté (mot de passe changé, jeton
  /// renouvelé, accès perdu).
  Future<void> updateSecrets(Support s, AccountSecrets access) async {
    final c = s.config;
    if (c.service != null) {
      var current = access.refreshToken ?? access.password ?? '';
      final probe = serviceBuilder(c, current, (v) async => current = v);
      try {
        if (supportKey(c.service!.name, await probe.identify()) != s.key) {
          throw StorageException(tr('Cet accès correspond à un autre compte.'));
        }
      } finally {
        probe.close();
      }
      await _saveCache(s);
      await secrets.write(_secretKey(s.key, 'secret'), current);
    } else {
      final account = c.account!;
      var token = access.refreshToken;
      final backend = await buildBackend(
        account,
        access,
        saveRefreshToken: (t) async => token = t,
      );
      final OpenedSpace space;
      try {
        await backend.checkConnection();
        final known = await secrets.read(_secretKey(s.key, 'space'));
        space = await openOrCreateSpace(
          backend,
          accessSecret(account, access),
          newParams: newKdfParams,
          knownKey: known == null ? null : base64Decode(known),
          knownSpaceId: account.spaceId,
        );
      } finally {
        await closeBackend(backend);
      }
      if (space.descriptor.spaceId != account.spaceId) {
        throw StorageException(tr('Cet accès correspond à un autre compte.'));
      }
      final values = {
        'password': access.password,
        'private_key': access.privateKey,
        'passphrase': access.keyPassphrase,
        'refresh_token': token,
        'space': base64Encode(await space.cipher.keyBytes()),
      };
      for (final e in values.entries) {
        await secrets.write(_secretKey(s.key, e.key), e.value);
      }
    }
    s.service?.close();
    await closeBackend(s.backend);
    s
      ..service = null
      ..backend = null
      ..lastError = null;
    await _open(s);
  }

  /// Nom d'un support à l'écran ; précisé par le compte quand deux supports
  /// sont du même type.
  String nameOf(String key) {
    final s = byKey(key);
    if (s == null) return supportLabel(key);
    final same = supports.where((o) => o.config.label == s.config.label);
    return same.length > 1
        ? '${s.config.label} (${s.config.summary})'
        : s.config.label;
  }

  /// Connecte un stockage de fichiers en plus du principal : un espace
  /// chiffré à part, créé ou rejoint.
  Future<Support> addStorage(AccountConfig c, AccountSecrets s) async {
    String? fingerprint;
    var token = s.refreshToken;
    final backend = await buildBackend(
      c,
      s,
      onNewHostKey: (fp) => fingerprint = fp,
      saveRefreshToken: (t) async => token = t,
    );
    final OpenedSpace space;
    try {
      await backend.checkConnection();
      space = await openOrCreateSpace(
        backend,
        accessSecret(c, s),
        newParams: newKdfParams,
      );
    } finally {
      await closeBackend(backend);
    }
    final spaceId = space.descriptor.spaceId;
    if (await db.getMeta('sync_space_id') == spaceId && hasPrimary()) {
      throw StorageException(tr('Ce compte est déjà connecté.'));
    }
    final key = supportKey(c.type.name, spaceId);
    _refuseDuplicate(key);
    final values = {
      'password': s.password,
      'private_key': s.privateKey,
      'passphrase': s.keyPassphrase,
      'refresh_token': token,
      'space': base64Encode(await space.cipher.keyBytes()),
    };
    for (final e in values.entries) {
      await secrets.write(_secretKey(key, e.key), e.value);
    }
    return _add(
      Support(
        SupportConfig(
          key: key,
          account: c.copyWith(
            hostKeyFingerprint: fingerprint,
            spaceId: spaceId,
          ),
        ),
      ),
    );
  }

  /// Listes d'un service, pour choisir celle des tâches sans liste.
  Future<List<RemoteList>> listsOf(Support s) async {
    final known = await s.service!.lists();
    if (known.isNotEmpty) return known;
    await s.service!.identify();
    return s.service!.lists();
  }

  /// Change la liste du service qui reçoit les tâches sans liste.
  Future<void> setPreferredList(Support s, String? list) async {
    final c = s.config;
    final i = supports.indexOf(s);
    if (i < 0) return;
    await _saveCache(s);
    s.service?.close();
    final next = Support(
      SupportConfig(
        key: c.key,
        service: c.service,
        serverUrl: c.serverUrl,
        username: c.username,
        trustedCertificate: c.trustedCertificate,
        preferredList: list,
      ),
    )..lastSync = s.lastSync;
    await _open(next);
    supports[i] = next;
    await _save();
  }

  /// Déconnecte un support de cet appareil. Les tâches restent dans l'appli
  /// et sur le support.
  Future<void> remove(Support s) async {
    s.service?.close();
    await closeBackend(s.backend);
    supports.remove(s);
    await _save();
    await db.forgetSupport(s.key);
    for (final n in [
      'secret',
      'password',
      'private_key',
      'passphrase',
      'refresh_token',
      'space',
    ]) {
      await secrets.write(_secretKey(s.key, n), null);
    }
    if (await db.getMeta(_defaultKey) == s.key) {
      await db.setMeta(_defaultKey, null);
    }
    await _leftAlone();
    await _applyDefault();
  }

  Future<void> close() async {
    for (final s in supports) {
      s.service?.close();
      await closeBackend(s.backend);
    }
  }

  // ------------------------------------------------------------- Tâches

  /// Déplace une tâche vers [target] (`null` : stockage principal). Elle
  /// est retirée des autres supports. Renvoie la tâche, qui change
  /// d'identifiant en quittant un stockage supplémentaire.
  Future<Item> move(Item item, String? target) => state.batchUser(() async {
    final from = state.supportsOf(item.id);
    var moved = item;
    if (from.any((k) => k != target && _isStorage(k))) {
      // Dans l'ancien stockage, la tâche est supprimée : cette suppression
      // ne doit pas atteindre la copie qui continue ailleurs.
      moved = await state.cloneAndRemove(item);
    } else {
      for (final k in from) {
        if (k == target) continue;
        final r = state.refOf(k, item.id)!;
        await state.setRef(k, item.id, r.state, deleted: true);
      }
    }
    if (target != null && !state.supportsOf(moved.id).contains(target)) {
      await state.setRef(target, moved.id, RefState.claim);
    }
    UsageJournal.log('support', {
      'id': moved.id,
      'vers': target?.split(':').first ?? 'principal',
    });
    return moved;
  });

  static bool _isStorage(String key) =>
      ConnectorType.values.any((c) => key.startsWith('${c.name}:'));

  // --------------------------------------------------- Synchronisation

  /// Réserve la création des nouvelles tâches, avant l'envoi au stockage
  /// principal.
  Future<void> claim() async {
    for (final s in supports) {
      if (s.service != null) {
        await ServiceSync.claim(state, s.key, mirrorAll: mirrorAll);
      }
    }
  }

  /// Synchronise chaque support ; l'échec de l'un n'arrête pas les autres.
  /// Renvoie le nombre d'éléments envoyés et reçus.
  Future<(int, int)> sync() async {
    var sent = 0, received = 0;
    for (final s in supports.toList()) {
      final sw = Stopwatch()..start();
      try {
        if (s.service == null && s.backend == null) await _open(s);
        final (a, b) = s.service != null
            ? await _syncService(s)
            : await _syncStorage(s);
        sent += a;
        received += b;
        s.lastSync = DateTime.now();
        await db.setMeta(
          AppDatabase.supportMeta(s.key, 'last'),
          '${s.lastSync!.millisecondsSinceEpoch}',
        );
        UsageJournal.log('synchro', {
          'ok': s.lastError == null,
          'duree_ms': sw.elapsedMilliseconds,
          'envoyes': a,
          'recus': b,
          'stockage': s.key.split(':').first,
          'erreur': ?s.lastError,
        });
      } catch (e) {
        s.lastError = describeSyncError(e);
        UsageJournal.log('synchro', {
          'ok': false,
          'duree_ms': sw.elapsedMilliseconds,
          'erreur': s.lastError,
          'stockage': s.key.split(':').first,
        });
      }
    }
    return (sent, received);
  }

  Future<void> _saveCache(Support s) async {
    final service = s.service;
    if (service == null) return;
    await db.setMeta(AppDatabase.supportMeta(s.key, 'cache'), service.cache);
  }

  Future<(int, int)> _syncService(Support s) async {
    final ServiceReport r;
    try {
      r = await ServiceSync(
        db: db,
        state: state,
        service: s.service!,
        support: s.key,
        mirrorAll: mirrorAll,
        allowMassDeletion: s.allowMassDeletion,
      ).run();
    } finally {
      await _saveCache(s);
    }
    s.allowMassDeletion = false;
    s.heldDeletions = r.heldDeletions;
    s.lastError = r.heldDeletions > 0
        ? tr(
            '{n} tâches ont disparu de {label} d\'un coup. Elles sont gardées ici en attendant votre confirmation.',
            {'n': r.heldDeletions, 'label': s.config.label},
          )
        : r.failures.isEmpty
        ? null
        : tr('« {title} » non synchronisée : {error}', {
            'title': r.failures.keys.first,
            'error': describeSyncError(r.failures.values.first),
          });
    return (r.sent, r.received);
  }

  Future<(int, int)> _syncStorage(Support s) async {
    final mirror = mirrorAll;
    final key = s.key;
    final mine = <String>{};
    final lists = <String>{};
    if (!mirror) {
      for (final i in state.everyItem) {
        final r = state.refOf(key, i.id);
        if (r == null || r.deleted) continue;
        mine.add(i.id);
        if (i.listId != null) lists.add(i.listId!);
      }
    }
    final report = await SyncEngine(
      backend: s.backend!,
      db: db,
      cipher: s.cipher!,
      deviceId: state.deviceId,
      support: key,
      include: mirror
          ? null
          : (table, row) => switch (table) {
              'items' || 'suggestions' => mine.contains(row['id']),
              'lists' => lists.contains(row['id']),
              'links' =>
                mine.contains(row['a_id']) && mine.contains(row['b_id']),
              'deps' =>
                mine.contains(row['task_id']) &&
                    mine.contains(row['depends_on_id']),
              _ => false,
            },
      // Reçu de ce stockage en mode combiné : il y reste.
      onReceived: mirror
          ? null
          : (id) async {
              mine.add(id);
              if (state.refOf(key, id) == null && state.itemById(id) == null) {
                await state.batch(
                  () => state.setRef(key, id, RefState.live, remoteId: id),
                );
              }
            },
    ).run();
    await state.batch(state.reload);
    s.lastError = report.needsUpdate
        ? tr(
            'Un autre appareil utilise une version plus récente de l\'appli. Mettez à jour Tâches et mémos sur cet appareil pour recevoir ses modifications. Le reste est synchronisé normalement.',
          )
        : null;
    return (report.sent, report.received);
  }
}

/// Message lisible d'une erreur de synchronisation.
String describeSyncError(Object e) => switch (e) {
  StorageException(:final message) => message,
  SpaceException(:final message) => message,
  DecryptionException(:final message) => message,
  _ => tr('Erreur inattendue : {e}', {'e': e}),
};
