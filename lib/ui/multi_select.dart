import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'link_picker.dart';
import 'theme.dart';

/// Sélection de plusieurs tâches ou mémos dans une liste, comme dans
/// l'Explorateur Windows : Ctrl+clic ajoute ou retire un élément, Maj+clic
/// sélectionne une plage, Ctrl+A sélectionne tout, Échap annule, Suppr
/// supprime. Pour commencer sans clavier : appui long (téléphone et PC) ou
/// « Sélectionner » dans le menu du clic droit ; ensuite un simple clic ou
/// appui ajoute ou retire un élément. Un seul élément choisi : « Modifier »
/// ouvre son menu rapide.
class MultiSelection extends ChangeNotifier {
  final Set<String> _ids = {};
  String? _anchor;

  /// Ordre d'affichage des éléments (pour Maj+clic et Ctrl+A).
  List<String> order = const [];

  Set<String> get ids => Set.unmodifiable(_ids);
  bool get active => _ids.isNotEmpty;
  int get length => _ids.length;
  bool contains(String id) => _ids.contains(id);

  void toggle(String id) {
    if (!_ids.remove(id)) _ids.add(id);
    _anchor = id;
    notifyListeners();
  }

  /// Sélectionne la plage entre le dernier élément cliqué et [id].
  void extendTo(String id) {
    final a = _anchor == null ? -1 : order.indexOf(_anchor!);
    final b = order.indexOf(id);
    if (a < 0 || b < 0) {
      toggle(id);
      return;
    }
    final (lo, hi) = a <= b ? (a, b) : (b, a);
    _ids.addAll(order.sublist(lo, hi + 1));
    notifyListeners();
  }

  void selectAll() {
    _ids.addAll(order);
    notifyListeners();
  }

  void clear() {
    if (_ids.isEmpty && pending.isEmpty) return;
    _ids.clear();
    _anchor = null;
    pending = PendingEdits();
    notifyListeners();
  }

  /// Modifications choisies dans la barre de sélection, appliquées
  /// seulement par « Valider » (demande d'Alyx, 22/12/2026). Retour, Échap
  /// ou un appui hors de la barre referment sans rien changer.
  PendingEdits pending = PendingEdits();

  /// Change une modification en attente.
  void edit(void Function(PendingEdits) change) {
    change(pending);
    notifyListeners();
  }

  /// Retire les éléments qui ne sont plus affichés.
  void retainVisible() {
    final visible = order.toSet();
    final before = _ids.length;
    _ids.removeWhere((id) => !visible.contains(id));
    if (_ids.length != before) notifyListeners();
  }
}

/// Modifications en attente dans la barre de sélection.
class PendingEdits {
  Importance? importance;

  /// Échéance choisie (`dueSet`) : une date ISO, ou `null` pour « Aucune ».
  bool dueSet = false;
  String? due;

  /// Liste choisie (`listSet`) : un identifiant, ou `null` pour « Aucune ».
  bool listSet = false;
  String? listId;

  /// Étapes à ajouter à chaque tâche choisie.
  List<String> steps = [];

  /// Éléments à lier à chaque élément choisi.
  List<Item> links = [];

  bool get isEmpty =>
      importance == null &&
      !dueSet &&
      !listSet &&
      steps.isEmpty &&
      links.isEmpty;
}

class MultiSelectScope extends InheritedNotifier<MultiSelection> {
  const MultiSelectScope({
    super.key,
    required MultiSelection selection,
    required super.child,
  }) : super(notifier: selection);

  static MultiSelection? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MultiSelectScope>()?.notifier;
}

/// Gère un clic sur un élément d'une liste. Renvoie `true` si le clic a
/// servi à la sélection (l'élément ne doit alors pas s'ouvrir).
bool handleSelectionTap(BuildContext context, Item item) {
  final sel = MultiSelectScope.maybeOf(context);
  if (sel == null) return false;
  final keys = HardwareKeyboard.instance;
  if (keys.isShiftPressed) {
    sel.extendTo(item.id);
    return true;
  }
  if (keys.isControlPressed || keys.isMetaPressed) {
    sel.toggle(item.id);
    return true;
  }
  if (sel.active) {
    // Sélection en cours : un clic (ou appui) simple ajoute ou retire
    // l'élément, sur PC comme sur téléphone. Avant la 0.3.6, sur PC, il
    // annulait la sélection et ouvrait l'élément : on ne pouvait en
    // choisir plusieurs qu'avec Ctrl (retour d'Alyx, 21/12/2026).
    sel.toggle(item.id);
    return true;
  }
  return false;
}

