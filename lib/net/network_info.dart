import 'dart:io';

import 'package:flutter/services.dart';

/// Type de connexion, pour ne pas télécharger de gros fichiers sur un
/// forfait mobile sans l'accord de l'utilisateur.
class NetworkInfo {
  static const _channel = MethodChannel('fr.alyx.taches_memos/reseau');

  /// Vrai si la connexion active est facturée au volume (données mobiles,
  /// partage de connexion) ou absente. Sous Windows : si la connexion y est
  /// marquée « limitée ».
  static Future<bool> isMetered() async {
    if (!Platform.isAndroid && !Platform.isWindows) return false;
    try {
      return await _channel.invokeMethod<bool>('limitee') ?? true;
    } catch (_) {
      // Dans le doute, sur téléphone, pas de téléchargement automatique : le bouton
      // « Télécharger » reste disponible.
      return Platform.isAndroid;
    }
  }
}
