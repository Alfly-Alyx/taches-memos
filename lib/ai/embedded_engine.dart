import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:llama_embarque/llama_embarque.dart';

import '../diag/usage_journal.dart';
import '../energy/foreground_work.dart';
import 'ai_engine.dart';
import 'device_support.dart';
import 'gbnf.dart';

/// Mesures d'un appel au modèle, pour l'écran « Tester l'IA ».
class AiRunStats {
  const AiRunStats({
    required this.promptTokens,
    required this.generatedTokens,
    required this.promptMs,
    required this.generationMs,
    this.cachedTokens = 0,
    this.threads = 0,
  });

  final int promptTokens;
  final int generatedTokens;
  final int promptMs;
  final int generationMs;

  /// Jetons de la consigne repris de l'appel précédent (non relus).
  final int cachedTokens;

  /// Fils de calcul utilisés pour cet appel.
  final int threads;

  double get tokensPerSecond =>
      generationMs <= 0 ? 0 : generatedTokens * 1000 / generationMs;
  double get promptTokensPerSecond =>
      promptMs <= 0 ? 0 : (promptTokens - cachedTokens) * 1000 / promptMs;
}

/// IA intégrée à l'application : llama.cpp compilé dans l'appli
/// (bibliothèque `llama_embarque`), sans aucun programme externe.
///
/// Le modèle est chargé dans un isolate dédié, pour que les calculs (des
/// secondes, parfois des minutes) ne bloquent jamais l'interface. Une seule
/// demande à la fois ; [unload] libère la mémoire et interrompt une
/// génération en cours.
///
/// Réglages pensés pour un appareil sans carte graphique (PC cible : Dell
/// Latitude E5490, 8 Go) : calcul sur le processeur, un fil par cœur
/// physique, contexte de 4096 jetons. Les textes importés longs sont
/// envoyés par morceaux (voir l'assistant).
class EmbeddedEngine implements AiEngine {
  EmbeddedEngine({
    required this.modelPath,
    this.threads,
    this.contextSize = 4096,
    this.libraryPath,
  });

  final String modelPath;
  final int? threads;
  final int contextSize;

  /// Chemin de la bibliothèque native (tests) ; sinon celle de l'appli.
  final String? libraryPath;

  _Worker? _worker;
  Future<_Worker>? _starting;

  /// Isolate dont le modèle se charge, et abandon demandé entre-temps.
  _Worker? _loading;
  bool _abortLoad = false;
  Future<void> _queue = Future.value();

  /// Durée du dernier chargement du modèle.
  Duration? lastLoadTime;

  /// Mesures du dernier appel réussi.
  AiRunStats? lastStats;

  /// Version de llama.cpp intégrée (connue une fois le modèle chargé).
  String? llamaVersion;

  bool get isLoaded => _worker != null;

  @override
  String get displayName =>
      tr('IA intégrée ({v})', {'v': modelPath.split(RegExp(r'[\\/]')).last});

  /// Un fil par cœur physique (deux processeurs logiques par cœur sur les
  /// PC Intel) ; au-delà, le calcul ne va pas plus vite et chauffe
  /// davantage. Sur téléphone, les 4 cœurs les plus rapides au plus.
  static int defaultThreads(int logicalProcessors, {bool mobile = false}) =>
      mobile
      ? (logicalProcessors ~/ 2).clamp(1, 4)
      : (logicalProcessors ~/ 2).clamp(1, 8);

  Future<_Worker> _ensureLoaded() {
    final w = _worker;
    if (w != null) return Future.value(w);
    return _starting ??= _start().whenComplete(() {
      _starting = null;
      _loading = null;
      _abortLoad = false;
    });
  }