bool isDesktop(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.macOS => true,
  _ => false,
};

class _SelectAllIntent extends Intent {
  const _SelectAllIntent();
}

class _ClearIntent extends Intent {
  const _ClearIntent();
}

class _DeleteIntent extends Intent {
  const _DeleteIntent();
}

/// Raccourcis clavier de la sélection, autour d'une liste. Inactifs quand
/// le curseur est dans un champ de texte (Ctrl+A y sélectionne le texte).
class SelectionShortcuts extends StatelessWidget {
  const SelectionShortcuts({
    super.key,
    required this.selection,
    required this.child,
  });

  final MultiSelection selection;
  final Widget child;

  static bool _typing() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyA, control: true):
            _SelectAllIntent(),
        SingleActivator(LogicalKeyboardKey.keyA, meta: true):
            _SelectAllIntent(),
        SingleActivator(LogicalKeyboardKey.escape): _ClearIntent(),
        SingleActivator(LogicalKeyboardKey.delete): _DeleteIntent(),
      },
      child: Actions(
        actions: {
          _SelectAllIntent: _When<_SelectAllIntent>(
            () => !_typing(),
            (_) => selection.selectAll(),
          ),
          _ClearIntent: _When<_ClearIntent>(
            () => selection.active,
            (_) => selection.clear(),
          ),
          _DeleteIntent: _When<_DeleteIntent>(
            () => selection.active && !_typing(),
            (_) => deleteSelection(context, selection),
          ),
        },
        child: Focus(child: child),
      ),
    );
  }
}

class _When<T extends Intent> extends Action<T> {
  _When(this._enabled, this._run);

  final bool Function() _enabled;
  final void Function(T) _run;

  @override
  bool isEnabled(T intent) => _enabled();

  @override
  bool consumesKey(T intent) => _enabled();

  @override
  Object? invoke(T intent) {
    _run(intent);
    return null;
  }
}

