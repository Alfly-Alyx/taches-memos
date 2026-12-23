import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';
import 'package:taches_memos/services/task_service.dart';
import 'package:taches_memos/state/app_state.dart';
import 'package:taches_memos/sync/crypto.dart';
import 'package:taches_memos/sync/sync_controller.dart';

import 'package:taches_memos/sync/account.dart';

import 'fake_task_service.dart';
import 'helpers.dart';

void main() {
  test(
    'sans stockage principal, une modification programme la synchro',
    () async {
      final db = await newDb();
      final state = AppState(db);
      await state.load();
      final account = FakeAccount();
      final sync = SyncController(
        db: db,
        state: state,
        secrets: MemorySecretStore(),
        kdfParams: () => KdfParams.fastForTests(salt: randomBytes(16)),
      );
      addTearDown(sync.dispose);
      sync.supports.serviceBuilder = (c, _, _) => FakeTaskService(account);
      await sync.init();
      await sync.addService(ServiceType.todoist, 'x');
      await state.addItem(ItemKind.task, 'Neuve');
      expect(sync.changeSyncPending, isTrue);
      await sync.syncNow();
      expect(account.titles, ['Neuve']);
      expect(sync.changeSyncPending, isFalse);
      await state.addItem(ItemKind.task, 'Autre');
      expect(sync.changeSyncPending, isTrue);
    },
  );
}
