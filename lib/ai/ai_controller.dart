import 'dart:async';

import 'package:taches_memos/l10n/tr.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../diag/usage_journal.dart';
import '../energy/energy_monitor.dart';
import '../energy/foreground_work.dart';
import '../energy/energy_policy.dart';
import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_engine.dart';
import 'assistant.dart';
import 'embedded_engine.dart';
import 'model_manager.dart';

enum AiMode {
  none('Désactivée (règles simples)'),
  embedded('IA intégrée à l\'application');

  const AiMode(this._label);
  final String _label;
  String get label => tr(_label);

  /// Anciennes valeurs (moteur externe, retiré) : l'IA intégrée les remplace.
  static AiMode parse(String? name) => switch (name) {
    'embedded' || 'managed' || 'server' => AiMode.embedded,
    _ => AiMode.none,
  };
}

/// Réglages de l'IA, enregistrés dans la base locale (rien de secret).
class AiConfig {
  const AiConfig({
    this.mode = AiMode.none,
    this.modelPath = '',
    this.threads,
    this.autoSuggest = true,
    this.userDisabled = false,
  });

  final AiMode mode;

  /// Fichier du modèle choisi à la main ; vide : celui téléchargé par
  /// l'application.
  final String modelPath;
  final int? threads;

  /// Proposer automatiquement des suggestions pour les nouvelles tâches,
  /// quand l'énergie le permet.
  final bool autoSuggest;

  /// L'utilisateur a désactivé l'IA : ne pas la réactiver d'office quand
  /// le modèle finit de se télécharger.
  final bool userDisabled;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'model_path': modelPath,
    'threads': threads,
    'auto_suggest': autoSuggest,
    'user_disabled': userDisabled,
  };

  factory AiConfig.fromJson(Map<String, dynamic> j) => AiConfig(
    mode: AiMode.parse(j['mode'] as String?),
    // Ancien réglage : chemin d'un modèle utilisé avec llama-server.
    modelPath: j['model_path'] as String? ?? '',
    threads: j['threads'] as int?,
    autoSuggest: j['auto_suggest'] as bool? ?? true,
    userDisabled: j['user_disabled'] as bool? ?? false,
  );

  AiConfig copyWith({
    AiMode? mode,
    String? modelPath,
    int? Function()? threads,
    bool? autoSuggest,
    bool? userDisabled,
  }) => AiConfig(
    mode: mode ?? this.mode,
    modelPath: modelPath ?? this.modelPath,
    threads: threads != null ? threads() : this.threads,
    autoSuggest: autoSuggest ?? this.autoSuggest,
    userDisabled: userDisabled ?? this.userDisabled,
  );
}

/// Résultat de « Tester l'IA ».
class AiBenchmark {
  const AiBenchmark({
    required this.loadTime,
    required this.answerTime,
    required this.stats,
    required this.memoryBytes,
    required this.threads,
    required this.answer,
    this.llamaVersion,
  });

  /// Chargement du modèle (zéro s'il était déjà en mémoire).
  final Duration loadTime;
  final Duration answerTime;
  final AiRunStats? stats;

  /// Mémoire occupée par l'application, modèle compris.
  final int memoryBytes;
  final int threads;
  final String answer;
  final String? llamaVersion;
}

/// Pilote l'IA : réglages, moteur, file de suggestions de fond, économie
/// d'énergie (le modèle est déchargé après une période d'inactivité).
/// Avancement de l'analyse de fond des tâches, affiché au-dessus de la
/// liste : sans lui, rien ne montrait que l'IA travaillait (Pixel 8,
/// 11/12/2026 : 5 tâches sans réponse au bout de 2 minutes).
class AiProgress {
  const AiProgress({
    required this.done,
    required this.total,
    this.paused = false,
    this.stalled = false,
    this.perTask,
  });

  /// Tâches analysées depuis le début de cette série.
  final int done;

  /// Tâches de la série (analysées + en attente).
  final int total;

  /// En pause : batterie faible ou économiseur d'énergie.
  final bool paused;

  /// La dernière tentative a échoué ; nouvel essai au prochain créneau.
  final bool stalled;

  /// Durée moyenne d'une tâche dans cette série (après la première).
  final Duration? perTask;

  int get remaining => total - done;

  /// Temps restant estimé, d'après la durée moyenne mesurée.
  Duration? get eta => perTask == null ? null : perTask! * remaining;
}

