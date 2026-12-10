import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/model/models.dart';

import 'helpers.dart';

void main() {
  test(
    'scinder en tâches : nouvelles tâches, original supprimé, annulable',
    () async {
      final s = await newState();
      final t = await s.addItem(ItemKind.task, 'Préparer le déménagement');
      await s.updateItem(t, (i) {
        i.importance = Importance.high;
        i.dueDate = '2026-12-20';
      });
      final memo = await s.addItem(ItemKind.memo, 'Adresse du garde-meuble');
      await s.link(t, memo);

      final (created, batch) = await s.splitIntoTasks(t, [
        'Réserver le camion',
        'Faire les cartons',
      ]);
      expect(created.map((i) => i.title), [
        'Réserver le camion',
        'Faire les cartons',
      ]);
      expect(s.itemById(t.id), isNull);
      for (final c in created) {
        expect(c.isTask, isTrue);
        expect(c.importance, Importance.high);
        expect(c.dueDate, '2026-12-20');
        expect(s.linkedItems(c).map((i) => i.id), [memo.id]);
      }

      await s.undoDelete(batch);
      await s.deleteItems(created);
      expect(s.itemById(t.id), isNotNull);
      expect(s.openTasks.map((i) => i.id), [t.id]);
    },
  );
}