Future<void> deleteSelection(
  BuildContext context,
  MultiSelection selection,
) async {
  final state = AppScope.read(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final items = [for (final id in selection.ids) ?state.itemById(id)];
  selection.clear();
  if (items.isEmpty) return;
  final batch = await state.deleteItems(items);
  showUndoDelete(
    messenger,
    state,
    batch,
    items.length == 1
        ? tr('1 élément supprimé')
        : tr('{length} éléments supprimés', {'length': items.length}),
  );
}

/// Applique les modifications en attente à la sélection, puis la ferme.
Future<void> validateSelection(
  BuildContext context,
  MultiSelection selection,
) async {
  final state = AppScope.read(context);
  final items = [for (final id in selection.ids) ?state.itemById(id)];
  final e = selection.pending;
  selection.clear();
  if (items.isEmpty || e.isEmpty) return;
  final tasks = items.where((i) => i.isTask).toList();
  if (e.importance != null || e.dueSet) {
    await state.updateItems(tasks, (i) {
      if (e.importance != null) i.importance = e.importance!;
      if (e.dueSet) i.dueDate = e.due;
    });
  }
  if (e.listSet) {
    await state.updateItems(items, (i) => i.listId = e.listId);
  }
  if (e.steps.isNotEmpty) {
    for (final t in tasks) {
      final current = state.itemById(t.id);
      if (current != null) await state.addSteps(current, e.steps);
    }
  }
  for (final other in e.links) {
    for (final i in items) {
      if (i.kind != other.kind) await state.link(i, other);
    }
  }
}

/// Barre affichée PAR-DESSUS la liste quand des éléments sont
/// sélectionnés (elle ne décale plus les lignes, demande d'Alyx du
/// 22/12/2026) : nombre, modifications à valider, actions.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.kind});

  final ItemKind kind;

  @override
  Widget build(BuildContext context) {
    final sel = MultiSelectScope.maybeOf(context);
    if (sel == null || !sel.active) return const SizedBox.shrink();
    final state = AppScope.of(context);
    final p = Palette.of(context);
    final items = [for (final id in sel.ids) ?state.itemById(id)];
    final isTask = kind == ItemKind.task;
    final allDone = isTask && items.every((i) => i.done);
    final n = sel.length;
    final e = sel.pending;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    String chosen(String label, String? value) =>
        value == null ? label : '$label : $value';

    return PopScope(
      // Retour (Android) : ferme la sélection sans rien changer.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) sel.clear();
      },
      child: Material(
        key: const ValueKey('selection-bar'),
        color: p.accentSoft,
        elevation: 6,
        shadowColor: Colors.black38,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, right: 8),
                child: Text(
                  n == 1
                      ? tr('1 sélectionné')
                      : tr('{n} sélectionnés', {'n': n}),
                  style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
                ),
              ),
              if (n == 1)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    isDesktop(context)
                        ? tr('Cliquez sur d\'autres éléments pour les ajouter')
                        : tr('Touchez d\'autres éléments pour les ajouter'),
                    style: TextStyle(color: p.muted),
                  ),
                ),
              if (isTask)
                PopupMenuButton<int>(
                  key: const ValueKey('selection-due'),
                  tooltip: tr('Échéance'),
                  onSelected: (choice) async {
                    DateTime? date;
                    switch (choice) {
                      case 0:
                        date = today;
                      case 1:
                        date = today.add(const Duration(days: 1));
                      case 2:
                        date = today.add(Duration(days: 8 - today.weekday));
                      case 3:
                        date = await showDatePicker(
                          context: context,
                          initialDate: today,
                          firstDate: DateTime(today.year - 5),
                          lastDate: DateTime(today.year + 10),
                        );
                        if (date == null) return;
                      default:
                        date = null;
                    }
                    sel.edit((e) {
                      e.dueSet = true;
                      e.due = date == null ? null : toIsoDate(date);
                    });
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 0, child: Text(tr('Aujourd\'hui'))),
                    PopupMenuItem(value: 1, child: Text(tr('Demain'))),
                    PopupMenuItem(value: 2, child: Text(tr('Lundi prochain'))),
                    PopupMenuItem(
                      value: 3,
                      child: Text(tr('Choisir une date…')),
                    ),
                    PopupMenuItem(value: 4, child: Text(tr('Aucune'))),
                  ],
                  child: _BarLabel(
                    Icons.event_outlined,
                    chosen(
                      tr('Échéance'),
                      !e.dueSet
                          ? null
                          : e.due == null
                          ? tr('Aucune')
                          : formatDue(e.due!, now),
                    ),
                    pending: e.dueSet,
                  ),
                ),
              if (isTask)
                PopupMenuButton<Importance>(
                  key: const ValueKey('selection-importance'),
                  tooltip: tr('Importance'),
                  onSelected: (imp) => sel.edit((e) => e.importance = imp),
                  itemBuilder: (_) => [
                    for (final imp in Importance.values.reversed)
                      PopupMenuItem(
                        value: imp,
                        child: Text(
                          imp == Importance.none ? tr('Sans') : imp.label,
                        ),
                      ),
                  ],
                  child: _BarLabel(
                    Icons.flag_outlined,
                    chosen(
                      tr('Importance'),
                      e.importance == null
                          ? null
                          : e.importance == Importance.none
                          ? tr('Sans')
                          : e.importance!.label,
                    ),
                    pending: e.importance != null,
                  ),
                ),
              if (isTask)
                _BarButton(
                  key: const ValueKey('selection-steps'),
                  icon: Icons.checklist_rounded,
                  label: e.steps.isEmpty
                      ? tr('Ajouter des étapes')
                      : tr('Étapes : +{n}', {'n': e.steps.length}),
                  pending: e.steps.isNotEmpty,
                  onPressed: () async {
                    final steps = await askSteps(context);
                    if (steps.isNotEmpty) {
                      sel.edit((e) => e.steps = [...e.steps, ...steps]);
                    }
                  },
                ),
              _BarButton(
                key: const ValueKey('selection-link'),
                icon: Icons.link_rounded,
                label: e.links.isEmpty
                    ? (isTask ? tr('Lier un mémo') : tr('Lier une tâche'))
                    : tr('Liens : +{n}', {'n': e.links.length}),
                pending: e.links.isNotEmpty,
                onPressed: () async {
                  final other = await showLinkPicker(context, items.first);
                  if (other != null && !e.links.any((l) => l.id == other.id)) {
                    sel.edit((e) => e.links = [...e.links, other]);
                  }
                },
              ),
              if (state.lists.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: tr('Liste'),
                  onSelected: (id) => sel.edit((e) {
                    e.listSet = true;
                    e.listId = id.isEmpty ? null : id;
                  }),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: '', child: Text(tr('Aucune liste'))),
                    for (final l in state.lists)
                      PopupMenuItem(value: l.id, child: Text(l.name)),
                  ],
                  child: _BarLabel(
                    Icons.drive_file_move_outline,
                    chosen(
                      tr('Liste'),
                      !e.listSet
                          ? null
                          : e.listId == null
                          ? tr('Aucune')
                          : state.lists
                                .where((l) => l.id == e.listId)
                                .firstOrNull
                                ?.name,
                    ),
                    pending: e.listSet,
                  ),
                ),
              // « Terminer » : seulement pour plusieurs tâches (une seule se
              // coche par son rond).
              if (isTask && n > 1)
                _BarButton(
                  icon: allDone
                      ? Icons.undo_rounded
                      : Icons.check_circle_outline,
                  label: allDone ? tr('À faire') : tr('Terminer'),
                  onPressed: () async {
                    sel.clear();
                    await state.setDone(items, !allDone);
                  },
                ),
              _BarButton(
                icon: Icons.delete_outline_rounded,
                label: tr('Supprimer'),
                color: p.danger,
                onPressed: () => deleteSelection(context, sel),
              ),
              if (n == 1 && items.length == 1)
                PopupMenuButton<ItemAction>(
                  key: const ValueKey('selection-more'),
                  tooltip: tr('Autres actions'),
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (a) {
                    final item = items.single;
                    sel.clear();
                    runItemAction(context, a, item);
                  },
                  itemBuilder: (context) =>
                      groupedActionEntries(
                        context,
                        items.single,
                        withOpen: true,
                      )..removeWhere(
                        (x) =>
                            x is PopupMenuItem<ItemAction> &&
                            x.value == ItemAction.delete,
                      ),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: FilledButton.icon(
                  key: const ValueKey('selection-validate'),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text(tr('Valider')),
                  onPressed: () => validateSelection(context, sel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Demande une ou plusieurs étapes (une par ligne).
Future<List<String>> askSteps(BuildContext context) async {
  final text = await showDialog<String>(
    context: context,
    builder: (_) => const _StepsDialog(),
  );
  if (text == null) return const [];
  return [
    for (final l in const LineSplitter().convert(text))
      if (l.trim().isNotEmpty) l.trim(),
  ];
}

class _StepsDialog extends StatefulWidget {
  const _StepsDialog();

  @override
  State<_StepsDialog> createState() => _StepsDialogState();
}

class _StepsDialogState extends State<_StepsDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Ajouter des étapes')),
      content: SizedBox(
        width: 360,
        child: TextField(
          key: const ValueKey('steps-input'),
          controller: _controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          decoration: InputDecoration(hintText: tr('Une étape par ligne')),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Annuler')),
        ),
        FilledButton(
          key: const ValueKey('steps-ok'),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(tr('Ajouter')),
        ),
      ],
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
    this.pending = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onPressed,
      child: _BarLabel(icon, label, color: color, pending: pending),
    );
  }
}

class _BarLabel extends StatelessWidget {
  const _BarLabel(this.icon, this.text, {this.color, this.pending = false});

  final IconData icon;
  final String text;
  final Color? color;

  /// Modification choisie, en attente de « Valider » : texte en gras.
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: c),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: c,
              fontWeight: pending ? FontWeight.w700 : null,
            ),
          ),
        ],
      ),
    );
  }
}