  Future<_Worker> _start() async {
    final unsupported = DeviceSupport.aiUnsupportedReason();
    if (unsupported != null) throw AiException(unsupported);
    if (!File(modelPath).existsSync()) {
      throw AiException(
        tr('Modèle introuvable : {modelPath}', {'modelPath': modelPath}),
      );
    }
    final t =
        threads ??
        defaultThreads(
          Platform.numberOfProcessors,
          mobile: Platform.isAndroid || Platform.isIOS,
        );
    final sw = Stopwatch()..start();
    final w = await _Worker.spawn(libraryPath);
    _loading = w;
    if (_abortLoad) w.cancel();
    try {
      llamaVersion = await w.call<String>({
        'op': 'load',
        'model': modelPath,
        'ctx': contextSize,
        'threads': t,
      });
    } catch (e) {
      w.dispose();
      if (_abortLoad) {
        throw AiException(tr('Calcul interrompu (modèle déchargé).'));
      }
      throw AiException(tr('Le modèle ne se charge pas : {e}', {'e': e}), e);
    }
    lastLoadTime = sw.elapsed;
    _worker = w;
    unawaited(
      UsageJournal.logDevice('ia_chargement', {
        'duree_ms': sw.elapsedMilliseconds,
        'fils': t,
        'contexte': contextSize,
        'modele': modelPath.split(RegExp(r'[\\/]')).last,
      }),
    );
    return w;
  }

  @override
  Future<void> check() async => _ensureLoaded();

  @override
  Future<String> complete({
    required String system,
    required String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens = 512,
    double temperature = 0.2,
  }) {
    // Une demande à la fois : les suivantes attendent leur tour.
    final run = _queue.then(
      (_) => ForegroundWork.run(
        ForegroundWork.ai,
        () => _complete(system, user, jsonSchema, maxTokens, temperature),
      ),
    );
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<String> _complete(
    String system,
    String user,
    Map<String, Object?>? jsonSchema,
    int maxTokens,
    double temperature,
  ) async {
    final w = await _ensureLoaded();
    try {
      final r = await w.call<Map<Object?, Object?>>({
        'op': 'generate',
        'system': system,
        'user': user,
        'grammar': jsonSchema == null ? null : schemaToGbnf(jsonSchema),
        'max': maxTokens,
        'temp': temperature,
      });
      final s = (r['stats'] as List).cast<int>();
      lastStats = AiRunStats(
        promptTokens: s[0],
        generatedTokens: s[1],
        promptMs: s[2],
        generationMs: s[3],
        cachedTokens: s[4],
        threads: s[5],
      );
      UsageJournal.log('ia_appel', {
        'jetons_invite': s[0],
        'jetons_repris': s[4],
        'fils': s[5],
        'ecriture_calcul_ms': s[6],
        'ecriture_tirage_ms': s[7],
        'retirages_grammaire': s[8],
        'consigne_origine': const ['aucune', 'memoire', 'fichier'][s[9]],
        'consigne_enregistree': s[10] == 1,
        'jetons_generes': s[1],
        'invite_ms': s[2],
        'generation_ms': s[3],
        'max_jetons': maxTokens,
      });
      return r['text'] as String;
    } on _WorkerGone {
      throw AiException(tr('Calcul interrompu (modèle déchargé).'));
    } catch (e) {
      throw AiException('$e', e);
    }
  }

  @override
  Future<void> unload() async {
    final starting = _starting;
    if (starting != null) {
      _abortLoad = true;
      _loading?.cancel();
      try {
        await starting;
      } catch (_) {}
    }
    final w = _worker;
    _worker = null;
    if (w == null) return;
    await w.shutdown();
    unawaited(UsageJournal.logDevice('ia_liberation'));
  }
}

class _WorkerGone implements Exception {}

/// Isolate qui détient le modèle.
class _Worker {
  _Worker._(this._send, this._replies, this._cancel);

  final SendPort _send;
  final ReceivePort _replies;

  /// Entier natif partagé avec l'isolate : 1 = arrêter le chargement ou la
  /// génération. Jamais remis à zéro : l'isolate ne sert plus ensuite.
  final Pointer<Int32> _cancel;
  final _pending = <int, Completer<Object?>>{};
  int _next = 0;
  bool _closed = false;

