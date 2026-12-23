// Banc de qualité sans interface, sur un modèle déjà présent :
//
//   BANC_MODELE=chemin.gguf LLAMA_EMBARQUE_LIB=... flutter test test_mesures/banc_test.dart
//
// Sur les appareils réels : test_mesures/banc_main.dart (télécharge et
// compare plusieurs modèles).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/ai/embedded_engine.dart';
import 'package:taches_memos/l10n/tr.dart';

import 'banc_qualite.dart';

void main() {
  final env = Platform.environment;
  final modele = env['BANC_MODELE'];
  AppLanguage.set('fr');

  test(
    'banc de qualité',
    () async {
      final engine = EmbeddedEngine(
        modelPath: modele!,
        libraryPath: env['LLAMA_EMBARQUE_LIB'],
      );
      await engine.check();
      final cats = env['BANC_CATEGORIES'];
      // Quelques cas seulement : BANC_CAS=C3,J2
      final ids = env['BANC_CAS']?.split(',');
      final res = await jouerBanc(
        Assistant(engine),
        cas: ids != null
            ? casDuBanc.where((c) => ids.contains(c.id)).toList()
            : cats == null || cats.isEmpty
            ? null
            : casDuBanc
                  .where((c) => cats.split(',').contains(c.categorie))
                  .toList(),
        jetons: () => engine.lastStats?.generatedTokens,
        apres: (r) {
          // ignore: avoid_print
          print(
            '${r.id} ${(r.score * 100).round()} % ${r.ms} ms '
            '${r.erreur ?? ''}\n  ${r.reponse.replaceAll('\n', '\n  ')}',
          );
        },
      );
      await engine.unload();
      // ignore: avoid_print
      print(scores(res));
      final sortie = env['BANC_SORTIE'];
      if (sortie != null) {
        File(sortie).writeAsStringSync(
          const JsonEncoder.withIndent(' ')
              .convert([for (final r in res) r.toJson()]),
        );
      }
    },
    skip: modele == null ? 'BANC_MODELE non défini' : null,
    timeout: const Timeout(Duration(hours: 2)),
  );
}
