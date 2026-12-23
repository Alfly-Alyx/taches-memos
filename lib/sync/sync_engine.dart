import 'dart:typed_data';

import '../data/database.dart';

import 'package:taches_memos/l10n/tr.dart';

import '../storage/storage_backend.dart';
import 'crypto.dart';

/// Bilan d'une synchronisation.
class SyncReport {
  SyncReport({
    required this.sent,
    required this.received,
    required this.filesRead,
    this.unreadable = const [],
    this.needsUpdate = false,
  });

  /// Au moins un fichier vient d'un appareil qui a une version plus
  /// récente de l'appli : cet appareil doit être mis à jour pour le lire.
  final bool needsUpdate;

  /// Fichiers de journal illisibles (abîmés, incohérents), ignorés cette
  /// fois et réessayés à la synchronisation suivante.
  final List<String> unreadable;

  /// Enregistrements envoyés par cet appareil.
  final int sent;

  /// Enregistrements reçus et appliqués (plus récents que la version locale).
  final int received;

  /// Fichiers de journal lus.
  final int filesRead;

  @override
  String toString() =>
      'SyncReport(envoyés: $sent, reçus: $received, fichiers: $filesRead)';
}

/// Synchronisation par journaux de modifications, sans logique côté serveur.
///
/// Chaque appareil n'écrit que dans son propre dossier
/// `journaux/<appareil>/`, avec des fichiers numérotés et jamais modifiés.
/// Deux appareils n'écrivent donc jamais le même fichier, ce qui évite les
/// conflits d'écriture sur un simple espace de fichiers (SFTP, WebDAV…).
///
/// 1. Réception : lecture des fichiers des autres appareils non encore lus,
///    fusion enregistrement par enregistrement, champ par champ pour les
///    tâches et mémos (la version la plus récente
///    l'emporte).
/// 2. Envoi : les modifications locales non envoyées sont écrites dans un
///    nouveau fichier de journal chiffré.
class SyncEngine {
  SyncEngine({
    required this.backend,
    required this.db,
    required this.cipher,
    required this.deviceId,
    this.support,
    this.include,
    this.onReceived,
  });

  /// Clé d'un stockage supplémentaire (« combiné » ou « cloné ») ; `null` :
  /// stockage principal. Chaque stockage a son propre suivi de ce qui a été
  /// lu et envoyé.
  final String? support;

  /// Stockage supplémentaire : enregistrements qui le concernent (tous par
  /// défaut).
  final bool Function(String table, Map<String, Object?> row)? include;

  /// Stockage supplémentaire : appelé pour chaque élément reçu.
  final Future<void> Function(String itemId)? onReceived;

  String _key(String name) => support == null
      ? 'sync_$name'
      : AppDatabase.supportMeta(support!, 'sync_$name');

  final StorageBackend backend;
  final AppDatabase db;
  final SpaceCipher cipher;
  final String deviceId;

  static const journalDir = 'journaux';
  static const _format = 1;
  static final _journalPath = RegExp(
    r'^journaux/([0-9a-fA-F-]{8,64})/(\d{10})\.bin$',
  );

  static String journalPath(String device, int seq) =>
      '$journalDir/$device/${seq.toString().padLeft(10, '0')}.bin';

  Future<SyncReport> run() async {
    final (received, filesRead, unreadable, needsUpdate) = await _pull();
    final sent = await _push();
    await db.setMeta(
      _key('last_success'),
      DateTime.now().millisecondsSinceEpoch.toString(),
    );
    return SyncReport(
      sent: sent,
      received: received,
      filesRead: filesRead,
      unreadable: unreadable,
      needsUpdate: needsUpdate,
    );
  }

  /// Plus grand numéro de journal de cet appareil trouvé sur le serveur.
  int _ownMaxSeq = 0;