  static Future<_Worker> spawn(String? libraryPath) async {
    final replies = ReceivePort();
    final cancel = calloc<Int32>();
    final first = Completer<SendPort>();
    late final _Worker worker;
    replies.listen((msg) {
      if (msg is SendPort) {
        first.complete(msg);
        return;
      }
      worker._onReply(msg);
    });
    final isolate = await Isolate.spawn(_main, [
      replies.sendPort,
      libraryPath,
      cancel.address,
    ], debugName: tr('IA intégrée'));
    isolate.addOnExitListener(replies.sendPort, response: 'exit');
    final send = await first.future;
    worker = _Worker._(send, replies, cancel);
    return worker;
  }

  void _onReply(Object? msg) {
    if (msg == 'exit') {
      _closeAll();
      return;
    }
    final m = msg as List;
    final c = _pending.remove(m[0] as int);
    if (c == null) return;
    if (m[1] == true) {
      c.complete(m[2]);
    } else {
      c.completeError(LlamaEmbarqueException(m[2] as String));
    }
  }

  Future<T> call<T>(Map<String, Object?> request) {
    if (_closed) return Future.error(_WorkerGone());
    final id = _next++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _send.send([id, request]);
    return c.future.then((v) => v as T);
  }

  void cancel() => _cancel.value = 1;

  /// Arrête la génération en cours, libère le modèle puis l'isolate.
  Future<void> shutdown() async {
    if (_closed) return;
    cancel();
    try {
      await call<Object?>({'op': 'unload'})
          .timeout(const Duration(seconds: 30));
    } catch (_) {}
    dispose();
  }

  /// L'isolate libère le modèle puis se termine seul, dès qu'il a la main :
  /// le tuer avant laisserait le modèle en mémoire (environ 3 Go).
  void dispose() {
    if (_closed) return;
    _send.send(null);
    _closeAll();
  }

  void _closeAll() {
    if (_closed) return;
    _closed = true;
    _replies.close();
    for (final c in _pending.values) {
      c.completeError(_WorkerGone());
    }
    _pending.clear();
    // L'entier d'annulation (4 octets) n'est jamais libéré : une
    // génération bloquée pourrait encore le lire.
  }

  static void _main(List<Object?> args) {
    final out = args[0] as SendPort;
    final libraryPath = args[1] as String?;
    final cancel = args[2] as int;
    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    LlamaEmbarque? lib;
    int? handle;
    inbox.listen((msg) {
      if (msg == null) {
        if (handle != null) lib?.unload(handle!);
        handle = null;
        inbox.close();
        return;
      }
      final m = msg as List;
      final id = m[0] as int;
      final r = (m[1] as Map).cast<String, Object?>();
      try {
        switch (r['op']) {
          case 'load':
            lib ??= LlamaEmbarque.open(path: libraryPath);
            handle = lib!.load(
              r['model'] as String,
              contextSize: r['ctx'] as int,
              threads: r['threads'] as int,
              cancelFlag: cancel,
            );
            out.send([id, true, lib!.version]);
          case 'generate':
            final text = lib!.generate(
              handle!,
              system: r['system'] as String,
              user: r['user'] as String,
              grammar: r['grammar'] as String?,
              maxTokens: r['max'] as int,
              temperature: (r['temp'] as num).toDouble(),
              cancelFlag: cancel,
            );
            final s = lib!.stats(handle!);
            out.send([
              id,
              true,
              {
                'text': text,
                'stats': [
                  s.promptTokens,
                  s.generatedTokens,
                  s.promptMs,
                  s.generationMs,
                  s.cachedTokens,
                  s.threads,
                  s.decodeMs,
                  s.samplingMs,
                  s.grammarRetries,
                  s.cacheSource,
                  s.cacheWritten ? 1 : 0,
                ],
              },
            ]);
          case 'unload':
            if (handle != null) lib?.unload(handle!);
            handle = null;
            out.send([id, true, null]);
        }
      } catch (e) {
        out.send([id, false, '$e']);
      }
    });
  }
}
