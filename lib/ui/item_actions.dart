import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import 'ai_scope.dart';
import '../state/app_state.dart';
import 'app_scope.dart';
import 'item_detail.dart' show openItem;
import 'link_picker.dart';
import 'theme.dart';

/// Actions du menu d'un élément.
enum ItemAction {
  open,
  transform,
  createLinked,
  link,
  rephrase,
  split,
  splitTasks,
  merge,
  delete,
}

/// Actions proposées pour un élément (« Scinder » : tâches seulement),
/// sans « Ouvrir ».
List<ItemAction> actionsFor(Item item) => [
  for (final a in ItemAction.values)
    if (a != ItemAction.open &&
        ((a != ItemAction.split && a != ItemAction.splitTasks) || item.isTask))
      a,
];

/// Actions qui transforment l'élément ou font appel à l'IA : présentées à
/// part des actions courantes (demande d'Alyx, 22/12/2026).
bool isTransformOrAi(ItemAction a) =>
    a != ItemAction.open && a != ItemAction.delete;

/// Entrées du menu « ⋮ » d'un élément, en deux groupes titrés :
/// « Actions courantes » puis « Transformer et IA ». [withOpen] ajoute
/// « Ouvrir » aux actions courantes.
List<PopupMenuEntry<ItemAction>> groupedActionEntries(
  BuildContext context,
  Item item, {
  bool withOpen = false,
}) {
  final p = Palette.of(context);
  final all = actionsFor(item);
  final common = [if (withOpen) ItemAction.open, ItemAction.delete];
  final other = all.where(isTransformOrAi).toList();
  PopupMenuEntry<ItemAction> header(String text) => PopupMenuItem(
    enabled: false,
    height: 28,
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: p.muted,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
      ),
    ),
  );
  PopupMenuEntry<ItemAction> entry(ItemAction a) {
    final danger = a == ItemAction.delete;
    return PopupMenuItem(
      key: ValueKey('action-${a.name}'),
      value: a,
      height: 38,
      child: Row(
        children: [
          Icon(actionIcon(a), size: 18, color: danger ? p.danger : p.muted),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              actionLabel(a, item),
              style: danger ? TextStyle(color: p.danger) : null,
            ),
          ),
        ],
      ),
    );
  }

  return [
    header(tr('Actions courantes')),
    for (final a in common) entry(a),
    const PopupMenuDivider(),
    header(tr('Transformer et IA')),
    for (final a in other) entry(a),
  ];
}

String actionLabel(ItemAction action, Item item) {
  final isMemo = item.kind == ItemKind.memo;
  return switch (action) {
    ItemAction.transform =>
      isMemo ? tr('Transformer en tâche') : tr('Transformer en mémo'),
    ItemAction.createLinked =>
      isMemo ? tr('Créer une tâche liée') : tr('Créer un mémo lié'),
    ItemAction.link => isMemo ? tr('Lier à une tâche…') : tr('Lier à un mémo…'),
    ItemAction.rephrase => tr('Reformuler (IA)'),
    ItemAction.split => tr('Proposer des étapes (IA)'),
    ItemAction.splitTasks => tr('Scinder en plusieurs tâches (IA)'),
    ItemAction.merge =>
      isMemo
          ? tr('Fusionner avec un mémo… (IA)')
          : tr('Fusionner avec une tâche… (IA)'),
    ItemAction.delete => tr('Supprimer'),
    ItemAction.open => tr('Ouvrir'),
  };
}

IconData actionIcon(ItemAction action) => switch (action) {
  ItemAction.transform => Icons.swap_horiz,
  ItemAction.createLinked => Icons.add_link,
  ItemAction.link => Icons.link,
  ItemAction.rephrase => Icons.edit_note,
  ItemAction.split => Icons.checklist,
  ItemAction.splitTasks => Icons.call_split,
  ItemAction.merge => Icons.call_merge,
  ItemAction.delete => Icons.delete_outline,
  ItemAction.open => Icons.open_in_new_rounded,
};

