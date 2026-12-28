import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../model/models.dart';
import '../reminders/reminder_scheduler.dart';
import 'app_scope.dart';
import 'format.dart';
import 'multi_select.dart' show isDesktop;
import 'theme.dart';

/// Rappels d'une tâche : panneau en bas sur téléphone, fenêtre sur PC.
Future<void> showReminders(BuildContext context, Item item) {
  if (isDesktop(context)) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: RemindersEditor(itemId: item.id),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom:
            16 +
            MediaQuery.viewPaddingOf(ctx).bottom +
            MediaQuery.viewInsetsOf(ctx).bottom,
      ),
      child: RemindersEditor(itemId: item.id),
    ),
  );
}

/// Aide avant la page d'Android « Alarmes et rappels ».
Future<void> showExactAlarmHelp(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Rappels à l\'heure exacte')),
      content: SingleChildScrollView(
        child: Text(
          tr(
            'Android demande votre accord pour qu\'un rappel sonne à la minute près.\n\n1. Touchez « Ouvrir les réglages ».\n2. Activez l\'autorisation des alarmes et des rappels.\n3. Revenez dans l\'application.\n\nSans cet accord, les rappels arrivent quand même, parfois en retard, surtout quand le téléphone est en veille.',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(tr('Plus tard')),
        ),
        FilledButton(
          key: const ValueKey('exact-open'),
          onPressed: () => Navigator.pop(c, true),
          child: Text(tr('Ouvrir les réglages')),
        ),
      ],
    ),
  );
  if (ok == true) await ReminderChannel.askExact();
}

class RemindersEditor extends StatefulWidget {
  const RemindersEditor({super.key, required this.itemId});

  final String itemId;

  @override
  State<RemindersEditor> createState() => _RemindersEditorState();
}