class AiController extends ChangeNotifier {
  AiController({
    required this.db,
    required this.state,
    this.models,
    EnergyMonitor? energy,
    this.backgroundEnabled = true,
    @visibleForTesting AiEngine Function(AiConfig)? engineFactory,
  }) : energy =
           energy ?? EnergyMonitor.fixed(const EnergyState(charging: true)),
       _engineFactory = engineFactory ?? _defaultEngine {
    this.energy.addListener(_onEnergy);
    state.addListener(_onState);
    models?.addListener(_onModels);
  }

  final AppDatabase db;
  final AppState state;

  /// Modèle téléchargé par l'application (absent dans certains tests).
  final ModelManager? models;
  final EnergyMonitor energy;
  final bool backgroundEnabled;
  final AiEngine Function(AiConfig) _engineFactory;

  AiConfig config = const AiConfig();
  AiEngine? _engine;
  Assistant assistant = Assistant(null);

  bool busy = false;
  String? lastError;

  final Set<String> _seen = {};
  final Set<String> _applying = {};
  final List<String> _queue = [];
  bool _draining = false;
  bool _holding = false;
  bool _stalled = false;
  int _runDone = 0;
  Duration _runTime = Duration.zero;
  Timer? _idle;
  Timer? _queueTimer;

  static AiEngine _defaultEngine(AiConfig c) =>
      EmbeddedEngine(modelPath: c.modelPath, threads: c.threads);

  bool get hasModel => _engine != null;

  /// Avancement de l'analyse de fond, `null` quand aucune tâche n'attend.
  AiProgress? get backgroundProgress {
    if (!backgroundEnabled || !config.autoSuggest || _engine == null) {
      return null;
    }
    if (_queue.isEmpty) return null;
    return AiProgress(
      done: _runDone,
      total: _runDone + _queue.length,
      paused: !energy.policy.backgroundAiAllowed(energy.state),
      stalled: _stalled && !_draining,
      perTask: _runDone == 0 ? null : _runTime ~/ _runDone,
    );
  }

  /// Fichier du modèle utilisé : choisi à la main, sinon celui téléchargé.
  String get modelPath =>
      config.modelPath.isNotEmpty ? config.modelPath : (models?.path ?? '');

  /// Le modèle est prêt à servir sur cet appareil.
  bool get modelAvailable => config.modelPath.isNotEmpty
      ? fileExists(config.modelPath)
      : (models?.isReady ?? false);

  /// Suggestion en attente pour une tâche : calculée ici ou sur un autre
  /// appareil (par exemple le PC), puis reçue par la synchronisation.
  TaskSuggestion? suggestionFor(String taskId) {
    final raw = state.suggestionFor(taskId);
    if (raw == null) return null;
    try {
      final s = TaskSuggestion.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      return s.isEmpty ? null : s;
    } catch (_) {
      return null;
    }
  }

  /// Enregistre une suggestion (synchronisée avec les autres appareils).
  Future<void> storeSuggestion(String taskId, TaskSuggestion s) =>
      state.saveSuggestion(taskId, s.isEmpty ? null : jsonEncode(s.toJson()));

  Future<void> init() async {
    final raw = await db.getMeta('ai_config');
    if (raw != null) {
      try {
        await _apply(
          AiConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        );
      } catch (e) {
        lastError = '$e';
      }
    }
    // Toutes les tâches ouvertes sans échéance, importance ou durée sont
    // analysées, y compris celles créées pendant le téléchargement du
    // modèle (avant, elles étaient oubliées : 2 tâches sur 6 analysées sur
    // le Pixel 8, 10/12/2026). La file avance une tâche à la fois et
    // seulement quand l'énergie le permet.
    notifyListeners();
    _onState();
    _onModels();
  }

  /// Modèle tout juste téléchargé : l'IA se met en marche, sauf si
  /// l'utilisateur l'a désactivée.
  void _onModels() {
    final m = models;
    if (m == null || !m.isReady) return;
    if (config.mode == AiMode.none && !config.userDisabled) {
      unawaited(
        configure(config.copyWith(mode: AiMode.embedded), check: false),
      );
    }
  }

  /// Enregistre de nouveaux réglages (et vérifie le moteur si [check]).
  Future<void> configure(AiConfig c, {bool check = true}) async {
    await _apply(c);
    if (check && _engine != null) {
      await run((_) async => _engine!.check());
    }
    await db.setMeta('ai_config', jsonEncode(c.toJson()));
    if (c.mode != AiMode.none && await db.getMeta('ai_since') == null) {
      await db.setMeta('ai_since', '${DateTime.now().millisecondsSinceEpoch}');
    }
    notifyListeners();
    _onState();
  }

