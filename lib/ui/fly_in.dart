import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Texte d'un élément que l'on vient de valider dans le champ d'ajout :
/// il « part » du champ et glisse jusqu'à sa ligne dans la liste (demande
/// d'Alyx, 21/12/2026).
class AddFlight {
  const AddFlight({required this.text, required this.from, this.onLaunch});

  final String text;

  /// Appelé à l'image où le texte se met à voler : le champ se vide à ce
  /// moment-là, pas avant (sinon le texte disparaissait une image, puis
  /// réapparaissait en vol).
  final VoidCallback? onLaunch;

  /// Position du texte dans le champ, en coordonnées globales.
  final Offset from;

  /// Position globale du texte saisi dans le champ qui porte [fieldKey].
  static Offset? textOrigin(GlobalKey fieldKey) {
    final root = fieldKey.currentContext?.findRenderObject();
    if (root == null) return null;
    RenderEditable? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderEditable) {
        found = o;
        return;
      }
      o.visitChildren(visit);
    }

    visit(root);
    final box = found ?? (root is RenderBox ? root : null);
    if (box == null || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero);
  }
}

/// Fait voler [text] depuis [from] jusqu'à la position actuelle de
/// [target] (recalculée à chaque image : la liste peut défiler pendant le
/// vol). Le texte attend d'abord [hold] à sa place dans le champ, le temps
/// que la liste amène la ligne à la vue.
class FlyingText {
  FlyingText({
    required this.overlay,
    required this.text,
    required this.style,
    required this.from,
    required this.target,
    required this.animation,
    this.background,
    this.onLaunch,
  });

  final VoidCallback? onLaunch;

  /// Fond derrière le texte en vol, pour qu'il reste lisible quand il
  /// passe sur les autres lignes.
  final Color? background;

  static const _pad = EdgeInsets.symmetric(horizontal: 6, vertical: 2);

  final OverlayState overlay;
  final String text;
  final TextStyle? style;
  final Offset from;
  final GlobalKey target;

  /// 0 → 1 sur toute la durée du vol.
  final Animation<double> animation;

  /// Le texte décolle du champ sans attendre (0.3.10 : avant, il restait
  /// 0,25 s dans le champ, puis glissait dans une petite bulle blanche).
  static const hold = 0.0;

  /// Hauteur de la courbe du trajet : le texte se soulève du champ puis
  /// se pose dans sa ligne, même quand elle est juste au-dessus.
  static const arc = 16.0;

  OverlayEntry? _entry;
  Offset? _lastTarget;

  void show() {
    _entry = OverlayEntry(
      builder: (context) => AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final overlayBox = overlay.context.findRenderObject() as RenderBox?;
          final t = animation.value;
          final move = Curves.fastOutSlowIn.transform(
            ((t - hold) / (1 - hold)).clamp(0.0, 1.0),
          );
          final to = _targetOrigin() ?? _lastTarget ?? from;
          final lift = math.sin(math.pi * move) * arc;
          final global =
              Offset.lerp(from, to, move)! - Offset(_pad.left, _pad.top + lift);
          final local = overlayBox == null
              ? global
              : overlayBox.globalToLocal(global);
          final width = overlayBox == null
              ? 300.0
              : (overlayBox.size.width - local.dx - 16).clamp(40.0, 2000.0);
          return Positioned(
            left: local.dx,
            top: local.dy,
            width: width + _pad.horizontal,
            child: IgnorePointer(
              child: Align(
                alignment: Alignment.topLeft,
                child: Material(
                  color: background ?? Colors.transparent,
                  elevation: background == null ? 0 : 2,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: _pad,
                    child: Text(
                      text,
                      key: const ValueKey('flying-text'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    overlay.insert(_entry!);
    onLaunch?.call();
  }

  Offset? _targetOrigin() {
    final box = target.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return _lastTarget = box.localToGlobal(Offset.zero);
  }

  void remove() {
    final entry = _entry;
    _entry = null;
    if (entry == null) return;
    // Pas de changement de l'overlay pendant la construction des widgets.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => entry.remove());
    } else {
      entry.remove();
    }
  }
}
