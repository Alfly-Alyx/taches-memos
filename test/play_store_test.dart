import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/store/play_store.dart';
import 'package:taches_memos/ui/app.dart';

import 'helpers.dart';

/// À lancer aussi avec `--dart-define=PLAY_STORE=true`.
void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  testWidgets('règles de confidentialité : dans la version Google Play '
      'seulement', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (state, sync) = await newApp();
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paramètres').last);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('privacy-tile')),
      playStore ? findsOneWidget : findsNothing,
    );
  });
}
