// Banc de comparaison des modèles d'IA, compilé à part de l'appli (même
// identifiant, même dossier de données) :
//
//   flutter build windows --release -t test_mesures/banc_main.dart
//   flutter build apk --release -t test_mesures/banc_main.dart
//
// Pour chaque modèle : trouve le fichier GGUF Q4_K_M sur Hugging Face, le
// télécharge (dossier ia/banc, sauf le modèle actuel déjà dans ia/), le
// charge, joue les cas de banc_qualite.dart, note le temps, la vitesse et
// la mémoire, puis le décharge et supprime le fichier téléchargé (sauf
// --dart-define=BANC_GARDER=1). Les résultats de chaque modèle sont écrits
// dès qu'il est fini (banc/<modèle>.json) : relancé après un arrêt, le
// programme reprend au modèle suivant. Résumé : banc/resume.txt. Lignes
// « BANC » dans le journal (adb logcat sur Android). Sous Windows, le
// programme se ferme à la fin.
//
// Choix des modèles : --dart-define=BANC_MODELES=qwen35-2b,gemma4-e2b
// Tout refaire : --dart-define=BANC_REFAIRE=true
// Température du tirage : --dart-define=BANC_TEMPERATURE=0 (défaut : celle
// de l'appli) ; plusieurs, jouées l'une après l'autre : BANC_TEMPERATURE=0,0.2
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:taches_memos/ai/assistant.dart';
import 'package:taches_memos/ai/embedded_engine.dart';
import 'package:taches_memos/ai/model_manager.dart';

import 'banc_qualite.dart';
import 'mesure_commune.dart' show sec, mo;

class ModeleBanc {
  const ModeleBanc(this.id, this.label, this.licence, this.depots, {this.spec});
  final String id;
  final String label;
  final String licence;

  /// Dépôts Hugging Face essayés dans l'ordre ; puis une recherche.
  final List<String> depots;

  /// Fichier connu d'avance (modèle actuel de l'appli).
  final ModelSpec? spec;
}

const modelesDuBanc = [
  ModeleBanc('qwen35-2b', 'Qwen3.5 2B', 'Apache-2.0', [
    'unsloth/Qwen3.5-2B-GGUF',
    'Qwen/Qwen3.5-2B-GGUF',
    'ggml-org/Qwen3.5-2B-GGUF',
    'bartowski/Qwen_Qwen3.5-2B-GGUF',
  ]),
  ModeleBanc('gemma4-e2b', 'Gemma 4 E2B', 'Apache-2.0', [
    'unsloth/gemma-4-E2B-it-GGUF',
    'ggml-org/gemma-4-E2B-it-GGUF',
    'google/gemma-4-E2B-it-GGUF',
    'bartowski/google_gemma-4-E2B-it-GGUF',
  ]),
  ModeleBanc(
    'qwen25-3b',
    'Qwen2.5 3B (actuel)',
    'Qwen Research (non commerciale)',
    [],
    spec: ModelSpec.qwen3b,
  ),
  // Modèle actuel de l'appli : le fichier déjà téléchargé dans ia/ sert.
  ModeleBanc(
    'qwen35-4b',
    'Qwen3.5 4B (actuel)',
    'Apache-2.0',
    [],
    spec: ModelSpec.qwen35_4b,
  ),
  ModeleBanc('gemma4-e4b', 'Gemma 4 E4B', 'Apache-2.0', [
    'unsloth/gemma-4-E4B-it-GGUF',
    'ggml-org/gemma-4-E4B-it-GGUF',
    'google/gemma-4-E4B-it-GGUF',
    'bartowski/google_gemma-4-E4B-it-GGUF',
  ]),
];

const _choix = String.fromEnvironment('BANC_MODELES');
const _garder = bool.fromEnvironment('BANC_GARDER');
const _refaire = bool.fromEnvironment('BANC_REFAIRE');
const _temperature = String.fromEnvironment('BANC_TEMPERATURE');

/// Catégories à jouer, séparées par des virgules (ex. « Suggestion,Étapes ») ;
/// vide = toutes.
const _categories = String.fromEnvironment('BANC_CATEGORIES');

