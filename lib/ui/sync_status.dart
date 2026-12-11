import 'package:intl/intl.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';
import 'account_page.dart';
import 'sync_scope.dart';

/// Texte d'état de la synchronisation, par exemple « Synchronisé à 14:05 ».
String syncStatusText(SyncController c) => switch (c.status) {
  SyncStatus.notConfigured => tr('Non synchronisé'),
  SyncStatus.syncing => tr('Synchronisation…'),
  SyncStatus.error => tr('Erreur de synchronisation'),
  SyncStatus.idle =>
    c.lastSync == null
        ? tr('En attente')
        : tr('Synchronisé à {v}', {
            'v': DateFormat.Hm(AppLanguage.intlLocale).format(c.lastSync!),
          }),
};

IconData syncStatusIcon(SyncController c) => switch (c.status) {
  SyncStatus.notConfigured => Icons.cloud_off_outlined,
  SyncStatus.syncing => Icons.sync,
  SyncStatus.error => Icons.sync_problem,
  SyncStatus.idle => Icons.cloud_done_outlined,
};

void openAccountPage(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'compte'),
      builder: (_) => const AccountPage(),
    ),
  );
}

/// Bouton de la barre du haut : synchronise si un compte est configuré,
/// sinon ouvre l'écran « Compte ».
class SyncButton extends StatelessWidget {
  const SyncButton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = SyncScope.of(context);
    return IconButton(
      tooltip: c.isConfigured
          ? tr('{status} · Synchroniser', {'status': syncStatusText(c)})
          : tr('Configurer la synchronisation'),
      icon: Icon(syncStatusIcon(c)),
      onPressed: c.status == SyncStatus.syncing
          ? null
          : () {
              if (c.isConfigured && c.status != SyncStatus.error) {
                c.syncNow();
              } else {
                openAccountPage(context);
              }
            },
    );
  }
}
