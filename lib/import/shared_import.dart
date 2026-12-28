import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Contenu partagé vers l'appli depuis une autre appli Android
/// (« Partager », « Ouvrir avec ») : texte et fichiers copiés dans le cache.
/// Sous Windows (« Ouvrir avec ») : chemins des fichiers eux-mêmes.
class SharedContent {
  SharedContent({this.text, this.files = const []});

  final String? text;
  final List<String> files;

  bool get isEmpty => (text == null || text!.trim().isEmpty) && files.isEmpty;
}

/// Réception des partages d'Android et des fichiers ouverts avec l'appli
/// sous Windows. Ailleurs : rien.
class SharedImport {
  static const _channel = MethodChannel('fr.alyx.taches_memos/partage');
  static final _incoming = StreamController<SharedContent>.broadcast();
  static bool _listening = false;

  static bool get _supported => Platform.isAndroid || Platform.isWindows;

  /// Partages reçus pendant que l'appli est ouverte.
  static Stream<SharedContent> get incoming {
    if (!_listening && _supported) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'nouveau') return;
        final c = await take();
        if (c != null) _incoming.add(c);
      });
    }
    return _incoming.stream;
  }

  /// Partage en attente (appli lancée par un partage), ou `null`.
  static Future<SharedContent?> take() async {
    if (!_supported) return null;
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>('recuperer');
      if (m == null) return null;
      final c = SharedContent(
        text: m['texte'] as String?,
        files: [for (final f in (m['fichiers'] as List? ?? const [])) '$f'],
      );
      return c.isEmpty ? null : c;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