List<Cas>? get _casChoisis => _categories.isEmpty
    ? null
    : casDuBanc
          .where((c) => _categories.split(',').contains(c.categorie))
          .toList();

final _hub = Uri.parse('https://huggingface.co');

Future<Object?> _json(HttpClient c, Uri u) async {
  final req = await c.getUrl(u);
  final res = await req.close().timeout(const Duration(seconds: 30));
  final body = await res.transform(utf8.decoder).join();
  if (res.statusCode != 200) {
    throw HttpException('code ${res.statusCode} pour $u');
  }
  return jsonDecode(body);
}

/// Fichier GGUF quantifié Q4_K_M (sinon Q4_K_S, Q4_0) d'un dépôt, hors
/// projecteur d'images (mmproj).
Future<(String, int)?> _fichierQ4(HttpClient c, String depot) async {
  Object? arbre;
  try {
    arbre = await _json(c, _hub.resolve('/api/models/$depot/tree/main'));
  } catch (_) {
    return null;
  }
  final fichiers = <String, int>{};
  for (final f in arbre as List) {
    final m = f as Map<String, dynamic>;
    final chemin = m['path'] as String;
    if (m['type'] != 'file' || !chemin.toLowerCase().endsWith('.gguf')) {
      continue;
    }
    if (chemin.toLowerCase().contains('mmproj')) continue;
    final lfs = m['lfs'] as Map<String, dynamic>?;
    fichiers[chemin] = (lfs?['size'] ?? m['size']) as int;
  }
  for (final q in ['q4_k_m', 'q4_k_s', 'q4_0']) {
    for (final e in fichiers.entries) {
      if (e.key.toLowerCase().contains(q)) return (e.key, e.value);
    }
  }
  return null;
}

Future<ModelSpec> _trouver(ModeleBanc m, void Function(String) log) async {
  if (m.spec != null) return m.spec!;
  final c = HttpClient();
  try {
    final depots = [...m.depots];
    try {
      final nom = m.depots.first.split('/').last.replaceAll('-GGUF', '');
      final r = await _json(
        c,
        _hub.resolve(
          '/api/models?search=${Uri.encodeQueryComponent(nom)}'
          '&filter=gguf&sort=downloads&limit=8',
        ),
      );
      for (final x in r as List) {
        final id = (x as Map<String, dynamic>)['id'] as String;
        if (!depots.contains(id)) depots.add(id);
      }
    } catch (_) {}
    for (final d in depots) {
      final f = await _fichierQ4(c, d);
      if (f != null) {
        log('  fichier : $d / ${f.$1} (${mo(f.$2)})');
        return ModelSpec(
          label: m.label,
          repo: d,
          file: f.$1,
          approxBytes: f.$2,
        );
      }
    }
    throw StateError('Aucun fichier GGUF Q4 trouvé pour ${m.label}.');
  } finally {
    c.close(force: true);
  }
}

Future<void> _telecharger(ModelManager mm, void Function(String) log) async {
  await mm.init();
  if (mm.isReady) return;
  final sw = Stopwatch()..start();
  var last = -1;
  void suivre() {
    final pc = (mm.progress * 100).floor();
    if (pc ~/ 20 != last ~/ 20) {
      last = pc;
      log('  téléchargement $pc % (${mo(mm.received)})');
    }
  }

  mm.addListener(suivre);
  var echecs = 0;
  while (!mm.isReady) {
    await mm.download();
    if (mm.status == ModelStatus.failed) {
      if (++echecs >= 3) {
        throw StateError('Téléchargement impossible : ${mm.error}');
      }
    }
    if (!mm.isReady) await Future<void>.delayed(const Duration(seconds: 5));
  }
  mm.removeListener(suivre);
  log('  téléchargé : ${mo(mm.expectedBytes)} en ${sec(sw.elapsed)} s');
}

