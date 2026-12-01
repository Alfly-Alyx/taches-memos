import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/sync/sync_controller.dart';
import 'package:taches_memos/ui/app.dart';

import 'helpers.dart';

void main() {
  testWidgets('connexion à un dossier local depuis l\'écran Compte', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    final dir = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('espace'),
    ))!;
    addTearDown(() => dir.deleteSync(recursive: true));

    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    expect(find.text('Non synchronisé'), findsOneWidget);
    await tester.tap(find.text('Compte et synchronisation'));
    await tester.pumpAndSettle();
    expect(find.text('Serveur'), findsOneWidget); // SFTP par défaut

    // Garde-fou : un dossier public est refusé.
    await tester.enterText(find.byKey(const ValueKey('remoteDir')), 'www/x');
    await tester.tap(find.text('Connecter'));
    await tester.pumpAndSettle();
    expect(
      find.text('Ce dossier est public : choisissez-en un autre'),
      findsOneWidget,
    );

    // Passage au dossier local.
    await tester.tap(find.text('SFTP').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dossier local').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('localDir')), dir.path);
    await tester.enterText(find.byKey(const ValueKey('phrase')), 'phrase-test');
    await tester.enterText(find.byKey(const ValueKey('phrase2')), 'phrase-tes');
    await tester.tap(find.text('Connecter'));
    await tester.pumpAndSettle();
    expect(find.text('Les deux phrases diffèrent'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('phrase2')),
      'phrase-test',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Connecter'));
      for (var i = 0; i < 100 && sync.status != SyncStatus.idle; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    expect(sync.isConfigured, isTrue);
    expect(find.text('Synchroniser maintenant'), findsOneWidget);
    expect(find.textContaining('Dossier local'), findsOneWidget);
    expect(File('${dir.path}/espace.json').existsSync(), isTrue);
  });

  testWidgets('Nextcloud : champs dédiés ; Google Drive grisé sans '
      'identifiant d\'application', (tester) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await initializeDateFormatting('fr_FR');
    final (state, sync) = (await tester.runAsync(newApp))!;
    await tester.pumpWidget(TachesMemosApp(state: state, sync: sync));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ouvrir le menu de navigation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Compte et synchronisation'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('SFTP').first);
    await tester.pumpAndSettle();
    expect(find.text('Google Drive (non disponible)'), findsOneWidget);
    expect(find.text('OneDrive (non disponible)'), findsOneWidget);
    await tester.tap(find.text('Nextcloud (WebDAV)').last);
    await tester.pumpAndSettle();
    expect(find.text('Adresse du serveur'), findsOneWidget);
    expect(find.text('Mot de passe d\'application'), findsOneWidget);
    await tester.tap(find.text('Connecter'));
    await tester.pumpAndSettle();
    expect(find.text('Champ obligatoire'), findsNWidgets(3));
  });
}
