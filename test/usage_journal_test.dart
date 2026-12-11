import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:taches_memos/ai/ai_controller.dart';
import 'package:taches_memos/storage/memory_backend.dart';
import 'package:taches_memos/diag/usage_journal.dart';
import 'package:taches_memos/energy/energy_monitor.dart';
import 'package:taches_memos/energy/energy_policy.dart';
import 'package:taches_memos/model/models.dart';

import 'ai_test.dart' show FakeEngine;
import 'sync_test.dart' show Device;

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('journal_test');
  });

  tearDown(() async {
    await UsageJournal.closeCurrent();
    await dir.delete(recursive: true);
  });

  List<Map<String, dynamic>> lines(UsageJournal j) => [
    for (final l in j.file.readAsLinesSync())
      jsonDecode(l) as Map<String, dynamic>,
  ];

  test('une ligne JSON par événement, heure locale avec décalage', () async {
    final j = await UsageJournal.open(
      dir,
      version: '0.2.6',
      clock: () => DateTime(2026, 12, 11, 18, 40, 12),
    );
    UsageJournal.log('lancement', {'version': '0.2.6'});
    UsageJournal.log('ia_appel', {'jetons_invite': 900, 'jetons_generes': 120});
    await j.flush();
    final l = lines(j);
    expect(l, hasLength(2));
    expect(l[0]['e'], 'lancement');
    expect(l[0]['t'], startsWith('2026-12-11T18:40:12.000'));
    expect(l[0]['t'], matches(RegExp(r'[+-]\d\d:\d\d$')));
    expect(l[1]['jetons_generes'], 120);
  });

  test('conservé à la réouverture (redémarrage), remis à zéro par une '
      'nouvelle version', () async {
    var j = await UsageJournal.open(dir, version: '0.2.5');
    UsageJournal.log('a');
    await UsageJournal.closeCurrent();
    j = await UsageJournal.open(dir, version: '0.2.5');
    UsageJournal.log('b');
    await j.flush();
    expect(lines(j).map((m) => m['e']), ['a', 'b']);
    await UsageJournal.closeCurrent();
    j = await UsageJournal.open(dir, version: '0.2.6');
    UsageJournal.log('c');
    await j.flush();
    expect(lines(j).map((m) => m['e']), ['c']);
  });

  test('taille plafonnée : la moitié la plus ancienne est retirée, en '
      'lignes entières', () async {
    final j = await UsageJournal.open(dir, version: '1', maxBytes: 2000);
    for (var i = 0; i < 100; i++) {
      UsageJournal.log('releve', {'n': i});
    }
    await j.flush();
    expect(j.file.lengthSync(), lessThanOrEqualTo(2000));
    final l = lines(j);
    expect(l.last['n'], 99);
    expect(l.first['n'], greaterThan(0));
    // Suite continue, sans ligne coupée.
    for (var i = 1; i < l.length; i++) {
      expect(l[i]['n'], (l[i - 1]['n'] as int) + 1);
    }
  });

  test('temps processeur lu dans /proc/self/stat', () {
    const stat =
        '12345 (fr.alyx.taches (memos)) S 1 2 3 4 5 6 7 8 9 10 '
        '4321 179 0 0 20 0 30 0';
    expect(UsageJournal.parseProcStatCpuMs(stat), (4321 + 179) * 10);
    if (Platform.isLinux) expect(UsageJournal.cpuMs(), isNotNull);
  });

  test('sans journal ouvert, rien ne se passe', () async {
    UsageJournal.log('rien');
    await UsageJournal.logDevice('rien');
    expect(UsageJournal.current, isNull);
  });

  test('analyse de fond : début et fin de chaque tâche, avec durée et '
      'état de charge, sans titre de tâche', () async {
    final j = await UsageJournal.open(dir, version: '1');
    final pc = await Device.create(MemoryBackend());
    await pc.state.addItem(ItemKind.task, 'rdv dentiste');
    final engine = FakeEngine([
      {
        'analyse': 'x',
        'echeance': '2026-12-15',
        'importance': 'normale',
        'duree_minutes': 10,
        'depend_de': <int>[],
      },
    ]);
    final ai = AiController(
      db: pc.db,
      state: pc.state,
      energy: EnergyMonitor.fixed(
        const EnergyState(batteryLevel: 57, charging: false),
      ),
      engineFactory: (_) => engine,
    );
    addTearDown(ai.dispose);
    await ai.init();
    await ai.configure(const AiConfig(mode: AiMode.embedded), check: false);
    await Future<void>.delayed(const Duration(seconds: 7));
    await j.flush();
    final l = lines(j);
    final debut = l.firstWhere((m) => m['e'] == 'ia_tache_debut');
    final fin = l.firstWhere((m) => m['e'] == 'ia_tache_fin');
    expect(debut['niveau'], 57);
    expect(debut['en_charge'], false);
    expect(fin['ok'], true);
    expect(fin['duree_ms'], isA<int>());
    expect(fin['file'], 0);
    expect(j.file.readAsStringSync(), isNot(contains('dentiste')));
  }, timeout: const Timeout(Duration(seconds: 20)));
}
