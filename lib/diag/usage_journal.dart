import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Journal d'utilisation tenu par l'appli elle-même (demande d'Alyx,
/// 11/12/2026) : les statistiques d'Android sont remises à zéro par une
/// charge complète ou un redémarrage, ce journal non.
///
/// Un événement par ligne (JSON) : coût des analyses par l'IA, propositions
/// de l'IA et corrections de l'utilisateur (titres compris, demande
/// d'Alyx : « version de test, on peut y inclure ce que l'on veut »),
/// actions, écrans, erreurs, démarrage, fluidité, synchronisations. Le
/// fichier reste sur l'appareil (rien n'est envoyé) ; il repart à zéro quand
/// la version de l'appli change, ou quand il est effacé après lecture
/// (adb). Taille plafonnée : au-delà, la moitié la plus ancienne est
/// retirée.
///
/// Android : `/sdcard/Android/data/fr.alyx.taches_memos/files/journal/`
/// (lisible par adb). Windows : dossier de données de l'appli, `journal\`.
class UsageJournal {
  UsageJournal._(this.file, this.version, this.maxBytes, this._now);

  static const fileName = 'utilisation.jsonl';
  static const _versionFile = 'version.txt';
  static const _channel = MethodChannel('fr.alyx.taches_memos/diagnostic');

  final File file;
  final String version;
  final int maxBytes;
  final DateTime Function() _now;
  Future<void> _pending = Future.value();

  static UsageJournal? _current;

  /// Journal ouvert par l'appli (`null` dans la plupart des tests).
  static UsageJournal? get current => _current;

  /// Ouvre (ou crée) le journal dans [dir]. Une autre version que celle
  /// du journal existant le remet à zéro.
  static Future<UsageJournal> open(
    Directory dir, {
    required String version,
    int maxBytes = 50 << 20,
    @visibleForTesting DateTime Function()? clock,
  }) async {
    await dir.create(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    final vfile = File('${dir.path}${Platform.pathSeparator}$_versionFile');
    String? old;
    try {
      old = (await vfile.readAsString()).trim();
    } catch (_) {}
    if (old != version) {
      if (await file.exists()) await file.delete();
      await vfile.writeAsString(version);
    }
    return _current = UsageJournal._(
      file,
      version,
      maxBytes,
      clock ?? DateTime.now,
    );
  }

  /// Ferme le journal courant (tests).
  @visibleForTesting
  static Future<void> closeCurrent() async {
    await _current?.flush();
    _current = null;
  }

  /// Ajoute un événement. Sans journal ouvert, ne fait rien ; une erreur
  /// d'écriture est ignorée (le journal ne doit jamais gêner l'appli).
  static void log(String event, [Map<String, Object?> data = const {}]) =>
      _current?._add(event, data);

  /// Comme [log], avec l'état de l'appareil : processeur utilisé par
  /// l'appli, mémoire, et sur Android batterie, température, courant,
  /// état thermique, écran.
  static Future<void> logDevice(
    String event, [
    Map<String, Object?> data = const {},
  ]) async {
    final j = _current;
    if (j == null) return;
    final snap = await deviceSnapshot();
    j._add(event, {...data, ...snap});
  }

  /// Attend la fin des écritures en cours.
  Future<void> flush() => _pending;

  void _add(String event, Map<String, Object?> data) {
    final line = jsonEncode({'t': _stamp(_now()), 'e': event, ...data});
    _pending = _pending.then((_) => _append(line)).catchError((_) {});
  }

  Future<void> _append(String line) async {
    await file.writeAsString('$line\n', mode: FileMode.append);
    if (await file.length() > maxBytes) await _trim();
  }

  /// Garde la moitié la plus récente, en lignes entières.
  Future<void> _trim() async {
    final bytes = await file.readAsBytes();
    var cut = bytes.length - maxBytes ~/ 2;
    while (cut < bytes.length && bytes[cut] != 0x0A) {
      cut++;
    }
    await file.writeAsBytes(
      cut + 1 >= bytes.length ? const <int>[] : bytes.sublist(cut + 1),
    );
  }

  /// Heure locale avec son décalage, à la milliseconde
  /// (2026-12-11T18:40:12.345+01:00).
  static String _stamp(DateTime d) {
    final o = d.timeZoneOffset;
    final sign = o.isNegative ? '-' : '+';
    final m = o.inMinutes.abs();
    String two(int v) => v.toString().padLeft(2, '0');
    final local = d.isUtc ? d.toLocal() : d;
    return '${local.toIso8601String()}$sign${two(m ~/ 60)}:${two(m % 60)}';
  }

  /// Temps processeur consommé par l'appli depuis son lancement, en ms
  /// (Android et Linux : `/proc/self/stat`) ; `null` ailleurs.
  static int? cpuMs() {
    if (!Platform.isAndroid && !Platform.isLinux) return null;
    try {
      return parseProcStatCpuMs(File('/proc/self/stat').readAsStringSync());
    } catch (_) {
      return null;
    }
  }

  /// utime + stime (champs 14 et 15 de `/proc/self/stat`, en tops de
  /// 10 ms) convertis en millisecondes.
  @visibleForTesting
  static int? parseProcStatCpuMs(String stat) {
    final end = stat.lastIndexOf(')');
    if (end < 0) return null;
    final f = stat.substring(end + 2).split(' ');
    if (f.length < 13) return null;
    final user = int.tryParse(f[11]);
    final system = int.tryParse(f[12]);
    if (user == null || system == null) return null;
    return (user + system) * 10;
  }

  /// État de l'appareil, pour [logDevice].
  static Future<Map<String, Object?>> deviceSnapshot() async {
    final r = <String, Object?>{
      'cpu_ms': cpuMs(),
      'rss_mo': ProcessInfo.currentRss ~/ (1 << 20),
    };
    if (Platform.isAndroid) {
      try {
        final m = await _channel.invokeMapMethod<String, Object?>('etat');
        if (m != null) r.addAll(m);
      } catch (_) {}
    }
    r.removeWhere((_, v) => v == null);
    return r;
  }
}

/// Écrans ouverts et fermés (routes nommées), pour le journal.
class JournalNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final name = route.settings.name;
    if (name != null && name != '/') {
      UsageJournal.log('ecran', {'nom': name, 'action': 'ouvert'});
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final name = route.settings.name;
    if (name != null && name != '/') {
      UsageJournal.log('ecran', {'nom': name, 'action': 'ferme'});
    }
  }
}

/// Fluidité de l'affichage : images affichées et images lentes (plus de
/// 33 ms, soit moins de 30 images/s), relevées puis remises à zéro.
class FrameStats {
  FrameStats._();

  static int _frames = 0;
  static int _slow = 0;
  static int _worstMs = 0;
  static bool _started = false;

  static void start() {
    if (_started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final t in timings) {
        final ms = t.totalSpan.inMilliseconds;
        _frames++;
        if (ms > 33) _slow++;
        if (ms > _worstMs) _worstMs = ms;
      }
    });
  }

  /// Chiffres depuis le dernier relevé, puis remise à zéro.
  static Map<String, Object?> take() {
    final r = {
      'images': _frames,
      'images_lentes': _slow,
      'pire_image_ms': _worstMs,
    };
    _frames = 0;
    _slow = 0;
    _worstMs = 0;
    return r;
  }
}
