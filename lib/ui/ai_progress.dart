import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../ai/ai_controller.dart';
import 'ai_scope.dart';
import 'theme.dart';

/// Ligne « L'IA analyse les tâches : 2 sur 5 » au-dessus de la liste,
/// tant que des tâches attendent l'IA. Sans elle, rien ne montrait que
/// l'IA travaillait, ni qu'elle était en pause (Alyx, 11/12/2026).
class AiProgressBanner extends StatelessWidget {
  const AiProgressBanner({super.key, required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ai = AiScope.maybeOf(context);
    if (ai == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final pr = ai.backgroundProgress;
        if (pr == null) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: _AiProgressCard(progress: pr, controller: ai),
        );
      },
    );
  }
}

class _AiProgressCard extends StatelessWidget {
  const _AiProgressCard({required this.progress, required this.controller});

  final AiProgress progress;
  final AiController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final pr = progress;
    final waiting = pr.remaining == 1
        ? tr('1 tâche en attente')
        : tr('{v} tâches en attente', {'v': pr.remaining});
    final (String title, String detail, IconData? icon) = pr.paused
        ? (
            controller.energy.state.powerSave
                ? tr(
                    "Analyse par l'IA en pause : économiseur de batterie actif",
                  )
                : tr("Analyse par l'IA en pause : batterie sous 20 %"),
            waiting,
            Icons.pause_circle_outline_rounded,
          )
        : pr.stalled
        ? (
            tr("L'IA n'a pas pu analyser une tâche : nouvel essai plus tard"),
            controller.lastError ?? waiting,
            Icons.error_outline_rounded,
          )
        : (
            tr("L'IA analyse les tâches : {done} sur {total}", {
              'done': pr.done,
              'total': pr.total,
            }),
            _eta(pr.eta),
            null,
          );
    return Container(
      key: const ValueKey('ai-progress'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null)
                Icon(icon, size: 18, color: p.accent)
              else
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: p.accent,
                  ),
                ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: p.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!pr.paused && !pr.stalled) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: pr.total == 0 ? null : pr.done / pr.total,
                minHeight: 3,
                color: p.accent,
                backgroundColor: p.line,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Temps restant, mesuré sur les tâches déjà faites de cette série.
  static String _eta(Duration? eta) {
    if (eta == null) return '';
    final min = (eta.inSeconds / 60).ceil();
    if (min <= 1) return tr("Reste moins d'une minute");
    return tr('Reste environ {v} min', {'v': min});
  }
}
