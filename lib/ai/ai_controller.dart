import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/database.dart';
import '../energy/energy_monitor.dart';
import '../energy/energy_policy.dart';
import '../model/models.dart';
import '../state/app_state.dart';
import 'ai_engine.dart';
import 'assistant.dart';

enum AiMode {
  none('Désactivée (règles simples)'),
  managed('llama.cpp sur cet ordinateur'),
  server('Serveur local (cet ordinateur ou le réseau local)');

  const AiMode(this.label);
  final String label;
}

/// Réglages de l'IA, enregistrés dans la base locale (rien de secret).
class AiConfig {
  const AiConfig({
    this.mode = AiMode.none,
    this.serverPath = '',
    this.modelPath = '',
    this.serverUrl = 'http://127.0.0.1:8080',
    this.threads,
    this.autoSuggest = true,
  });

  final AiMode mode;
  final String serverPath;
  final String modelPath;
  final String serverUrl;
  final int? threads;

  /// Proposer automatiquement des suggestions pour les nouvelles tâches,
  /// quand l'énergie le permet.
  final bool autoSuggest;

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'server_path': serverPath,
    'model_path': modelPath,
    'server_url': serverUrl,
    'threads': threads,
    'auto_suggest': autoSuggest,
  };

  factory AiConfig.fromJson(Map<String, dynamic> j) => AiConfig(
    mode: AiMode.values.byName(j['mode'] as String? ?? 'none'),
    serverPath: j['server_path'] as String? ?? '',
    modelPath: j['model_path'] as String? ?? '',
    serverUrl: j['server_url'] as String? ?? 'http://127.0.0.1:8080',
    threads: j['threads'] as int?,
    autoSuggest: j['auto_suggest'] as bool? ?? true,
  );
}

/// Pilote l'IA : réglages, moteur, file de suggestions de fond, économie
/// d'énergie (le modèle est déchargé après une période d'inactivité).
class AiController extends ChangeNotifier {
  AiController({
    required this.db,
    required this.state,
    EnergyMonitor? energy,
    this.backgroundEnabled = true,
    @visibleForTesting AiEngine Function(AiConfig)? engineFactory,
  }) : energy =
           energy ?? EnergyMonitor.fixed(const EnergyState(charging: true)),
       _engineFactory = engineFactory ?? _defaultEngine {
    this.energy.addListener(_onEnergy);
    state.addListener(_onState);
  }

  final AppDatabase db;
  final AppState state;
  final EnergyMonitor energy;
  final bool backgroundEnabled;
  final AiEngine Function(AiConfig) _engineFactory;

  AiConfig config = const AiConfig();
  AiEngine? _engine;
  Assistant assistant = Assistant(null);

  bool busy = false;
  String? lastError;

  final Set<String> _seen = {};
  final List<String> _queue = [];
  bool _draining = false;
  Timer? _idle;
  Timer? _queueTimer;

  static AiEngine _defaultEngine(AiConfig c) => switch (c.mode) {
    AiMode.managed => ManagedLlamaEngine(
      serverPath: c.serverPath,
      modelPath: c.modelPath,
      threads: c.threads,
    ),
    AiMode.server => LocalServerEngine(Uri.parse(c.serverUrl)),
    AiMode.none => throw StateError('pas de moteur'),
  };

  bool get hasModel => _engine != null;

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
    // Les tâches antérieures à la mise en service de l'IA ne sont pas
    // analysées en masse. Celles créées depuis (y compris sur un autre
    // appareil, reçues par la synchronisation) le sont.
    final since = int.tryParse(await db.getMeta('ai_since') ?? '');
    for (final t in state.openTasks) {
      if (since == null || t.createdAt < since) _seen.add(t.id);
    }
    notifyListeners();
    _onState();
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
      for (final t in state.openTasks) {
        _seen.add(t.id);
      }
    }
    notifyListeners();
  }

  Future<void> _apply(AiConfig c) async {
    await _engine?.unload();
    config = c;
    _engine = c.mode == AiMode.none ? null : _engineFactory(c);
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
    try {
      return await action(assistant);
    } catch (e) {
      lastError = e is AiException ? e.message : '$e';
      rethrow;
    } finally {
      busy = false;
      _armIdle();
      notifyListeners();
    }
  }

  /// Décharge le modèle après un temps d'inactivité, plus court sur
  /// batterie.
  void _armIdle() {
    _idle?.cancel();
    if (_engine == null) return;
    _idle = Timer(energy.policy.aiUnloadAfter(energy.state), () {
      if (!busy) _engine?.unload();
    });
  }

  // ------------------------------------------------- Suggestions de fond

  void _onState() {
    if (!backgroundEnabled || !config.autoSuggest || _engine == null) return;
    for (final t in state.openTasks) {
      if (_seen.add(t.id) &&
          !state.hasSuggestionRecord(t.id) &&
          (t.dueDate == null ||
              t.importance == Importance.none ||
              t.estimateMinutes == null)) {
        _queue.add(t.id);
      }
    }
    _scheduleQueue();
  }

  void _onEnergy() {
    final s = energy.state;
    if (!s.foreground && !s.charging) {
      // En arrière-plan sur batterie : on libère tout de suite la mémoire.
      _idle?.cancel();
      if (!busy) _engine?.unload();
    }
    _scheduleQueue();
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
    try {
      while (_queue.isNotEmpty &&
          !busy &&
          energy.policy.backgroundAiAllowed(energy.state)) {
        final id = _queue.removeAt(0);
        final task = state.itemById(id);
        if (task == null || !task.isTask || task.done) continue;
        if (state.hasSuggestionRecord(id)) continue;
        try {
          final s = await assistant.suggest(
            task,
            state.openTasks,
            DateTime.now(),
          );
          await storeSuggestion(id, s);
        } catch (e) {
          lastError = e is AiException ? e.message : '$e';
          notifyListeners();
          break;
        }
      }
    } finally {
      _draining = false;
      _armIdle();
    }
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
    });
    if (deps) {
      for (final id in s.dependsOn) {
        final other = state.itemById(id);
        if (other != null) await state.addDependency(task, other);
      }
    }
    await state.clearSuggestion(task.id);
  }

  Future<void> dismissSuggestion(String taskId) =>
      state.clearSuggestion(taskId);

  /// Teste si un fichier existe (pour l'écran de réglages).
  static bool fileExists(String path) =>
      path.isNotEmpty && File(path).existsSync();

  @override
  void dispose() {
    energy.removeListener(_onEnergy);
    state.removeListener(_onState);
    _idle?.cancel();
    _queueTimer?.cancel();
    unawaited(_engine?.unload());
    super.dispose();
  }
}
