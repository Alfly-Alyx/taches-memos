import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/sync/account.dart';
import 'package:taches_memos/ui/app.dart';

import 'helpers.dart';

void main() {
  testWidgets('écran Compte : stockages distants seulement ; compte '
      'connecté affiché dans Paramètres', (tester) async {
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

    // Dossier sur le serveur : affiché, non modifiable.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('remoteDir')),
        matching: find.byType(EditableText),
      ),
      findsNothing,
    );
    expect(find.text('taches-memos'), findsOneWidget);
    // Adresse collée depuis le navigateur : nettoyée à la validation.
    await tester.enterText(
      find.byKey(const ValueKey('host')),
      'https://net2ftp.cluster010.hosting.ovh.net:22/',
    );
    await tester.enterText(find.byKey(const ValueKey('pseudo')), '  ');
    await tester.tap(find.text('Connecter'));
    await tester.pumpAndSettle();
    expect(find.text('ftp.cluster010.hosting.ovh.net'), findsOneWidget);
    expect(find.text('Champ obligatoire'), findsWidgets); // pseudo vide
    expect(find.textContaining('Phrase secrète'), findsNothing);

    // Pas de « Dossier local » : seulement des stockages distants.
    await tester.tap(find.text('SFTP').first);
    await tester.pumpAndSettle();
    expect(find.text('Dossier local'), findsNothing);
    expect(find.text('Nextcloud (WebDAV)'), findsWidgets);
    await tester.tap(find.text('SFTP').last);
    await tester.pumpAndSettle();

    // Un compte connecté (ici un dossier, pour l'essai) est résumé.
    await tester.runAsync(
      () => sync.connect(
        AccountConfig(
          type: ConnectorType.localFolder,
          localDir: dir.path,
          pseudo: 'Léa',
        ),
        const AccountSecrets(),
      ),
    );
    await tester.pumpAndSettle();
    expect(sync.isConfigured, isTrue);
    expect(find.textContaining('Léa · Dossier local'), findsOneWidget);
    expect(File('${dir.path}/personnes/lea/espace.json').existsSync(), isTrue);
    // Dossier local : pas de mot de passe à modifier.
    expect(find.byKey(const ValueKey('change-password')), findsNothing);
  });

  testWidgets('Nextcloud : champs dédiés ; Google Drive demande '
      'l\'identifiant d\'application', (tester) async {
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
    await tester.tap(find.text('Google Drive (test)').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-id')), findsOneWidget);
    expect(find.byKey(const ValueKey('app-secret')), findsOneWidget);
    // Sans identifiant, rien ne s'ouvre et le manque est dit.
    await tester.tap(find.byKey(const ValueKey('oauth-sign-in')));
    await tester.pumpAndSettle();
    expect(
      find.text('Indiquez d\'abord l\'identifiant d\'application.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Google Drive (test)').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nextcloud (WebDAV)').last);
    await tester.pumpAndSettle();
    expect(find.text('Adresse du serveur'), findsOneWidget);
    expect(find.text('Mot de passe d\'application'), findsOneWidget);
    await tester.tap(find.text('Connecter'));
    await tester.pumpAndSettle();
    expect(find.text('Champ obligatoire'), findsNWidgets(4)); // dont le pseudo
  });
  testWidgets('FTPS et WebDAV : champs dédiés, port selon le mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1800);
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

    String port() => tester
        .widget<EditableText>(
          find.descendant(
            of: find.widgetWithText(TextFormField, 'Port'),
            matching: find.byType(EditableText),
          ),
        )
        .controller
        .text;
    expect(port(), '22');

    await tester.tap(find.text('SFTP').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('FTPS').last);
    await tester.pumpAndSettle();
    expect(port(), '21');
    expect(find.text('Mot de passe FTP'), findsOneWidget);
    await tester.tap(find.text('Implicite (port 990)'));
    await tester.pumpAndSettle();
    expect(port(), '990');
    await tester.tap(find.text('Connecter'));
    await tester.pumpAndSettle();
    // Pseudo, serveur, utilisateur, mot de passe.
    expect(find.text('Champ obligatoire'), findsNWidgets(4));

    await tester.tap(find.text('FTPS').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebDAV').last);
    await tester.pumpAndSettle();
    expect(find.text('Adresse WebDAV'), findsOneWidget);
    expect(find.text('Mot de passe d\'application'), findsNothing);
  });
}
