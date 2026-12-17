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
  });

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
///    fusion enregistrement par enregistrement (la version la plus récente
///    l'emporte).
/// 2. Envoi : les modifications locales non envoyées sont écrites dans un
///    nouveau fichier de journal chiffré.
class SyncEngine {
  SyncEngine({
    required this.backend,
    required this.db,
    required this.cipher,
    required this.deviceId,
  });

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
    final (received, filesRead) = await _pull();
    final sent = await _push();
    await db.setMeta(
      'sync_last_success',
      DateTime.now().millisecondsSinceEpoch.toString(),
    );
    return SyncReport(sent: sent, received: received, filesRead: filesRead);
  }

  /// Plus grand numéro de journal de cet appareil trouvé sur le serveur.
  int _ownMaxSeq = 0;

  Future<(int, int)> _pull() async {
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
    for (final entry in byDevice.entries) {
      final seenKey = 'sync_seen:${entry.key}';
      var seen = int.tryParse(await db.getMeta(seenKey) ?? '') ?? 0;
      final pending = entry.value.where((e) => e.$1 > seen).toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (seq, path) in pending) {
        final raw = await backend.read(path);
        if (raw == null) continue;
        final payload =
            await cipher.decryptJson(raw, path: path) as Map<String, dynamic>;
        if (payload['device'] != entry.key) {
          throw FormatException(
            tr('Journal incohérent : {path}', {'path': path}),
          );
        }
        final records = payload['records'] as Map<String, dynamic>;
        for (final table in AppDatabase.syncedTables) {
          for (final row in (records[table] as List? ?? const [])) {
            if (await db.mergeRemote(
              table,
              Map<String, Object?>.from(row as Map),
            )) {
              applied++;
            }
          }
        }
        files++;
        seen = seq;
        await db.setMeta(seenKey, '$seen');
      }
    }
    return (applied, files);
  }

  Future<int> _push() async {
    final records = await db.dirtyRecords();
    final count = records.values.fold<int>(0, (n, l) => n + l.length);
    if (count == 0) return 0;

    // Ne jamais réécrire un fichier déjà publié, même si l'enregistrement du
    // compteur local a échoué : un autre appareil l'a peut-être déjà lu.
    final stored = int.tryParse(await db.getMeta('sync_next_seq') ?? '') ?? 1;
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
    await db.setMeta('sync_next_seq', '${seq + 1}');

    for (final entry in records.entries) {
      for (final row in entry.value) {
        await db.clearDirty(
          entry.key,
          row['id'] as String,
          row['updated_at'] as int,
        );
      }
    }
    return count;
  }
}