  Future<void> _apply(AiConfig c) async {
    await _engine?.unload();
    config = c;
    _engine = c.mode == AiMode.none
        ? null
        : _engineFactory(
            c.modelPath.isEmpty && models != null
                ? c.copyWith(modelPath: models!.path)
                : c,
          );
    assistant = Assistant(_engine);
    lastError = null;
  }

  /// Exécute une action d'IA demandée par l'utilisateur. Toujours autorisée,
  /// quel que soit l'état de la batterie.
  Future<T> run<T>(Future<T> Function(Assistant a) action) async {
    _idle?.cancel();
    busy = true;
    lastError = null;
    notifyListeners();
    final sw = Stopwatch()..start();
    final cpu0 = UsageJournal.cpuMs();
    var ok = false;
    try {
      final r = await action(assistant);
      ok = true;
      return r;
    } catch (e) {
      lastError = e is AiException ? e.message : '$e';
      rethrow;
    } finally {
      final cpu1 = UsageJournal.cpuMs();
      unawaited(
        UsageJournal.logDevice('ia_demande', {
          'ok': ok,
          'duree_ms': sw.elapsedMilliseconds,
          if (cpu0 != null && cpu1 != null) 'cpu_ms_demande': cpu1 - cpu0,
          ...energy.state.toJournal(),
        }),
      );
      busy = false;
      _armIdle();
      notifyListeners();
      // La file de fond attendait la fin de cette demande.
      _scheduleQueue();
    }
  }

  /// Décharge le modèle après un temps d'inactivité, plus court sur
  /// batterie.
  void _armIdle() {
    _idle?.cancel();
    if (_engine == null) return;
    _idle = Timer(energy.policy.aiUnloadAfter(energy.state), () {
      if (!busy && !_draining) _engine?.unload();
    });
  }

  // ------------------------------------------------- Suggestions de fond

  void _onState() {
    if (!backgroundEnabled || !config.autoSuggest) {
      _syncHold();
      return;
    }
    // Suggestions déjà calculées mais pas encore appliquées (version 0.1.0,
    // ou reçues d'un autre appareil) : appliquées sans recalcul, ce qui ne
    // coûte rien en énergie.
    for (final t in state.openTasks) {
      if (_applying.contains(t.id)) continue;
      final s = suggestionFor(t.id);
      if (s != null) {
        _applying.add(t.id);
        unawaited(
          autoApply(
            t.id,
            s,
            analyzed: false,
          ).whenComplete(() => _applying.remove(t.id)),
        );
      }
    }
    if (_engine == null) return;
    final before = _queue.length;
    for (final t in state.openTasks) {
      if (_seen.add(t.id) &&
          !state.analyzedByAi(t.id) &&
          (t.dueDate == null ||
              t.importance == Importance.none ||
              t.estimateMinutes == null)) {
        _queue.add(t.id);
      }
    }
    if (_queue.length != before) _notify();
    _syncHold();
    _scheduleQueue();
  }

  void _onEnergy() {
    final s = energy.state;
    if (!s.foreground) {
      // En arrière-plan, même en charge : on libère tout de suite la mémoire
      // (Pixel 8, 11/12/2026 : modèle gardé 15 min en charge derrière
      // Maps, appli fermée par Android faute de mémoire),
      // sauf pendant un calcul (demandé ou de fond) : il se termine, sous
      // le service au premier plan, puis le modèle est déchargé. Avant la
      // 0.2.2, une suggestion de fond en cours était jetée (Pixel 8,
      // 10/12/2026 : 4 min de processeur perdues).
      _idle?.cancel();
      final queued = _queue.isNotEmpty && energy.policy.backgroundAiAllowed(s);
      if (!busy && !_draining && !queued) _engine?.unload();
    }
    if (_queue.isNotEmpty) _notify();
    _syncHold();
    _scheduleQueue();
  }