/// Exécute une action et affiche un court message de confirmation.
///
/// Renvoie `true` si l'élément affiché n'existe plus sous sa forme
/// d'origine (supprimé), pour que l'écran de détail puisse se fermer.
Future<bool> runItemAction(
  BuildContext context,
  ItemAction action,
  Item item,
) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  switch (action) {
    case ItemAction.open:
      await openItem(context, item);
      return false;
    case ItemAction.transform:
      final target = item.kind.other;
      await state.transform(item);
      say(
        target == ItemKind.task
            ? tr('Mémo transformé en tâche')
            : tr('Tâche transformée en mémo'),
      );
      return false;
    case ItemAction.createLinked:
      final created = await state.createLinked(item);
      say(created.isTask ? tr('Tâche liée créée') : tr('Mémo lié créé'));
      return false;
    case ItemAction.link:
      final other = await showLinkPicker(context, item);
      if (other != null) {
        await state.link(item, other);
        say(tr('Lien créé'));
      }
      return false;
    case ItemAction.rephrase:
      final ai = AiScope.read(context);
      final proposal = await _guardAi(
        context,
        () => ai.run((a) => a.rephrase(item)),
      );
      if (proposal == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: tr('Nouveau titre proposé'),
        content: Text(proposal),
        action: tr('Remplacer'),
      );
      if (ok) {
        await state.updateItem(item, (i) => i.title = proposal);
        say(tr('Titre remplacé'));
      }
      return false;
    case ItemAction.split:
      final ai = AiScope.read(context);
      final steps = await _guardAi(context, () => ai.run((a) => a.split(item)));
      if (steps == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: tr('Étapes proposées'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < steps.length; i++)
              Text('${i + 1}. ${steps[i]}'),
            const SizedBox(height: 12),
            Text(
              tr(
                'Elles s\'ajoutent aux étapes de la tâche, à cocher au fur et à mesure.',
              ),
            ),
          ],
        ),
        action: tr('Ajouter {length} étapes', {'length': steps.length}),
      );
      if (ok) {
        await state.addSteps(item, steps);
        say(tr('{length} étapes ajoutées', {'length': steps.length}));
      }
      return false;
    case ItemAction.splitTasks:
      final ai = AiScope.read(context);
      final titles = await _guardAi(
        context,
        () => ai.run((a) => a.split(item)),
      );
      if (titles == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: tr('Tâches proposées'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < titles.length; i++)
              Text('${i + 1}. ${titles[i]}'),
            const SizedBox(height: 12),
            Text(
              tr(
                '« {title} » est remplacée par ces tâches séparées, dans la même liste.',
                {'title': item.title},
              ),
            ),
          ],
        ),
        action: tr('Créer {length} tâches', {'length': titles.length}),
      );
      if (!ok) return false;
      final (created, batch) = await state.splitIntoTasks(item, titles);
      showUndoDelete(
        messenger,
        state,
        batch,
        tr('Tâche scindée en {length} tâches', {'length': titles.length}),
        alsoRemove: created,
      );
      return true;
    case ItemAction.merge:
      final other = await showItemPicker(
        context,
        title: tr('Fusionner avec…'),
        emptyText: tr('Aucun élément disponible'),
        candidates: (q) => state.mergeCandidates(item, q),
      );
      if (other == null || !context.mounted) return false;
      final ai = AiScope.read(context);
      final merged = await _guardAi(
        context,
        () => ai.run((a) => a.merge(item, other)),
      );
      if (merged == null || !context.mounted) return false;
      final ok = await _confirm(
        context,
        title: tr('Fusion proposée'),
        content: Text(
          tr(
            '{title}\n\n{body}\n\n« {title2} » sera supprimé ; ses liens et dépendances sont repris.',
            {'title': merged.title, 'body': merged.body, 'title2': other.title},
          ),
        ),
        action: tr('Fusionner'),
      );
      if (ok) {
        await state.mergeItems(
          item,
          other,
          title: merged.title,
          body: merged.body,
        );
        say(tr('Éléments fusionnés'));
      }
      return false;
    case ItemAction.delete:
      final batch = await state.deleteItem(item);
      showUndoDelete(
        messenger,
        state,
        batch,
        item.isTask ? tr('Tâche supprimée') : tr('Mémo supprimé'),
      );
      return true;
  }
}

/// Lance une action d'IA ; en cas d'échec, affiche le message et renvoie
/// `null`.
Future<T?> _guardAi<T>(BuildContext context, Future<T> Function() f) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(
    SnackBar(
      content: Text(tr('L\'IA réfléchit…')),
      duration: Duration(minutes: 2),
    ),
  );
  try {
    return await f();
  } catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$e')));
    return null;
  } finally {
    messenger?.hideCurrentSnackBar();
  }
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required Widget content,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

/// Bouton « ⋮ » donnant accès aux actions d'un élément.
class ItemActionsButton extends StatelessWidget {
  const ItemActionsButton({
    super.key,
    required this.item,
    this.onDeleted,
    this.compact = false,
  });

  final Item item;
  final VoidCallback? onDeleted;

  /// Petit bouton « … » pour les lignes des listes.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ItemAction>(
      tooltip: tr('Actions'),
      icon: Icon(compact ? Icons.more_horiz_rounded : Icons.more_vert_rounded),
      iconSize: compact ? 18 : 20,
      padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
      style: compact
          ? IconButton.styleFrom(
              minimumSize: const Size(28, 24),
              fixedSize: const Size(28, 24),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          : null,
      position: PopupMenuPosition.under,
      onSelected: (a) async {
        final gone = await runItemAction(context, a, item);
        if (gone) onDeleted?.call();
      },
      itemBuilder: (context) => groupedActionEntries(context, item),
    );
  }
}

/// Message « … supprimé » avec un bouton Annuler (pendant 8 secondes).
void showUndoDelete(
  ScaffoldMessengerState? messenger,
  AppState state,
  DeletedBatch batch,
  String text, {
  List<Item> alsoRemove = const [],
}) {
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  final shown = messenger.showSnackBar(
    SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 8),
      action: SnackBarAction(
        label: tr('Annuler'),
        onPressed: () async {
          await state.undoDelete(batch);
          if (alsoRemove.isNotEmpty) await state.deleteItems(alsoRemove);
        },
      ),
    ),
  );
  // Avec l'accessibilité active (TalkBack, outils de test), Flutter garde
  // un message à bouton jusqu'à ce qu'on le ferme : il masquait le champ
  // « Nouvelle tâche » (Pixel 8, 12/12/2026). Fermé après 10 s dans tous
  // les cas.
  var closed = false;
  final timer = Timer(const Duration(seconds: 10), () {
    if (!closed && messenger.mounted) messenger.hideCurrentSnackBar();
  });
  shown.closed.then((_) {
    closed = true;
    timer.cancel();
  });
}
