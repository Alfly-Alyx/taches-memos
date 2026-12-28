import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/device_support.dart';
import 'package:taches_memos/ai/embedded_engine.dart';
import 'package:taches_memos/ai/ai_engine.dart';
import 'package:taches_memos/ai/model_manager.dart';

String cpu(List<String> features) => [
  for (var i = 0; i < features.length; i++)
    'processor\t: $i\nBogoMIPS\t: 49.15\nFeatures\t: ${features[i]}\n',
].join('\n');

const recent =
    'fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp '
    'asimdhp cpuid asimdrdm lrcpc dcpop asimddp';
const ancien = 'fp asimd evtstrm aes pmull sha1 sha2 crc32 cpuid';

String mem(int kb) => 'MemTotal:       $kb kB\nMemFree:          123456 kB\n';

void main() {
  tearDown(() => DeviceSupport.override = null);

  test('iPhone : 8 Go demandés (15 Pro, 16 et plus récents)', () {
    const gio = 1 << 30;
    expect(DeviceSupport.checkIphone((7.4 * gio).toInt()), isNull);
    expect(DeviceSupport.checkIphone(null), isNull);
    final r = DeviceSupport.checkIphone((5.6 * gio).toInt());
    expect(r, contains('environ 6 Go'));
    expect(r, contains('il en faut 8'));
  });

  test('téléphone récent de 8 Go : IA possible', () {
    expect(
      DeviceSupport.check(
        abi: Abi.androidArm64,
        cpuinfo: cpu([recent, recent]),
        meminfo: mem(7811072),
      ),
      isNull,
    );
  });

  test('téléphone de 6 Go (5,4 Go annoncés) : IA possible', () {
    expect(
      DeviceSupport.check(
        abi: Abi.androidArm64,
        cpuinfo: cpu([recent]),
        meminfo: mem(5662312),
      ),
      isNull,
    );
  });

  test('32 bits refusé', () {
    final r = DeviceSupport.check(abi: Abi.androidArm, meminfo: mem(7811072));
    expect(r, contains('32 bits'));
  });

  test('processeur sans dotprod sur un seul groupe de cœurs : refusé', () {
    final r = DeviceSupport.check(
      abi: Abi.androidArm64,
      cpuinfo: cpu([recent, ancien]),
      meminfo: mem(7811072),
    );
    expect(r, contains('Processeur trop ancien'));
  });

  test('4 Go (3,6 Go annoncés) : mémoire insuffisante, 4 Go affichés', () {
    final r = DeviceSupport.check(
      abi: Abi.androidArm64,
      cpuinfo: cpu([recent]),
      meminfo: mem(3774873),
    );
    expect(r, contains('Mémoire vive insuffisante'));
    expect(r, contains('environ 4 Go'));
    expect(r, contains('il en faut 6'));
  });

  test('fichiers illisibles ou x86-64 : on ne bloque pas', () {
    expect(DeviceSupport.check(abi: Abi.androidArm64), isNull);
    expect(
      DeviceSupport.check(abi: Abi.androidX64, cpuinfo: 'flags : sse avx'),
      isNull,
    );
  });

  test('appareil refusé : rien à télécharger, raison affichée', () async {
    DeviceSupport.override = () => 'raison';
    final dir = await Directory.systemTemp.createTemp('modeles');
    addTearDown(() => dir.delete(recursive: true));
    final m = ModelManager(directory: dir);
    await m.init();
    expect(m.status, ModelStatus.unsupported);
    expect(m.error, 'raison');
    await m.download();
    expect(m.status, ModelStatus.unsupported);
    expect(dir.listSync(), isEmpty);
  });

  test('appareil refusé : le moteur ne charge rien', () async {
    DeviceSupport.override = () => 'raison';
    final dir = await Directory.systemTemp.createTemp('modele');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/m.gguf')..writeAsStringSync('x');
    final e = EmbeddedEngine(modelPath: f.path);
    expect(
      () => e.complete(system: 's', user: 'u'),
      throwsA(isA<AiException>().having((x) => x.message, 'message', 'raison')),
    );
  });
}