  /// Sur Android, le service au premier plan est lancé dès que des tâches
  /// attendent l'IA, tant que l'appli est visible, et gardé jusqu'à ce que
  /// la file soit vide. Android refuse de le démarrer une fois l'appli
  /// quittée ; sans lui, le calcul de fond écran éteint est ralenti, puis
  /// l'appli est fermée pour « usage excessif du processeur » (Pixel 8,
  /// 10/12/2026). Après un échec, la garde est rendue ([failed]) : la file
  /// reprendra au prochain créneau, sans garder le téléphone éveillé.
  void _syncHold({bool failed = false}) {
    final want =
        !failed &&
        backgroundEnabled &&
        config.autoSuggest &&
        _engine != null &&
        _queue.isNotEmpty &&
        energy.policy.backgroundAiAllowed(energy.state);
    if (want && !_holding && energy.state.foreground) {
      _holding = true;
      ForegroundWork.begin(ForegroundWork.ai);
    } else if (!want && _holding) {
      _holding = false;
      ForegroundWork.end(ForegroundWork.ai);
    }
  }

  void _scheduleQueue() {
    if (_queue.isEmpty || _draining) return;
    if (!energy.policy.backgroundAiAllowed(energy.state)) return;
    _queueTimer?.cancel();
    // Petit délai : l'utilisateur est peut-être encore en train de saisir.
    _queueTimer = Timer(const Duration(seconds: 5), _drain);
  }

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    _stalled = false;
    _notify();
    var failed = false;
    try {
      while (_queue.isNotEmpty &&
          !busy &&
          energy.policy.backgroundAiAllowed(energy.state)) {
        final id = _queue.first;
        final task = state.itemById(id);
        if (task == null ||
            !task.isTask ||
            task.done ||
            state.analyzedByAi(id)) {
          _queue.removeAt(0);
          _runDone++;
          _notify();
          continue;
        }
        final cpu0 = UsageJournal.cpuMs();
        final sw = Stopwatch()..start();
        await UsageJournal.logDevice('ia_tache_debut', {
          'file': _queue.length,
          ...energy.state.toJournal(),
        });
        try {
          final s = await assistant.suggest(
            task,
            state.openTasks,
            DateTime.now(),
          );
          await autoApply(id, s);
          _queue.remove(id);
          _runDone++;
          _runTime += sw.elapsed;
          _notify();
          final cpu1 = UsageJournal.cpuMs();
          await UsageJournal.logDevice('ia_tache_fin', {
            'ok': true,
            'duree_ms': sw.elapsedMilliseconds,
            if (cpu0 != null && cpu1 != null) 'cpu_tache_ms': cpu1 - cpu0,
            'file': _queue.length,
            ...energy.state.toJournal(),
          });
        } catch (e) {
          // La tâche reste dans la file : nouvel essai au prochain créneau.
          lastError = e is AiException ? e.message : '$e';
          debugPrint('IA de fond : échec pour une tâche : $lastError');
          UsageJournal.log('ia_tache_fin', {
            'ok': false,
            'duree_ms': sw.elapsedMilliseconds,
            'erreur': e.runtimeType.toString(),
          });
          failed = true;
          _stalled = true;
          _notify();
          break;
        }
      }
    } finally {
      _draining = false;
      if (_queue.isEmpty) {
        // Série terminée : le compteur repart de zéro pour la suivante.
        _runDone = 0;
        _runTime = Duration.zero;
        _stalled = false;
      }
      _notify();
      _syncHold(failed: failed);
      final st = energy.state;
      if (!st.foreground && !busy) {
        _idle?.cancel();
        _engine?.unload();
      } else {
        _armIdle();
      }
    }
  }

  /// Mesure le moteur sur cet appareil : chargement, temps de réponse,
  /// vitesse et mémoire. Utilise une vraie demande de l'assistant
  /// (suggestion pour une tâche d'exemple, sortie JSON contrainte).
  Future<AiBenchmark> benchmark() => run((a) async {
    final engine = _engine;
    if (engine == null) {
      throw AiException(tr('IA désactivée ou modèle absent.'));
    }
    final wasLoaded = engine is EmbeddedEngine && engine.isLoaded;
    final sw = Stopwatch()..start();
    await engine.check();
    final load = wasLoaded ? Duration.zero : sw.elapsed;
    sw
      ..reset()
      ..start();
    final now = DateTime.now().millisecondsSinceEpoch;
    final sample = Item(
      id: 'test-ia',
      kind: ItemKind.task,
      title:
          'Préparer la réunion de lundi avec le fournisseur : relire le devis, '
          'lister les questions, réserver la salle',
      createdAt: now,
      updatedAt: now,
      updatedBy: 'test',
    );
    final s = await a.suggest(sample, [sample], DateTime.now());
    final answer = sw.elapsed;
    return AiBenchmark(
      loadTime: load,
      answerTime: answer,
      stats: engine is EmbeddedEngine ? engine.lastStats : null,
      memoryBytes: ProcessInfo.currentRss,
      threads:
          config.threads ??
          EmbeddedEngine.defaultThreads(
            Platform.numberOfProcessors,
            mobile: Platform.isAndroid || Platform.isIOS,
          ),
      answer: s.reason,
      llamaVersion: engine is EmbeddedEngine ? engine.llamaVersion : null,
    );
  });

  /// Suggestion de fond : l'IA remplit elle-même l'échéance, l'importance
  /// et la durée laissées vides (demande, 06/12/2026 : l'IA doit
  /// prioriser seule ; l'ordre « Priorité » en découle). Ce que
  /// l'utilisateur a déjà rempli n'est jamais remplacé. Les dépendances
  /// proposées sont posées aussi (10/12/2026), sauf si elles créeraient
  /// une boucle ; on peut les retirer dans le détail de la tâche.
  @visibleForTesting
  Future<void> autoApply(
    String taskId,
    TaskSuggestion s, {
    bool analyzed = true,
  }) async {
    final task = state.itemById(taskId);
    if (task == null || task.done) return;
    final due = task.dueDate == null ? s.dueDate : null;
    final imp = task.importance == Importance.none ? s.importance : null;
    final minutes = task.estimateMinutes == null ? s.estimateMinutes : null;
    // Journal : ce que l'IA a proposé, pour comparer avec les corrections
    // faites ensuite (événements « modif »).
    UsageJournal.log('ia_proposition', {
      'id': taskId,
      'titre': task.title,
      'note': task.body.isEmpty ? null : task.body,
      'echeance': s.dueDate,
      'importance': s.importance?.name,
      'duree': s.estimateMinutes,
      'depend_de': [for (final id in s.dependsOn) state.itemById(id)?.title],
      'analyse': s.reason,
      'genre': s.genre,
      'par_ia': s.byAi,
      'deja': {
        'echeance': task.dueDate,
        'importance': task.importance.name,
        'duree': task.estimateMinutes,
      },
      'autres_taches': state.openTasks.length - 1,
    });
    if (due != null || imp != null || minutes != null) {
      await state.updateItem(task, (i) {
        if (due != null) i.dueDate = due;
        if (imp != null) i.importance = imp;
        if (minutes != null) i.estimateMinutes = minutes;
      }, origine: 'ia');
    }
    for (final id in s.dependsOn) {
      final other = state.itemById(id);
      if (other != null && !other.done) {
        await state.addDependency(task, other, origine: 'ia');
      }
    }
    await storeSuggestion(
      taskId,
      TaskSuggestion(reason: s.reason, byAi: s.byAi),
    );
    if (analyzed) await state.markAiAnalyzed(taskId);
  }

  /// Applique une suggestion à une tâche (champs choisis par l'utilisateur).
  Future<void> applySuggestion(
    Item task,
    TaskSuggestion s, {
    bool due = true,
    bool importance = true,
    bool duration = true,
    bool deps = true,
  }) async {
    await state.updateItem(task, (i) {
      if (due && s.dueDate != null) i.dueDate = s.dueDate;
      if (importance && s.importance != null) i.importance = s.importance!;
      if (duration && s.estimateMinutes != null) {
        i.estimateMinutes = s.estimateMinutes;
      }
    }, origine: 'ia_acceptee');
    if (deps) {
      for (final id in s.dependsOn) {
        final other = state.itemById(id);
        if (other != null) {
          await state.addDependency(task, other, origine: 'ia_acceptee');
        }
      }
    }
    await state.clearSuggestion(task.id);
  }

  Future<void> dismissSuggestion(String taskId) =>
      state.clearSuggestion(taskId);

  /// Teste si un fichier existe (pour l'écran de réglages).
  static bool fileExists(String path) =>
      path.isNotEmpty && File(path).existsSync();

  bool _disposed = false;

  /// Prévient l'interface, sauf après [dispose] (un calcul de fond peut
  /// se terminer après la fermeture).
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    energy.removeListener(_onEnergy);
    state.removeListener(_onState);
    models?.removeListener(_onModels);
    _idle?.cancel();
    _queueTimer?.cancel();
    if (_holding) {
      _holding = false;
      ForegroundWork.end(ForegroundWork.ai);
    }
    unawaited(_engine?.unload());
    super.dispose();
  }
}
