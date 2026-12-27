import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/model_autostart.dart';
import 'package:taches_memos/ai/model_manager.dart';

import 'model_manager_test.dart' show FakeHub, manager;

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('modeles'));
  tearDown(() => dir.delete(recursive: true));
  final data = Uint8List.fromList(List.generate(200000, (i) => i * 7 % 251));

  test('modèle : pas de téléchargement automatique sur données mobiles, '
      'téléchargé en Wi-Fi', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
    await m.init();
    var metered = true;
    final auto = ModelAutoStart(
      m,
      isMetered: () async => metered,
      enabled: () => true,
    );
    await auto.check();
    expect(m.status, ModelStatus.absent);
    expect(hub.ranges, isEmpty);

    metered = false;
    await auto.check();
    expect(m.status, ModelStatus.ready, reason: '${m.error}');
  });

  test('modèle : IA désactivée, rien n\'est téléchargé', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
    await m.init();
    await ModelAutoStart(
      m,
      isMetered: () async => false,
      enabled: () => false,
    ).check();
    expect(m.status, ModelStatus.absent);
  });

  test('version Google Play : premier téléchargement lancé par '
      'l\'utilisateur, puis repris seul', () async {
    final hub = FakeHub(data);
    await hub.start();
    addTearDown(() => hub.server.close(force: true));
    final m = manager(dir, hub);
    await m.init();
    final auto = ModelAutoStart(
      m,
      isMetered: () async => false,
      enabled: () => true,
      resumeOnly: true,
    );
    await auto.check();
    expect(m.status, ModelStatus.absent);
    expect(hub.ranges, isEmpty);

    // Demandé par l'utilisateur, puis interrompu.
    m.status = ModelStatus.paused;
    await auto.check();
    expect(m.status, ModelStatus.ready, reason: '${m.error}');
  });
}