class _RemindersEditorState extends State<RemindersEditor>
    with WidgetsBindingObserver {
  final _count = TextEditingController(text: '1');
  bool _hours = false;
  bool _repeat = false;
  bool _allowed = true;
  bool _exact = true;

  /// Au-delà, le rappel serait à plus d'un an de l'échéance.
  int get _max => _hours ? 999 : 365;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAllowed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _count.dispose();
    super.dispose();
  }

  /// Retour des réglages du système ou de la demande d'autorisation.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAllowed();
  }

  Future<void> _checkAllowed() async {
    final ok = await ReminderChannel.allowed();
    final exact = await ReminderChannel.exact();
    if (mounted && (ok != _allowed || exact != _exact)) {
      setState(() {
        _allowed = ok;
        _exact = exact;
      });
    }
  }

  int? get _value {
    final n = int.tryParse(_count.text);
    return n == null || n < 1 || n > _max ? null : n;
  }

  Future<void> _change(Item item, ReminderPlan plan) =>
      AppScope.read(context).updateItem(item, (i) => i.reminders = plan);

  Future<void> _add(Item item, ReminderPlan plan, ReminderRule rule) async {
    FocusScope.of(context).unfocus();
    await _change(item, plan.add(rule));
    if (!await ReminderChannel.allowed()) {
      await ReminderChannel.askPermission();
      return;
    }
    // Heure exacte pas encore accordée : l'aide s'ouvre une seule fois,
    // puis la ligne « heure approximative » suffit.
    if (!mounted || await ReminderChannel.exact()) return;
    if (!mounted) return;
    if (!await AppScope.read(context).firstTime('aide_heure_exacte')) return;
    if (mounted) await showExactAlarmHelp(context);
  }

  Future<void> _pickTime(Item item, ReminderPlan plan) async {
    final t = await showTimePicker(
      context: context,
      helpText: tr('Heure de l\'échéance'),
      initialTime: TimeOfDay(
        hour: plan.minuteOfDay ~/ 60,
        minute: plan.minuteOfDay % 60,
      ),
    );
    if (t == null || !mounted) return;
    await _change(item, plan.withTime(t.hour * 60 + t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final item = AppScope.of(context).itemById(widget.itemId);
    if (item == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final plan = item.reminders ?? const ReminderPlan();
    final due = item.dueDate;
    final small = text.bodySmall?.copyWith(color: p.muted);

    Widget padded(Widget child, [double top = 0]) =>
        Padding(padding: EdgeInsets.fromLTRB(20, top, 20, 0), child: child);

    final title = padded(Text(tr('Rappels'), style: text.titleMedium));
    if (due == null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          title,
          padded(
            Text(
              tr(
                'Choisissez d\'abord une échéance : les rappels se comptent à partir d\'elle.',
              ),
            ),
            8,
          ),
        ],
      );
    }

    final now = DateTime.now();
    final next = plan.upcoming(due, now, limit: 1);
    final value = _value;
    final rule = value == null
        ? null
        : ReminderRule(value, hours: _hours, repeat: _repeat);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        if (!_allowed)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: Icon(Icons.notifications_off_outlined, color: p.danger),
            title: Text(
              Platform.isWindows
                  ? tr('Notifications bloquées par Windows')
                  : tr('Notifications bloquées par Android'),
            ),
            trailing: TextButton(
              onPressed: ReminderChannel.askPermission,
              child: Text(tr('Autoriser')),
            ),
          ),
        if (_allowed && !_exact)
          ListTile(
            key: const ValueKey('reminder-inexact'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: Icon(Icons.schedule_rounded, color: p.muted),
            title: Text(tr('Rappels à une heure approximative')),
            subtitle: Text(tr('Android peut les retarder.')),
            trailing: TextButton(
              onPressed: () => showExactAlarmHelp(context),
              child: Text(tr('Régler')),
            ),
          ),
        ListTile(
          key: const ValueKey('reminder-time'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 20),
          title: Text(tr('Heure de l\'échéance')),
          subtitle: Text(formatDue(due, now)),
          trailing: Text(
            formatMinuteOfDay(plan.minuteOfDay),
            style: text.titleMedium?.copyWith(color: p.accent),
          ),
          onTap: () => _pickTime(item, plan),
        ),
        for (final r in plan.rules)
          ListTile(
            contentPadding: const EdgeInsets.only(left: 20, right: 8),
            leading: Icon(
              r.repeat ? Icons.repeat_rounded : Icons.notifications_outlined,
              size: 20,
              color: p.accent,
            ),
            title: Text(formatReminder(r)),
            trailing: IconButton(
              tooltip: tr('Retirer le rappel'),
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => _change(item, plan.remove(r)),
            ),
          ),
        if (plan.rules.isNotEmpty)
          padded(
            Text(
              next.isEmpty
                  ? tr('Aucun rappel à venir : ces moments sont passés.')
                  : tr('Prochain rappel : {v}', {
                      'v': DateFormat.MMMEd(AppLanguage.intlLocale)
                          .add_Hm()
                          .format(next.first),
                    }),
              key: const ValueKey('reminder-next'),
              style: small,
            ),
            4,
          ),
        const Divider(height: 28),
        padded(
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: Text(tr('Une fois')),
                selected: !_repeat,
                onSelected: (_) => setState(() => _repeat = false),
              ),
              ChoiceChip(
                key: const ValueKey('reminder-repeat'),
                label: Text(tr('Répété')),
                selected: _repeat,
                onSelected: (_) => setState(() => _repeat = true),
              ),
            ],
          ),
        ),
        padded(
          Row(
            children: [
              SizedBox(
                width: 72,
                child: TextField(
                  key: const ValueKey('reminder-count'),
                  controller: _count,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(tr('jours')),
                      selected: !_hours,
                      onSelected: (_) => setState(() => _hours = false),
                    ),
                    ChoiceChip(
                      key: const ValueKey('reminder-hours'),
                      label: Text(tr('heures')),
                      selected: _hours,
                      onSelected: (_) => setState(() => _hours = true),
                    ),
                  ],
                ),
              ),
            ],
          ),
          10,
        ),
        if (_repeat && _hours)
          padded(Text(tr('Silence de 22 h à 7 h.'), style: small), 6),
        padded(
          FilledButton.icon(
            key: const ValueKey('reminder-add'),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(
              rule == null
                  ? tr('Nombre de 1 à {n}', {'n': _max})
                  : formatReminder(rule),
            ),
            onPressed: rule == null || plan.rules.contains(rule)
                ? null
                : () => _add(item, plan, rule),
          ),
          14,
        ),
        if (!plan.rules.contains(const ReminderRule(0)))
          padded(
            OutlinedButton.icon(
              key: const ValueKey('reminder-at-due'),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(formatReminder(const ReminderRule(0))),
              onPressed: () => _add(item, plan, const ReminderRule(0)),
            ),
            8,
          ),
        if (!ReminderChannel.supported)
          padded(
            Text(
              tr(
                'Les rappels sonnent sur le téléphone, une fois la tâche synchronisée.',
              ),
              style: small,
            ),
            12,
          ),
      ],
    );
  }
}
