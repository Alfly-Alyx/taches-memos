// Mesure de l'IA intégrée sur un PC, sans interface (ni contrôle d'écran) :
// téléchargement du modèle, chargement, temps de réponse, vitesse, mémoire.
//
//   flutter test test_mesures/mesure_ia_test.dart
//
// Variables d'environnement :
//   LLAMA_EMBARQUE_LIB  bibliothèque du moteur compilée avec l'appli
//                       (Windows : build\windows\x64\runner\Release\llama_embarque.dll)
//   MODELE_DIR          dossier du modèle ; celui de l'appli pour qu'elle le
//                       retrouve ensuite (Windows :
//                       %APPDATA%\fr.alyx\taches_memos\ia)
//   MESURE_FILS         fils de calcul (facultatif : automatique)
//   MESURE_SORTIE       fichier de résultats (facultatif : mesure_ia.txt)
//
// Sur un téléphone : integration_test/ia_appareil_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'mesure_commune.dart';

void main() {
  final env = Platform.environment;
  final lib = env['LLAMA_EMBARQUE_LIB'];
  final dir = env['MODELE_DIR'];

  test(
    'mesures de l\'IA intégrée',
    () async {
      final out = StringBuffer();
      await mesurerIa(
        modelDir: dir!,
        libraryPath: lib,
        threads: int.tryParse(env['MESURE_FILS'] ?? ''),
        log: (s) {
          out.writeln(s);
          // ignore: avoid_print
          print(s);
        },
      );
      final file = File(env['MESURE_SORTIE'] ?? 'mesure_ia.txt');
      await file.writeAsString(out.toString());
      // ignore: avoid_print
      print('Résultats écrits dans ${file.absolute.path}');
    },
    skip: lib == null || dir == null
        ? 'LLAMA_EMBARQUE_LIB et MODELE_DIR non définis'
        : null,
    timeout: const Timeout(Duration(hours: 2)),
  );
}
