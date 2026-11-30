import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:taches_memos/ui/format.dart';

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));
  final today = DateTime(2026, 11, 30);

  test('échéances relatives', () {
    expect(formatDue('2026-11-30', today), 'Aujourd\'hui');
    expect(formatDue('2026-12-01', today), 'Demain');
    expect(formatDue('2026-11-28', today), startsWith('En retard · '));
    expect(formatDue('2026-12-10', today), 'jeu. 10 déc.');
  });

  test('durées', () {
    expect(formatDuration(15), '15\u00a0min');
    expect(formatDuration(60), '1\u00a0h');
    expect(formatDuration(90), '1\u00a0h\u00a030');
    expect(formatDuration(125), '2\u00a0h\u00a005');
  });

  test('date ISO', () {
    expect(toIsoDate(DateTime(2026, 3, 5)), '2026-03-05');
  });
}
