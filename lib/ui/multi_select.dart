import 'package:flutter/services.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../model/models.dart';
import 'app_scope.dart';
import 'format.dart';
import 'item_actions.dart';
import 'item_quick_menu.dart';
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
    if (_ids.isEmpty) return;
    _ids.clear();
    _anchor = null;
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

/// Barre affichée au-dessus de la liste quand des éléments sont
/// sélectionnés : nombre, tout sélectionner, actions groupées.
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
    return Container(
      key: const ValueKey('selection-bar'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 2,
        children: [
          IconButton(
            tooltip: tr('Annuler la sélection (Échap)'),
            icon: const Icon(Icons.close_rounded, size: 20),
            onPressed: sel.clear,
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              n == 1 ? tr('1 sélectionné') : tr('{n} sélectionnés', {'n': n}),
              style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
            ),
          ),
          if (n == 1)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                tr('Cliquez sur d\'autres éléments pour les ajouter'),
                style: TextStyle(color: p.muted),
              ),
            ),
          TextButton(
            onPressed: n == sel.order.length ? null : sel.selectAll,
            child: Text(tr('Tout sélectionner')),
          ),
          if (n == 1 && items.length == 1)
            TextButton.icon(
              key: const ValueKey('selection-edit'),
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: Text(tr('Modifier')),
              onPressed: () {
                final item = items.single;
                sel.clear();
                showItemQuickMenu(context, item);
              },
            ),
          if (isTask)
            TextButton.icon(
              icon: Icon(
                allDone ? Icons.undo_rounded : Icons.check_circle_outline,
                size: 18,
              ),
              label: Text(allDone ? tr('À faire') : tr('Terminer')),
              onPressed: () async {
                await state.setDone(items, !allDone);
                sel.clear();
              },
            ),
          if (isTask)
            PopupMenuButton<Importance>(
              tooltip: tr('Importance'),
              onSelected: (imp) async {
                await state.updateItems(items, (i) => i.importance = imp);
              },
              itemBuilder: (_) => [
                for (final imp in Importance.values.reversed)
                  PopupMenuItem(
                    value: imp,
                    child: Text(
                      imp == Importance.none ? tr('Sans') : imp.label,
                    ),
                  ),
              ],
              child: _BarLabel(Icons.flag_outlined, tr('Importance')),
            ),
          if (isTask)
            PopupMenuButton<int>(
              key: const ValueKey('selection-due'),
              tooltip: tr('Échéance'),
              onSelected: (choice) async {
                final now = DateTime.now();
                final today = DateTime(now.year, now.month, now.day);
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
                await state.updateItems(
                  items,
                  (i) => i.dueDate = date == null ? null : toIsoDate(date),
                );
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 0, child: Text(tr('Aujourd\'hui'))),
                PopupMenuItem(value: 1, child: Text(tr('Demain'))),
                PopupMenuItem(value: 2, child: Text(tr('Lundi prochain'))),
                PopupMenuItem(value: 3, child: Text(tr('Choisir une date…'))),
                PopupMenuItem(value: 4, child: Text(tr('Aucune'))),
              ],
              child: _BarLabel(Icons.event_outlined, tr('Échéance')),
            ),
          PopupMenuButton<String>(
            tooltip: tr('Déplacer'),
            onSelected: (id) async {
              await state.updateItems(
                items,
                (i) => i.listId = id.isEmpty ? null : id,
              );
              sel.clear();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: '', child: Text(tr('Aucune liste'))),
              for (final l in state.lists)
                PopupMenuItem(value: l.id, child: Text(l.name)),
            ],
            child: _BarLabel(Icons.drive_file_move_outline, tr('Déplacer')),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: p.danger),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: Text(tr('Supprimer')),
            onPressed: () => deleteSelection(context, sel),
          ),
        ],
      ),
    );
  }
}

class _BarLabel extends StatelessWidget {
  const _BarLabel(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(color: color)),
        ],
      ),
    );
  }
}
