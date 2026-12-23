import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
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

  test('analyse de fond : début et fin de chaque tâche, proposition de '
      'l\'IA, puis correction par l\'utilisateur', () async {
    // Dates relatives à aujourd'hui : une échéance passée est rejetée.
    final now = DateTime.now();
    String jour(int n) =>
        now.add(Duration(days: n)).toIso8601String().substring(0, 10);
    final propose = jour(5), corrige = jour(2);
    final j = await UsageJournal.open(dir, version: '1');
    final pc = await Device.create(MemoryBackend());
    await pc.state.addItem(ItemKind.task, 'rdv dentiste');
    final engine = FakeEngine([
      {
        'analyse': 'x',
        'echeance': propose,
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
    final prop = l.firstWhere((m) => m['e'] == 'ia_proposition');
    expect(prop['titre'], 'rdv dentiste');
    expect(prop['echeance'], propose);
    expect(prop['duree'], 10);
    expect(prop['analyse'], 'x');
    final parIa = l.lastWhere((m) => m['e'] == 'modif');
    expect(parIa['origine'], 'ia');
    expect((parIa['champs'] as Map)['duree'], [null, 10]);

    // L'utilisateur corrige l'échéance proposée.
    final t = pc.state.openTasks.single;
    await pc.state.updateItem(t, (i) => i.dueDate = corrige);
    await j.flush();
    final corr = lines(j).lastWhere((m) => m['e'] == 'modif');
    expect(corr['origine'], 'utilisateur');
    expect(corr['ia_analysee'], true);
    expect(corr['titre'], 'rdv dentiste');
    expect(corr['champs'], {
      'echeance': [propose, corrige],
    });
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('modifications par la barre de sélection : notées au journal', () async {
    final j = await UsageJournal.open(dir, version: '1');
    final pc = await Device.create(MemoryBackend());
    final a = await pc.state.addItem(ItemKind.task, 'impression 3d');
    final b = await pc.state.addItem(ItemKind.task, 'colis amazon');
    await pc.state.updateItems([a, b], (i) => i.dueDate = '2026-12-22');
    await pc.state.setDone([a], true);
    await j.flush();
    final m = lines(j).where((l) => l['e'] == 'modif').toList();
    expect(m, hasLength(3));
    expect(m.every((l) => l['origine'] == 'utilisateur'), isTrue);
    expect(m.every((l) => l['selection'] == true), isTrue);
    expect(m[0]['titre'], 'impression 3d');
    expect(m[0]['champs'], {
      'echeance': [null, '2026-12-22'],
    });
    expect(m[1]['titre'], 'colis amazon');
    expect(m[2]['champs'], {
      'terminee': [false, true],
    });
  });

  test('création, suppression, filtre et écrans ouverts', () async {
    final j = await UsageJournal.open(dir, version: '1');
    final pc = await Device.create(MemoryBackend());
    final t = await pc.state.addItem(ItemKind.task, 'achat pelle');
    await pc.state.deleteItem(t);
    pc.state.setFilterText('pel');
    pc.state.setFilterText('pell');
    final obs = JournalNavigatorObserver();
    final route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'parametres'),
      pageBuilder: (_, _, _) => const SizedBox(),
    );
    obs.didPush(route, null);
    obs.didPop(route, null);
    await j.flush();
    final e = lines(j).map((m) => m['e']).toList();
    expect(e, ['creation', 'suppression', 'recherche', 'ecran', 'ecran']);
    expect(lines(j).first['titre'], 'achat pelle');
  });
}
