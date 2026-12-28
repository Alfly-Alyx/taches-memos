import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/reminders/reminder_scheduler.dart';
import 'package:taches_memos/ui/app.dart';
import 'package:taches_memos/ui/item_detail.dart';
import 'package:taches_memos/ui/format.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

ReminderPlan plan(List<ReminderRule> rules, {int at = 9 * 60}) =>
    ReminderPlan(minuteOfDay: at, rules: rules);

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  final now = DateTime(2026, 12, 27, 12);

  group('moments', () {
    test('x jours avant, x heures avant : une fois', () {
      expect(plan([const ReminderRule(2)]).upcoming('2026-12-31', now), [
        DateTime(2026, 12, 29, 9),
      ]);
      expect(
        plan([
          const ReminderRule(3, hours: true),
        ], at: 14 * 60 + 30).upcoming('2026-12-31', now),
        [DateTime(2026, 12, 31, 11, 30)],
      );
    });

    test('tous les x jours avant : jusqu\'à l\'échéance comprise', () {
      expect(
        plan([const ReminderRule(2, repeat: true)]).upcoming('2027-01-02', now),
        [
          DateTime(2026, 12, 29, 9),
          DateTime(2026, 12, 31, 9),
          DateTime(2027, 1, 2, 9),
        ],
      );
    });

    test('toutes les x heures avant : silence de 22 h à 7 h', () {
      expect(
        plan([
          const ReminderRule(4, hours: true, repeat: true),
        ], at: 18 * 60).upcoming('2026-12-28', now),
        [
          DateTime(2026, 12, 27, 14),
          DateTime(2026, 12, 27, 18),
          DateTime(2026, 12, 28, 10),
          DateTime(2026, 12, 28, 14),
          DateTime(2026, 12, 28, 18),
        ],
      );
    });

    test('une seule fois en heures, la nuit : choix explicite respecté', () {
      expect(
        plan([const ReminderRule(5, hours: true)]).upcoming('2026-12-28', now),
        [DateTime(2026, 12, 28, 4)],
      );
    });

    test('moment passé, échéance passée : rien', () {
      expect(
        plan([const ReminderRule(7)]).upcoming('2026-12-29', now),
        isEmpty,
      );
      expect(
        plan([const ReminderRule(1, repeat: true)]).upcoming('2026-12-27', now),
        isEmpty,
      );
    });

    test('deux règles au même moment : un seul rappel', () {
      expect(
        plan([const ReminderRule(1), const ReminderRule(24, hours: true)])
            .upcoming('2026-12-30', now),
        [DateTime(2026, 12, 29, 9)],
      );
    });

    test('échéance lointaine, toutes les heures : nombre limité', () {
      final r = plan([const ReminderRule(1, hours: true, repeat: true)])
          .upcoming('2036-12-30', now, limit: 50);
      expect(r, hasLength(50));
      expect(r.first, DateTime(2026, 12, 27, 13));
    });
  });

  test('enregistrement et relecture ; données illisibles ignorées', () {
    final p = plan([
      const ReminderRule(3, hours: true, repeat: true),
      const ReminderRule(0),
    ], at: 875);
    final q = ReminderPlan.decode(p.encode())!;
    expect(q.minuteOfDay, 875);
    expect(q.rules, p.rules);
    expect(ReminderPlan.decode('abc'), isNull);
    expect(ReminderPlan.decode('{"h":-4,"r":[{"n":"x"}]}')!.rules, isEmpty);
  });

  test('textes', () {
    expect(formatReminder(const ReminderRule(1)), '1 jour avant');
    expect(
      formatReminder(const ReminderRule(2, repeat: true)),
      'Tous les 2 jours avant',
    );
    expect(
      formatReminder(const ReminderRule(1, hours: true, repeat: true)),
      'Toutes les heures avant',
    );
  });

  test('programmation : terminée, supprimée ou sans échéance = rien', () async {
    final state = await newState(clock: () => now);
    final sent = <(List<dynamic>, List<String>)>[];
    final s = ReminderScheduler(
      state,
      clock: () => now,
      send: (j, a) async => sent.add((jsonDecode(j) as List, a)),
    );
    final t = await state.addItem(
      ItemKind.task,
      'Déclaration',
      dueDate: '2026-12-30',
    );
    await state.updateItem(
      t,
      (i) => i.reminders = plan([const ReminderRule(1)]),
    );
    await s.refresh();
    expect(sent.last.$1, [
      {
        'quand': '2026-12-29T09:00',
        'id': t.id,
        'titre': 'Déclaration',
        'texte': 'Échéance : Demain à 09:00',
      },
    ]);
    expect(sent.last.$2, [t.id]);
    // Rien de changé : rien n'est renvoyé.
    await s.refresh();
    expect(sent, hasLength(1));

    await state.toggleDone(t);
    await s.refresh();
    expect(sent.last.$1, isEmpty);
    expect(sent.last.$2, isEmpty);

    await state.toggleDone(t);
    await state.updateItem(t, (i) => i.dueDate = '2027-01-05');
    await s.refresh();
    expect((sent.last.$1.single as Map)['quand'], '2027-01-04T09:00');

    await state.updateItem(t, (i) => i.dueDate = null);
    await s.refresh();
    expect(sent.last.$1, isEmpty);

    await state.updateItem(t, (i) => i.dueDate = '2027-01-05');
    await state.deleteItem(t);
    await s.refresh();
    expect(sent.last.$1, isEmpty);
  });

  group('synchronisation', () {
    test('la colonne ne part que si la tâche a des rappels', () async {
      final db = await newDb();
      final item = Item(
        id: 'a',
        kind: ItemKind.task,
        title: 'T',
        dueDate: '2026-12-30',
        createdAt: 1,
        updatedAt: 1,
        updatedBy: 'x',
      );
      await db.writeItem(item, before: null, now: 1, device: 'x');
      expect(
        (await db.dirtyRecords())['items']!.single,
        isNot(contains('reminders')),
      );
      final before = item.toMap();
      item.reminders = plan([const ReminderRule(1)]);
      await db.writeItem(item, before: before, now: 5, device: 'x');
      final row = (await db.dirtyRecords())['items']!.single;
      expect(row['reminders'], item.reminders!.encode());

      // Autre appareil : le rappel arrive ; une version ancienne qui modifie
      // le titre ensuite (ligne sans la colonne) ne l'efface pas.
      final db2 = await newDb();
      expect(await db2.mergeRemote('items', row), isTrue);
      final old = Map.of(row)
        ..remove('reminders')
        ..['title'] = 'Autre titre'
        ..['updated_at'] = 9
        ..['updated_by'] = 'y'
        ..['field_times'] = jsonEncode({
          for (final f in ['title', 'due', 'done']) f: 9,
        });
      expect(await db2.mergeRemote('items', old), isTrue);
      final got = (await db2.allItems()).single;
      expect(got.title, 'Autre titre');
      expect(got.reminders!.rules, [const ReminderRule(1)]);

      // Rappels retirés : le retrait se transmet.
      final b2 = item.toMap();
      item.reminders = item.reminders!.remove(const ReminderRule(1));
      await db.writeItem(item, before: b2, now: 12, device: 'x');
      await db2.mergeRemote(
        'items',
        (await db.dirtyRecords())['items']!.single,
      );
      expect((await db2.allItems()).single.reminders!.rules, isEmpty);
    });
  });

  testWidgets('PC : un rappel cliqué ouvre la fiche dans le panneau', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (state, sync) = await newApp();
    final t = await state.addItem(ItemKind.task, 'Impôts');
    String? opened = t.id;
    const channel = MethodChannel('fr.alyx.taches_memos/rappels');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'ouverte') return null;
      final id = opened;
      opened = null;
      return id;
    });
    ReminderChannel.supportedInTests = true;
    addTearDown(() {
      ReminderChannel.supportedInTests = false;
      messenger.setMockMethodCallHandler(channel, null);
    });
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    expect(tester.widget<ItemDetail>(find.byType(ItemDetail)).embedded, isTrue);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('réglage depuis la fiche', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (state, sync) = await newApp();
    final t = await state.addItem(ItemKind.task, 'Impôts');
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Impôts'));
    await tester.pumpAndSettle();

    // Sans échéance : explication, rien à régler.
    await tester.tap(find.byKey(const ValueKey('detail-reminders')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Choisissez d\'abord'), findsOneWidget);
    expect(find.byKey(const ValueKey('reminder-add')), findsNothing);
    final due = DateTime.now().add(const Duration(days: 20));
    await state.updateItem(t, (i) => i.dueDate = toIsoDate(due));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('reminder-repeat')));
    await tester.tap(find.byKey(const ValueKey('reminder-hours')));
    await tester.enterText(find.byKey(const ValueKey('reminder-count')), '0');
    await tester.pump();
    expect(find.text('Nombre de 1 à 999'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('reminder-count')), '3');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reminder-add')));
    await tester.pumpAndSettle();
    expect(t.reminders!.rules, [
      const ReminderRule(3, hours: true, repeat: true),
    ]);
    expect(find.byKey(const ValueKey('reminder-next')), findsOneWidget);
    await tester.tap(find.byTooltip('Retirer le rappel'));
    await tester.pumpAndSettle();
    expect(t.reminders!.rules, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('heure exacte non accordée : aide une seule fois, puis ligne '
      'dans le panneau', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var exact = false;
    var asked = 0;
    const channel = MethodChannel('fr.alyx.taches_memos/rappels');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'autorise':
          return true;
        case 'exacts':
          return exact;
        case 'demander_exacts':
          asked++;
      }
      return null;
    });
    ReminderChannel.supportedInTests = true;
    addTearDown(() {
      ReminderChannel.supportedInTests = false;
      messenger.setMockMethodCallHandler(channel, null);
    });

    final (state, sync) = await newApp();
    final t = await state.addItem(ItemKind.task, 'Impôts');
    final due = DateTime.now().add(const Duration(days: 20));
    await state.updateItem(t, (i) => i.dueDate = toIsoDate(due));
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Impôts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('detail-reminders')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reminder-inexact')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reminder-add')));
    await tester.pumpAndSettle();
    expect(find.text('Rappels à l\'heure exacte'), findsOneWidget);
    await tester.tap(find.text('Plus tard'));
    await tester.pumpAndSettle();
    expect(asked, 0);

    // Deuxième rappel : l'aide ne s'impose plus.
    await tester.tap(find.byKey(const ValueKey('reminder-at-due')));
    await tester.pumpAndSettle();
    expect(find.text('Rappels à l\'heure exacte'), findsNothing);
    expect(t.reminders!.rules, hasLength(2));

    // Par la ligne du panneau, jusqu'aux réglages d'Android.
    await tester.tap(find.text('Régler'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('exact-open')));
    await tester.pumpAndSettle();
    expect(asked, 1);

    // Retour des réglages, accordé : la ligne disparaît.
    exact = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reminder-inexact')), findsNothing);
  });
}