  Future<(int, int, List<String>, bool)> _pull() async {
    final byDevice = <String, List<(int, String)>>{};
    _ownMaxSeq = 0;
    for (final f in await backend.list(journalDir)) {
      final m = _journalPath.firstMatch(f.path);
      if (m == null) continue;
      final device = m.group(1)!;
      if (device == deviceId) {
        final seq = int.parse(m.group(2)!);
        if (seq > _ownMaxSeq) _ownMaxSeq = seq;
        continue;
      }
      byDevice.putIfAbsent(device, () => []).add((
        int.parse(m.group(2)!),
        f.path,
      ));
    }

    var applied = 0;
    var files = 0;
    final unreadable = <String>[];
    var needsUpdate = false;
    for (final entry in byDevice.entries) {
      final seenKey = _key('seen:${entry.key}');
      final failedKey = _key('failed:${entry.key}');
      var seen = int.tryParse(await db.getMeta(seenKey) ?? '') ?? 0;
      // Fichiers déjà trouvés illisibles : réessayés à chaque fois.
      final failed = {
        for (final v in (await db.getMeta(failedKey) ?? '').split(','))
          ?int.tryParse(v),
      };
      Future<void> saveFailed() => db.setMeta(
        failedKey,
        failed.isEmpty ? null : (failed.toList()..sort()).join(','),
      );
      final pending =
          entry.value
              .where((e) => e.$1 > seen || failed.contains(e.$1))
              .toList()
            ..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (seq, path) in pending) {
        var ok = false;
        try {
          final raw = await backend.read(path);
          // Fichier listé mais lu comme absent (FTPS répond 450, par
          // exemple) : à réessayer, comme un fichier illisible.
          if (raw != null) {
            applied += await _apply(raw, path, entry.key);
            files++;
            ok = true;
          }
        } on NewerVersionException {
          // Écrit par une version plus récente : réessayé après la mise à
          // jour de cet appareil, comme un fichier illisible.
          needsUpdate = true;
        } on Object catch (e) {
          // Un fichier abîmé ne doit pas bloquer les autres ni l'envoi.
          // Les erreurs d'accès au serveur, elles, arrêtent la synchro.
          if (e is StorageException) rethrow;
        }
        // L'échec est enregistré AVANT d'avancer le compteur des fichiers
        // lus : une coupure entre les deux ne fait pas oublier le fichier.
        if (ok ? failed.remove(seq) : failed.add(seq)) await saveFailed();
        if (!ok) unreadable.add(path);
        if (seq > seen) {
          seen = seq;
          await db.setMeta(seenKey, '$seen');
        }
      }
    }
    return (applied, files, unreadable, needsUpdate);
  }

  /// Applique un fichier de journal ; renvoie le nombre d'enregistrements
  /// appliqués. Lève une exception si le fichier est illisible.
  Future<int> _apply(Uint8List raw, String path, String device) async {
    final payload =
        await cipher.decryptJson(raw, path: path) as Map<String, dynamic>;
    if (payload['device'] != device) {
      throw FormatException(tr('Journal incohérent : {path}', {'path': path}));
    }
    final records = payload['records'] as Map<String, dynamic>;
    var applied = 0;
    for (final table in AppDatabase.syncedTables) {
      for (final row in (records[table] as List? ?? const [])) {
        final r = Map<String, Object?>.from(row as Map);
        final s = support;
        if (await db.mergeRemote(table, r, markDirty: s != null)) applied++;
        if (s != null) {
          await db.markReceived(s, table, r);
          if (table == 'items') await onReceived?.call(r['id'] as String);
        }
      }
    }
    return applied;
  }

  Future<int> _push() async {
    final s = support;
    final records = s == null
        ? await db.dirtyRecords()
        : await db.unsentRows(s, include ?? (_, _) => true);
    final count = records.values.fold<int>(0, (n, l) => n + l.length);
    if (count == 0) return 0;

    // Ne jamais réécrire un fichier déjà publié, même si l'enregistrement du
    // compteur local a échoué : un autre appareil l'a peut-être déjà lu.
    final stored = int.tryParse(await db.getMeta(_key('next_seq')) ?? '') ?? 1;
    final seq = stored > _ownMaxSeq ? stored : _ownMaxSeq + 1;
    final path = journalPath(deviceId, seq);
    final data = await cipher.encryptJson({
      'format': _format,
      'device': deviceId,
      'seq': seq,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'records': records,
    }, path: path);
    await backend.write(path, data);
    await db.setMeta(_key('next_seq'), '${seq + 1}');

    for (final entry in records.entries) {
      for (final row in entry.value) {
        if (s != null) {
          await db.markSent(s, entry.key, row);
        } else {
          await db.clearDirty(
            entry.key,
            row['id'] as String,
            row['updated_at'] as int,
          );
        }
      }
    }
    return count;
  }
}
