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
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/ai/embedded_engine.dart';
import 'package:taches_memos/ai/model_manager.dart';
import 'package:taches_memos/model/models.dart';

void main() {
  final env = Platform.environment;
  final lib = env['LLAMA_EMBARQUE_LIB'];
  final dir = env['MODELE_DIR'];

  test(
    'mesures de l\'IA intégrée',
    () async {
      final out = StringBuffer();
      void log(String s) {
        out.writeln(s);
        // ignore: avoid_print
        print(s);
      }

      String sec(Duration d) =>
          (d.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',');
      String mo(int b) => '${(b / 1e6).round()} Mo';

      log('Mesure de l\'IA intégrée — ${DateTime.now()}');
      log(
        'Machine : ${Platform.localHostname}, ${Platform.operatingSystem} '
        '${Platform.operatingSystemVersion}, '
        '${Platform.numberOfProcessors} processeurs logiques',
      );

      // 1. Modèle (téléchargé s'il manque, comme au premier lancement).
      final models = ModelManager(directory: Directory(dir!));
      await models.init();
      if (!models.isReady) {
        log('Téléchargement du modèle ${models.spec.label}…');
        final sw = Stopwatch()..start();
        var last = -1;
        models.addListener(() {
          final pc = (models.progress * 100).floor();
          if (pc ~/ 10 != last ~/ 10) {
            last = pc;
            // ignore: avoid_print
            print('  $pc % (${mo(models.received)})');
          }
        });
        while (!models.isReady) {
          await models.download();
          if (models.status == ModelStatus.failed) {
            fail('Téléchargement impossible : ${models.error}');
          }
          if (!models.isReady) {
            await Future<void>.delayed(const Duration(seconds: 5));
          }
        }
        log(
          'Téléchargement : ${mo(models.expectedBytes)} en ${sec(sw.elapsed)} s',
        );
      }
      log('Modèle : ${models.path} (${mo(File(models.path).lengthSync())})');

      // 2. Chargement.
      final threads = int.tryParse(env['MESURE_FILS'] ?? '');
      final engine = EmbeddedEngine(
        modelPath: models.path,
        threads: threads,
        libraryPath: lib,
      );
      final rssBefore = ProcessInfo.currentRss;
      await engine.check();
      log(
        'Moteur : llama.cpp ${engine.llamaVersion}, fils : '
        '${threads ?? EmbeddedEngine.defaultThreads(Platform.numberOfProcessors)}',
      );
      log('Chargement du modèle : ${sec(engine.lastLoadTime!)} s');
      log(
        'Mémoire : ${mo(rssBefore)} avant, ${mo(ProcessInfo.currentRss)} '
        'modèle chargé',
      );

      // 3. Actions de l'assistant, chacune deux fois.
      final now = DateTime.now().millisecondsSinceEpoch;
      Item task(String title, {String body = ''}) => Item(
        id: 'm$title'.hashCode.toString(),
        kind: ItemKind.task,
        title: title,
        body: body,
        createdAt: now,
        updatedAt: now,
        updatedBy: 'mesure',
      );
      final t1 = task(
        'Préparer la réunion de lundi avec le fournisseur',
        body: 'Relire le devis, lister les questions, réserver la salle.',
      );
      final t2 = task('Commander les pièces pour la porte du garage');
      final t3 = task('Réparer la porte du garage');
      final importText = [
        'Compte rendu de la réunion du 3 décembre.',
        'Paul doit envoyer le devis corrigé avant vendredi.',
        'Il faut réserver la salle pour la formation du 15.',
        'Penser à appeler le plombier pour la fuite (urgent).',
        'Idée : regrouper les commandes de fournitures chaque mois.',
        'Le code de la porte du local est 4512.',
        'Acheter des ampoules et des piles.',
        'Relancer le client Martin sur la facture impayée.',
      ].join('\n');
      final a = Assistant(engine);
      final today = DateTime.now();
      final actions = <String, Future<Object?> Function()>{
        'Suggestion (échéance, importance, durée)': () =>
            a.suggest(t1, [t1, t2, t3], today),
        'Reformuler un titre': () => a.rephrase(t2),
        'Scinder en étapes': () => a.split(t1),
        'Analyser un texte importé (8 lignes)': () =>
            a.detect(importText, today),
      };
      var peak = ProcessInfo.currentRss;
      for (final e in actions.entries) {
        for (var run = 1; run <= 2; run++) {
          final sw = Stopwatch()..start();
          String note;
          try {
            await e.value();
            note = 'ok';
          } catch (err) {
            note = 'erreur : $err';
          }
          final s = engine.lastStats;
          peak = ProcessInfo.currentRss > peak ? ProcessInfo.currentRss : peak;
          log(
            '${e.key} (essai $run) : ${sec(sw.elapsed)} s'
            '${s == null ? '' : ' — invite ${s.promptTokens} jetons '
                      '(${s.promptTokensPerSecond.toStringAsFixed(0)}/s), '
                      'réponse ${s.generatedTokens} jetons '
                      '(${s.tokensPerSecond.toStringAsFixed(1)}/s)'} — $note',
          );
        }
      }
      log('Mémoire maximale du processus : ${mo(ProcessInfo.maxRss)}');
      await engine.unload();
      log('Mémoire après déchargement : ${mo(ProcessInfo.currentRss)}');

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
