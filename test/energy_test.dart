import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/sync_controller.dart';

import 'helpers.dart';

const p = EnergyPolicy();

void main() {
  group('règles', () {
    test('l\'intervalle s\'allonge quand rien ne change, plafonné', () {
      const s = EnergyState(batteryLevel: 80);
      expect(p.nextSyncDelay(s, 0), const Duration(minutes: 5));
      expect(p.nextSyncDelay(s, 1), const Duration(minutes: 10));
      expect(p.nextSyncDelay(s, 2), const Duration(minutes: 20));
      expect(p.nextSyncDelay(s, 3), const Duration(minutes: 30));
      expect(p.nextSyncDelay(s, 10), const Duration(minutes: 30));
    });

    test('batterie faible : plus espacé, mais jamais coupé', () {
      const low = EnergyState(batteryLevel: 15);
      expect(low.lowBattery, isTrue);
      expect(p.nextSyncDelay(low, 0), const Duration(minutes: 10));
      expect(p.nextSyncDelay(low, 10), const Duration(minutes: 60));
      expect(p.changeDelay(low), const Duration(seconds: 60));
      const saver = EnergyState(batteryLevel: 90, powerSave: true);
      expect(saver.lowBattery, isTrue);
      const plugged = EnergyState(batteryLevel: 5, charging: true);
      expect(plugged.lowBattery, isFalse);
    });

    test('synchronisation périodique seulement au premier plan', () {
      expect(p.periodicSyncAllowed(const EnergyState()), isTrue);
      expect(
        p.periodicSyncAllowed(const EnergyState(foreground: false)),
        isFalse,
      );
    });

    test('l\'IA garde toujours des créneaux', () {
      // À la demande : toujours.
      expect(p.onDemandAiAllowed(const EnergyState(batteryLevel: 3)), isTrue);
      // En charge : même en arrière-plan.
      expect(
        p.backgroundAiAllowed(
          const EnergyState(foreground: false, charging: true),
        ),
        isTrue,
      );
      // Sur batterie : au premier plan si au moins 40 %.
      expect(
        p.backgroundAiAllowed(const EnergyState(batteryLevel: 60)),
        isTrue,
      );
      expect(
        p.backgroundAiAllowed(const EnergyState(batteryLevel: 30)),
        isFalse,
      );
      expect(
        p.backgroundAiAllowed(
          const EnergyState(batteryLevel: 90, powerSave: true),
        ),
        isFalse,
      );
      // Téléphone : sur batterie, jamais d'IA de fond ; en charge, oui.
      const phone = EnergyPolicy.phone();
      expect(
        phone.backgroundAiAllowed(const EnergyState(batteryLevel: 100)),
        isFalse,
      );
      expect(
        phone.backgroundAiAllowed(
          const EnergyState(foreground: false, charging: true),
        ),
        isTrue,
      );
      // PC fixe (niveau inconnu, pas de batterie) au premier plan.
      expect(p.backgroundAiAllowed(const EnergyState()), isTrue);
      expect(
        p.aiUnloadAfter(const EnergyState(charging: true)),
        greaterThan(p.aiUnloadAfter(const EnergyState())),
      );
    });
  });

  test('moniteur figé : notifie les changements seulement', () {
    final m = EnergyMonitor.fixed(const EnergyState());
    var n = 0;
    m.addListener(() => n++);
    m.debugSet(const EnergyState());
    expect(n, 0);
    m.debugSet(const EnergyState(foreground: false));
    expect(n, 1);
  });

  test(
    'contrôleur : envoi au passage en arrière-plan, pause ensuite',
    () async {
      final dir = await Directory.systemTemp.createTemp('espace');
      addTearDown(() => dir.delete(recursive: true));
      final db = await newDb();
      final state = AppState(db);
      await state.load();
      final energy = EnergyMonitor.fixed(const EnergyState(batteryLevel: 80));
      final c = SyncController(
        db: db,
        state: state,
        secrets: MemorySecretStore(),
        energy: energy,
        kdfParams: () => KdfParams.fastForTests(salt: randomBytes(16)),
      );
      addTearDown(c.dispose);
      await c.connect(
        AccountConfig(type: ConnectorType.localFolder, localDir: dir.path),
        const AccountSecrets(),
      );
      expect(c.quietRuns, 1, reason: 'base vide : rien à envoyer');
      await c.syncNow();
      expect(c.quietRuns, 2, reason: 'rien n\'a changé');

      await state.addItem(ItemKind.task, 'Ajoutée juste avant de quitter');
      energy.debugSet(const EnergyState(foreground: false, batteryLevel: 80));
      for (var i = 0; i < 50 && await db.pendingCount() > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(c.lastError, isNull);
      expect(await db.pendingCount(), 0, reason: 'envoyée en arrière-plan');
      expect(c.quietRuns, 0);
    },
  );
}