Future<Map<String, Object?>> _passer(
  ModeleBanc m,
  String dossier,
  void Function(String) log,
) async {
  log('=== ${m.label} — ${DateTime.now()}');
  final spec = await _trouver(m, log);
  final dir = m.spec != null
      ? p.join(dossier, 'ia')
      : p.join(dossier, 'ia', 'banc');
  final mm = ModelManager(directory: Directory(dir), spec: spec);
  await _telecharger(mm, log);
  final taille = await File(mm.path).length();

  final engine = EmbeddedEngine(modelPath: mm.path);
  final rssAvant = ProcessInfo.currentRss;
  var pic = rssAvant;
  final echantillon = Timer.periodic(const Duration(milliseconds: 250), (_) {
    final r = ProcessInfo.currentRss;
    if (r > pic) pic = r;
  });
  try {
    await engine.check();
    final rssCharge = ProcessInfo.currentRss;
    log(
      '  chargement ${sec(engine.lastLoadTime!)} s, mémoire '
      '${mo(rssCharge)} (avant ${mo(rssAvant)})',
    );
    final temperatures = _temperature.isEmpty
        ? <double?>[null]
        : [for (final x in _temperature.split(',')) double.tryParse(x.trim())];
    Future<Map<String, Object?>> passe(double? t) async {
      var genJetons = 0, genMs = 0, invJetons = 0, invMs = 0;
      final a = t == null
          ? Assistant(engine)
          : Assistant(engine, temperature: t);
      log('  température ${t ?? 'de l\'appli'}');
      final sw = Stopwatch()..start();
      final res = await jouerBanc(
        a,
        cas: _casChoisis,
        jetons: () => engine.lastStats?.generatedTokens,
        apres: (r) {
          final s = engine.lastStats;
          if (s != null && r.erreur == null) {
            genJetons += s.generatedTokens;
            genMs += s.generationMs;
            invJetons += s.promptTokens - s.cachedTokens;
            invMs += s.promptMs;
          }
          log(
            '  ${r.id} ${(r.score * 100).round()} % en '
            '${sec(Duration(milliseconds: r.ms))} s'
            '${s == null ? '' : ' (invite ${s.promptTokens} jetons dont ${s.cachedTokens} repris, lue en ${sec(Duration(milliseconds: s.promptMs))} s ; ${s.generatedTokens} produits en ${sec(Duration(milliseconds: s.generationMs))} s ; ${s.threads} fils)'}'
            '${r.erreur == null ? '' : ' — erreur : ${r.erreur}'}',
          );
          log('    → ${r.reponse.replaceAll('\n', ' / ')}');
          for (final v in r.verifs.where((v) => !v.ok)) {
            log('    ✗ ${v.label}');
          }
        },
      );
      final total = sw.elapsed;
      final sc = scores(res);
      log(
        '  score ${(sc['Total']! * 100).round()} % — '
        '${sc.entries.where((e) => e.key != 'Total').map((e) => '${e.key} ${(e.value * 100).round()} %').join(', ')}',
      );
      final avecAnalyse = res.where((r) => r.reponse.contains('\nraison : '));
      if (avecAnalyse.isNotEmpty) {
        log(
          '  analyses avec un détail ajouté : '
          '${avecAnalyse.where((r) => r.reponse.contains('⚠ ajouté')).length}'
          '/${avecAnalyse.length}',
        );
      }
      final jps = genMs == 0 ? 0.0 : genJetons * 1000 / genMs;
      final ips = invMs == 0 ? 0.0 : invJetons * 1000 / invMs;
      log(
        '  durée totale ${sec(total)} s, ${jps.toStringAsFixed(1)} jetons/s '
        '(lecture ${ips.toStringAsFixed(0)}/s), mémoire max ${mo(pic)}',
      );
      return <String, Object?>{
        'temperature': t,
        'modele': m.id,
        'label': m.label,
        'licence': m.licence,
        'depot': spec.repo,
        'fichier': spec.file,
        'taille': taille,
        'machine': Platform.localHostname,
        'systeme':
            '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
        'processeurs': Platform.numberOfProcessors,
        'llama': engine.llamaVersion,
        'chargement_ms': engine.lastLoadTime!.inMilliseconds,
        'rss_avant': rssAvant,
        'rss_charge': rssCharge,
        'rss_max': pic,
        'duree_ms': total.inMilliseconds,
        'jetons_par_s': jps,
        'lecture_par_s': ips,
        'scores': sc,
        'date': DateTime.now().toIso8601String(),
        'cas': [for (final r in res) r.toJson()],
      };
    }

    Map<String, Object?>? dernier;
    for (final t in temperatures) {
      dernier = await passe(t);
    }
    return dernier!;
  } finally {
    echantillon.cancel();
    await engine.unload();
    if (m.spec == null && !_garder) {
      try {
        await File(mm.path).delete();
      } catch (_) {}
    }
  }
}

