import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/energy/foreground_work.dart';

void main() {
  late List<String> calls;
  setUp(() {
    ForegroundWork.reset();
    calls = [];
    ForegroundWork.enabledOverride = true;
    ForegroundWork.linger = const Duration(milliseconds: 100);
    ForegroundWork.handler = (m, r) async => calls.add('$m $r');
  });
  tearDown(ForegroundWork.reset);

  test(
    'un seul démarrage pour des demandes rapprochées, arrêt différé',
    () async {
      await ForegroundWork.run(ForegroundWork.ai, () async => 1);
      await ForegroundWork.run(ForegroundWork.ai, () async => 2);
      expect(calls, ['debut ia']);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(calls, ['debut ia', 'fin ia']);
    },
  );

  test(
    'demandes simultanées et erreur : le service s\'arrête quand même',
    () async {
      final a = ForegroundWork.run(
        ForegroundWork.download,
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      final b = ForegroundWork.run<void>(
        ForegroundWork.ai,
        () async => throw StateError('x'),
      );
      await expectLater(b, throwsStateError);
      await a;
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(
        calls,
        unorderedEquals([
          'debut telechargement',
          'debut ia',
          'fin ia',
          'fin telechargement',
        ]),
      );
    },
  );

  test('échec du service : le travail continue', () async {
    ForegroundWork.handler = (m, r) async => throw Exception('refusé');
    expect(await ForegroundWork.run(ForegroundWork.ai, () async => 42), 42);
  });

  test('hors Android : rien n\'est fait', () async {
    ForegroundWork.enabledOverride = false;
    await ForegroundWork.run(ForegroundWork.ai, () async {});
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(calls, isEmpty);
  });
}
