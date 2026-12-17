import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:taches_memos/l10n/tr.dart';

/// Ce que demande l'IA intégrée sur téléphone, vérifié AVANT de télécharger
/// le modèle (2,7 Go) et avant de le charger : l'appli s'installe et
/// fonctionne partout (tâches, mémos, synchro), seule l'IA est refusée,
/// avec la raison.
///
/// - Processeur 64 bits (arm64) : un processus 32 bits ne peut pas adresser
///   le modèle, et la bibliothèque de calcul n'existe qu'en 64 bits.
/// - Instructions ARMv8.2 « dotprod » et « fp16 » (Cortex-A55/A75 et plus
///   récents, depuis 2018) : llama_embarque est compilé avec (voir
///   packages/llama_embarque/src/CMakeLists.txt).
/// - Mémoire vive : le modèle occupe 3,3 Go sur un Pixel 8 ; il faut un
///   téléphone de 6 Go. Le noyau en annonce moins que la capacité vendue
///   (5,3 à 5,7 Go pour 6 Go, environ 3,6 Go pour 4 Go) : seuil à 4,5 Go.
class DeviceSupport {
  DeviceSupport._();

  /// Mémoire annoncée par le noyau (MemTotal) en dessous de laquelle l'IA
  /// est refusée.
  static const minMemTotalKb = 4718592; // 4,5 Gio

  /// Capacité conseillée, affichée dans le message.
  static const requiredGb = 6;

  static String? _cached;
  static bool _checked = false;

  /// Remplace la vérification (tests).
  @visibleForTesting
  static String? Function()? override;

  /// Raison pour laquelle l'IA intégrée ne peut pas tourner sur cet
  /// appareil, ou null si elle le peut (ou si on ne sait pas le dire).
  static String? aiUnsupportedReason() {
    final o = override;
    if (o != null) return o();
    if (_checked) return _cached;
    _checked = true;
    if (!Platform.isAndroid) return _cached = null;
    return _cached = check(
      abi: Abi.current(),
      cpuinfo: _read('/proc/cpuinfo'),
      meminfo: _read('/proc/meminfo'),
    );
  }

  static String? _read(String path) {
    try {
      return File(path).readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  /// Vérification pure (testable). Un fichier illisible ne bloque pas.
  static String? check({required Abi abi, String? cpuinfo, String? meminfo}) {
    if (abi == Abi.androidArm || abi == Abi.androidIA32) {
      return tr(
        'Processeur ou système 32 bits : l\'IA intégrée demande un téléphone 64 bits. Les tâches et les mémos fonctionnent normalement.',
      );
    }
    if (abi == Abi.androidArm64 && cpuinfo != null) {
      final features = _cpuFeatures(cpuinfo);
      if (features != null &&
          (!features.contains('asimddp') || !features.contains('asimdhp'))) {
        return tr(
          'Processeur trop ancien pour l\'IA intégrée (il faut un processeur ARMv8.2 avec les instructions dotprod et fp16, téléphones sortis depuis 2018 environ). Les tâches et les mémos fonctionnent normalement.',
        );
      }
    }
    final kb = memTotalKb(meminfo);
    if (kb != null && kb < minMemTotalKb) {
      // Capacité vendue approximative : arrondi au Go supérieur.
      final gb = (kb / (1024 * 1024)).ceil();
      return tr(
        'Mémoire vive insuffisante pour l\'IA intégrée : environ {v} Go sur ce téléphone, il en faut {n}. Les tâches et les mémos fonctionnent normalement.',
        {'v': gb, 'n': requiredGb},
      );
    }
    return null;
  }

  /// Instructions communes à tous les cœurs (lignes « Features »), ou null
  /// s'il n'y en a pas.
  static Set<String>? _cpuFeatures(String cpuinfo) {
    Set<String>? common;
    for (final line in cpuinfo.split('\n')) {
      final i = line.indexOf(':');
      if (i < 0 || line.substring(0, i).trim() != 'Features') continue;
      final f = line.substring(i + 1).trim().split(RegExp(r'\s+')).toSet();
      common = common == null ? f : common.intersection(f);
    }
    return common;
  }

  /// MemTotal de /proc/meminfo, en Kio.
  static int? memTotalKb(String? meminfo) {
    if (meminfo == null) return null;
    final m = RegExp(
      r'^MemTotal:\s+(\d+)',
      multiLine: true,
    ).firstMatch(meminfo);
    return m == null ? null : int.tryParse(m[1]!);
  }
}
