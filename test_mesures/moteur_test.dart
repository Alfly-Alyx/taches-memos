// Essai du moteur d'IA compilé, avec n'importe quel modèle .gguf :
// chargement, puis réponse contrainte par une grammaire.
//
//   LLAMA_EMBARQUE_LIB=… MODELE_GGUF=… flutter test test_mesures/moteur_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:llama_embarque/llama_embarque.dart';

void main() {
  final modele = Platform.environment['MODELE_GGUF'];

  test(
    'chargement et réponse',
    () {
      final moteur = LlamaEmbarque.open();
      final m = moteur.load(modele!, contextSize: 1024, threads: 3);
      try {
        final texte = moteur.generate(
          m,
          system: 'Tu réponds en JSON.',
          user: 'Le pain est-il un aliment ?',
          grammar: 'root ::= "{\\"reponse\\":" ("true" | "false") "}"',
          maxTokens: 32,
        );
        // ignore: avoid_print
        print('MOTEUR ${moteur.version} : $texte');
        expect(texte, matches(r'^\{"reponse":(true|false)\}$'));
      } finally {
        moteur.unload(m);
      }
    },
    skip: modele == null ? 'MODELE_GGUF non défini' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