String _resume(List<Map<String, Object?>> l) {
  final b = StringBuffer();
  String pc(Object? v) => '${((v as num? ?? 0) * 100).round()} %';
  b.writeln('Banc de qualité — ${l.isEmpty ? '' : l.first['machine']}');
  b.writeln(
    'Modèle | Total | Détection | Suggestion | Reformuler | Étapes | '
    'durée | jetons/s | mémoire max | fichier',
  );
  for (final r in l) {
    final s = r['scores'] as Map;
    b.writeln(
      '${r['label']} | ${pc(s['Total'])} | ${pc(s['Détection'])} | '
      '${pc(s['Suggestion'])} | ${pc(s['Reformuler'])} | ${pc(s['Étapes'])} | '
      '${sec(Duration(milliseconds: r['duree_ms'] as int))} s | '
      '${(r['jetons_par_s'] as num).toStringAsFixed(1)} | '
      '${mo(r['rss_max'] as int)} | ${mo(r['taille'] as int)}',
    );
  }
  return b.toString();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final lines = ValueNotifier<List<String>>([]);
  runApp(_Vue(lines));
  final support = (await getApplicationSupportDirectory()).path;
  final banc = Directory(p.join(support, 'banc'))..createSync(recursive: true);
  final journal = File(p.join(banc.path, 'journal.txt'));
  void log(String s) {
    debugPrint('BANC $s');
    journal.writeAsStringSync('$s\n', mode: FileMode.append);
    lines.value = [...lines.value, s];
  }

  log(
    'Banc de qualité — ${DateTime.now()} — ${Platform.localHostname}, '
    '${Platform.operatingSystem}, ${Platform.numberOfProcessors} processeurs',
  );
  final choix = _choix.isEmpty ? null : _choix.split(',').map((s) => s.trim());
  final modeles = [
    for (final m in modelesDuBanc)
      if (choix == null || choix.contains(m.id)) m,
  ];
  final resultats = <Map<String, Object?>>[];
  for (final m in modeles) {
    final f = File(p.join(banc.path, '${m.id}.json'));
    if (!_refaire && f.existsSync()) {
      final r = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      resultats.add(r);
      log('=== ${m.label} : déjà fait (${f.path})');
      continue;
    }
    try {
      final r = await _passer(m, support, log);
      f.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(r));
      resultats.add(r);
    } catch (e) {
      log('  ERREUR ${m.label} : $e');
    }
  }
  final resume = _resume(resultats);
  File(p.join(banc.path, 'resume.txt')).writeAsStringSync(resume);
  for (final l in resume.trimRight().split('\n')) {
    log(l);
  }
  log('FIN — dossier : ${banc.path}');
  if (Platform.isWindows) {
    await Future<void>.delayed(const Duration(seconds: 2));
    exit(0);
  }
}

class _Vue extends StatelessWidget {
  const _Vue(this.lines);

  final ValueNotifier<List<String>> lines;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: lines,
          builder: (_, l, _) => ListView(
            reverse: true,
            padding: const EdgeInsets.all(12),
            children: [
              for (final s in l.reversed)
                Text(s, style: const TextStyle(fontSize: 12)),
              const Text('Banc de qualité de l\'IA… (laisser l\'écran allumé)'),
            ],
          ),
        ),
      ),
    ),
  );
}
