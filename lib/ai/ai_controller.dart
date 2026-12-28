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
import '../store/play_store.dart';
import 'ai_engine.dart';
import '../ui/format.dart' show toIsoDate;
import 'assistant.dart';
import 'embedded_engine.dart';
import 'model_manager.dart';
import 'web_lookup.dart';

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
    this.web = false,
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

  /// Autoriser l'IA à chercher sur internet (Wikipédia). Décoché par
  /// défaut : des mots du titre des tâches sortent alors de l'appareil.
  /// Propre à chaque appareil.
  final bool web;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'model_path': modelPath,
    'threads': threads,
    'auto_suggest': autoSuggest,
    'user_disabled': userDisabled,
    'internet': web,
  };

  factory AiConfig.fromJson(Map<String, dynamic> j) => AiConfig(
    mode: AiMode.parse(j['mode'] as String?),
    // Ancien réglage : chemin d'un modèle utilisé avec llama-server.
    modelPath: j['model_path'] as String? ?? '',
    threads: j['threads'] as int?,
    autoSuggest: j['auto_suggest'] as bool? ?? true,
    userDisabled: j['user_disabled'] as bool? ?? false,
    web: j['internet'] == true,
  );

  AiConfig copyWith({
    AiMode? mode,
    String? modelPath,
    int? Function()? threads,
    bool? autoSuggest,
    bool? userDisabled,
    bool? web,
  }) => AiConfig(
    mode: mode ?? this.mode,
    modelPath: modelPath ?? this.modelPath,
    threads: threads != null ? threads() : this.threads,
    autoSuggest: autoSuggest ?? this.autoSuggest,
    userDisabled: userDisabled ?? this.userDisabled,
    web: web ?? this.web,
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
    this.userStartedOnly = playStore,
    bool? foregroundOnly,
    DateTime Function()? clock,
    @visibleForTesting AiEngine Function(AiConfig)? engineFactory,
  }) : energy =
           energy ?? EnergyMonitor.fixed(const EnergyState(charging: true)),
       foregroundOnly = foregroundOnly ?? Platform.isIOS,
       _clock = clock ?? DateTime.now,
       _engineFactory = engineFactory ?? _defaultEngine {
    this.energy.addListener(_onEnergy);
    state.addListener(_onState);
    models?.addListener(_onModels);
    if (userStartedOnly) ForegroundWork.listenStop(stopBackground);
  }

  final AppDatabase db;
  final AppState state;

  /// Modèle téléchargé par l'application (absent dans certains tests).
  final ModelManager? models;
  final EnergyMonitor energy;
  final bool backgroundEnabled;

  /// Version Google Play : appli quittée, l'IA ne travaille que pour les
  /// tâches que l'utilisateur vient d'ajouter. Les autres (reçues par la
  /// synchronisation, restes d'un lancement précédent, listes à proposer)
  /// sont analysées appli ouverte, sans service au premier plan.
  final bool userStartedOnly;

  /// iPhone et iPad : iOS retire la puce graphique à une appli quittée, puis
  /// la fige. L'IA ne travaille qu'appli ouverte (voir [suspend]).
  final bool foregroundOnly;
  final AiEngine Function(AiConfig) _engineFactory;
  final DateTime Function() _clock;

  AiConfig config = const AiConfig();
  AiEngine? _engine;
  Assistant assistant = Assistant(null);

  bool busy = false;
  String? lastError;

  final Set<String> _seen = {};
  final Set<String> _applying = {};
  final List<String> _queue = [];
  bool _draining = false;

  /// Arrêté par l'utilisateur, jusqu'au prochain ajout d'une tâche, à un
  /// changement de réglage de l'IA ou au prochain lancement.
  bool _stopped = false;

  /// Le calcul en cours n'a pas été demandé par l'utilisateur
  /// ([userStartedOnly]) : interrompu si l'appli reste en arrière-plan.
  bool _unasked = false;
  bool _interrupted = false;
  Timer? _interruptTimer;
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
    _stopped = false;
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
    assistant = Assistant(_engine, web: c.web ? WebLookup() : null);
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
    if (config.mode != AiMode.none) _relancer();
    // Suggestions déjà calculées mais pas encore appliquées (version 0.1.0,
    // ou reçues d'un autre appareil) : appliquées sans recalcul, ce qui ne
    // coûte rien en énergie.
    for (final t in state.allOpenTasks) {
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
    for (final t in state.allOpenTasks) {
      if (_seen.add(t.id) &&
          !state.analyzedByAi(t.id) &&
          (t.dueDate == null ||
              t.importance == Importance.none ||
              t.estimateMinutes == null)) {
        _queue.add(t.id);
        if (state.addedHere.contains(t.id)) _stopped = false;
      }
    }
    if (_queue.length != before) _notify();
    _syncHold();
    _scheduleQueue();
  }

  /// « Arrêter » dans la notification : le calcul en cours est interrompu,
  /// la file attend (voir [_stopped]).
  void stopBackground() {
    _stopped = true;
    _queueTimer?.cancel();
    _syncHold();
    unawaited(_engine?.unload());
    _notify();
  }

  /// iOS, appli quittée : le calcul en cours s'arrête tout de suite et la
  /// mémoire est rendue. La file reprend au retour ([_onEnergy]).
  void suspend() {
    if (!foregroundOnly) return;
    _queueTimer?.cancel();
    if (_draining && !busy) _interrupted = true;
    unawaited(_engine?.unload());
  }

  /// Prochaine tâche à analyser maintenant, `null` s'il n'y en a pas.
  String? _next() {
    if (_stopped || _queue.isEmpty) return null;
    if (foregroundOnly && !energy.state.foreground) return null;
    if (!userStartedOnly) return _queue.first;
    for (final id in _queue) {
      if (state.addedHere.contains(id)) return id;
    }
    return energy.state.foreground ? _queue.first : null;
  }

  /// Un travail en attente justifie le service au premier plan.
  bool get _worthService {
    if (_stopped) return false;
    if (!userStartedOnly) return _queue.isNotEmpty || _listsRunning;
    return _queue.any(state.addedHere.contains);
  }

  /// Exécute un calcul de fond. Non demandé par l'utilisateur
  /// ([userStartedOnly]) : sans service.
  Future<T> _background<T>(bool asked, Future<T> Function() work) async {
    if (!userStartedOnly || asked) return work();
    _unasked = true;
    try {
      return await ForegroundWork.withoutService(work);
    } finally {
      _unasked = false;
      _interruptTimer?.cancel();
    }
  }

  void _onEnergy() {
    final s = energy.state;
    _interruptTimer?.cancel();
    if (!s.foreground && _unasked) {
      // Délai : le volet des notifications ou un appel rapide ne font pas
      // perdre le calcul.
      _interruptTimer = Timer(const Duration(seconds: 10), () {
        if (!_unasked || busy) return;
        _interrupted = true;
        unawaited(_engine?.unload());
      });
    }
    if (!s.foreground) {
      // En arrière-plan, même en charge : on libère tout de suite la mémoire
      // (Pixel 8, 11/12/2026 : modèle gardé 15 min en charge derrière
      // Maps, appli fermée par Android faute de mémoire),
      // sauf pendant un calcul (demandé ou de fond) : il se termine, sous
      // le service au premier plan, puis le modèle est déchargé. Avant la
      // 0.2.2, une suggestion de fond en cours était jetée (Pixel 8,
      // 10/12/2026 : 4 min de processeur perdues).
      _idle?.cancel();
      final queued =
          (_next() != null || _listsRunning) &&
          energy.policy.backgroundAiAllowed(s);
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
        _worthService &&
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
    if (_draining || _stopped) return;
    if (_queue.isEmpty ? !_listsDue || !_listsAllowed : _next() == null) return;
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
      while (!busy && energy.policy.backgroundAiAllowed(energy.state)) {
        final id = _next();
        if (id == null) break;
        final task = state.itemById(id);
        if (task == null ||
            !task.isTask ||
            task.done ||
            state.analyzedByAi(id)) {
          _queue.remove(id);
          _runDone++;
          _notify();
          continue;
        }
        final titre = task.title, note = task.body;
        final cpu0 = UsageJournal.cpuMs();
        final sw = Stopwatch()..start();
        await UsageJournal.logDevice('ia_tache_debut', {
          'file': _queue.length,
          ...energy.state.toJournal(),
        });
        try {
          final s = await _background(
            state.addedHere.contains(id),
            () => assistant.suggest(task, state.allOpenTasks, _clock()),
          );
          // Titre ou note changés pendant le calcul : la réponse porte sur
          // l'ancien texte, on recommence avec le nouveau.
          if (task.title != titre || task.body != note) continue;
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
          // Interrompue parce que l'appli est quittée : place aux tâches
          // demandées ; celle-ci reprendra appli ouverte.
          if (_interrupted) {
            _interrupted = false;
            continue;
          }
          // Arrêtée par l'utilisateur : ce n'est pas une panne.
          if (_stopped) break;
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
      if (!failed &&
          _queue.isEmpty &&
          !busy &&
          _listsDue &&
          _listsAllowed &&
          energy.policy.backgroundAiAllowed(energy.state)) {
        _listsRunning = true;
        _syncHold();
        try {
          await _background(false, () => _computeLists(assistant));
        } catch (e) {
          // Pas de nouvel essai en boucle : au prochain lancement.
          if (!_interrupted && !_stopped) _listsFailed = true;
          _interrupted = false;
          debugPrint('IA : listes non proposées : $e');
        } finally {
          _listsRunning = false;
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
      // Tâche arrivée pendant la recherche de listes : sans cette relance,
      // elle attendait le prochain changement d'état de l'appareil.
      if (!failed && !busy && _next() != null) {
        _scheduleQueue();
      } else if (!st.foreground && !busy) {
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
      'autres_taches': state.allOpenTasks.length - 1,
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
    if (analyzed) {
      await state.markAiAnalyzed(
        taskId,
        note: {
          'raison': s.reason,
          'premier_pas': ?s.firstStep,
          'genre': ?s.genre,
          // Valeurs posées par l'IA : elle ne relancera que celles-là.
          'echeance': ?due,
          if (imp != null) ...{'importance': imp.value, 'base': imp.value},
        },
      );
    }
  }

  // ------------------------------------------------------------- Relance

  String? _relanceJour;

  /// Échéance choisie par l'IA et dépassée : l'importance (si l'IA l'a
  /// choisie aussi) monte d'un niveau, puis d'un autre après une semaine,
  /// pour que la tâche remonte dans la liste au lieu de s'y oublier.
  /// L'échéance dépassée n'est pas repoussée : la décaler en silence
  /// aiderait à repousser. Ce que l'utilisateur a choisi ou corrigé n'est
  /// jamais touché. Sans modèle : aucun calcul, une fois par jour.
  void _relancer() {
    final now = _clock();
    final jour = toIsoDate(now);
    if (_relanceJour == jour) return;
    _relanceJour = jour;
    final t0 = DateTime.utc(now.year, now.month, now.day);
    for (final t in state.allOpenTasks) {
      final note = state.aiNote(t.id);
      final base = note['base'];
      if (base is! int ||
          t.dueDate == null ||
          note['echeance'] != t.dueDate ||
          note['importance'] != t.importance.value ||
          state.isBlocked(t)) {
        continue;
      }
      final d = DateTime.parse(t.dueDate!);
      final retard = t0.difference(DateTime.utc(d.year, d.month, d.day)).inDays;
      if (retard < 1) continue;
      final max = note['genre'] == 'rangement_loisir'
          ? Importance.normal
          : Importance.high;
      final cible = (base + (retard >= 7 ? 2 : 1)).clamp(base, max.value);
      if (cible <= t.importance.value) continue;
      unawaited(_releverImportance(t, note, Importance.fromValue(cible)));
    }
  }

  Future<void> _releverImportance(
    Item t,
    Map<String, dynamic> note,
    Importance imp,
  ) async {
    await state.updateItem(t, (i) => i.importance = imp, origine: 'ia_relance');
    await state.saveAiNote(t.id, {...note, 'importance': imp.value});
  }

  /// Vrai si l'IA a relevé l'importance de cette tâche en retard.
  bool wasBoosted(Item t) {
    final n = state.aiNote(t.id);
    final base = n['base'];
    return base is int &&
        n['importance'] == t.importance.value &&
        t.importance.value > base;
  }

  // -------------------------------------------------------------- Listes

  static const _listsId = 'ia-listes';

  /// Tâches nouvelles sans liste qu'il faut pour relancer un calcul.
  static const _newForLists = 3;

  bool _listsRunning = false;
  bool _listsFailed = false;

  Set<String> _strings(String cle) =>
      ((state.aiRecord(_listsId)[cle] as List?) ?? const [])
          .whereType<String>()
          .toSet();

  /// Personne n'a demandé ces listes : appli ouverte seulement dans la
  /// version Google Play.
  bool get _listsAllowed =>
      !_stopped &&
      (!(userStartedOnly || foregroundOnly) || energy.state.foreground);

  /// Le moment de chercher des listes : assez de tâches sans liste que
  /// l'IA n'a pas encore regardées, et aucune proposition en attente.
  bool get _listsDue {
    if (!backgroundEnabled ||
        !config.autoSuggest ||
        _engine == null ||
        _listsFailed ||
        listProposals.isNotEmpty) {
      return false;
    }
    final vues = _strings('vues');
    return state.allOpenTasks
            .where(
              (t) => state.listById(t.listId) == null && !vues.contains(t.id),
            )
            .length >=
        _newForLists;
  }

  /// Listes proposées par l'IA, en attente de réponse. Les tâches
  /// supprimées ou rangées depuis en sont retirées.
  List<ListProposal> get listProposals {
    final brut = state.aiRecord(_listsId)['propositions'];
    if (brut is! List) return const [];
    final out = <ListProposal>[];
    for (final b in brut) {
      final p = ListProposal.fromJson(b);
      if (p == null) continue;
      if (p.listId != null && state.listById(p.listId) == null) continue;
      final ids = [
        for (final id in p.itemIds)
          if (state.itemById(id) case final i?
              when i.isTask && state.listById(i.listId) == null)
            id,
      ];
      if (!ids.any((id) => !state.itemById(id)!.done)) continue;
      out.add(ListProposal(name: p.name, itemIds: ids, listId: p.listId));
    }
    return out;
  }

  Future<void> _computeLists(Assistant a) async {
    final taches = state.unlistedTasks();
    final refuses = _strings('refusees');
    final sw = Stopwatch()..start();
    final l = await a.proposeLists(taches, [
      for (final x in state.lists) (x, state.sampleTitles(x.id)),
    ], refused: refuses);
    UsageJournal.log('ia_listes', {
      'taches': taches.length,
      'duree_ms': sw.elapsedMilliseconds,
      'propositions': [for (final p in l) '${p.name} (${p.itemIds.length})'],
    });
    await _saveLists(l, refuses, taches.map((t) => t.id).toSet());
  }

  Future<void> _saveLists(
    List<ListProposal> l,
    Set<String> refuses,
    Set<String> vues,
  ) => state.saveAiRecord(_listsId, {
    'propositions': [for (final p in l) p.toJson()],
    'refusees': refuses.toList(),
    'vues': vues.toList(),
  });

  /// Cherche des listes à la demande. Renvoie le nombre de propositions.
  Future<int> askLists() async {
    await run(_computeLists);
    return listProposals.length;
  }

  /// Accepte [p] : la liste est créée si besoin, sous le nom [name], et les
  /// tâches [itemIds] y sont rangées.
  Future<void> acceptList(
    ListProposal p, {
    String? name,
    Iterable<String>? itemIds,
  }) async {
    final nom = (name ?? p.name).trim();
    final existante =
        state.listById(p.listId) ??
        state.lists
            .where((l) => AppState.foldText(l.name) == AppState.foldText(nom))
            .firstOrNull;
    final liste = existante ?? await state.createList(nom, select: false);
    for (final id in itemIds ?? p.itemIds) {
      final i = state.itemById(id);
      if (i != null) {
        await state.updateItem(
          i,
          (x) => x.listId = liste.id,
          origine: 'ia_acceptee',
        );
      }
    }
    await _dropProposal(p);
  }

  /// Refuse [p]. Un nom de nouvelle liste refusé n'est plus proposé.
  Future<void> refuseList(ListProposal p) =>
      _dropProposal(p, refused: p.listId == null);

  Future<void> _dropProposal(ListProposal p, {bool refused = false}) =>
      _saveLists(listProposals.where((x) => x.name != p.name).toList(), {
        ..._strings('refusees'),
        if (refused) p.name,
      }, _strings('vues'));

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
    _interruptTimer?.cancel();
    if (userStartedOnly) ForegroundWork.listenStop(null);
    if (_holding) {
      _holding = false;
      ForegroundWork.end(ForegroundWork.ai);
    }
    unawaited(_engine?.unload());
    super.dispose();
  }
}
