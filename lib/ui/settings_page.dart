import 'package:material_ui/material_ui.dart';

import 'ai_scope.dart';
import 'ai_settings_page.dart';
import 'import_page.dart';
import 'sync_scope.dart';
import 'sync_status.dart';

void openSettings(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
}

/// Page « Paramètres » : tous les réglages au même endroit.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = SyncScope.of(context);
    final ai = AiScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              const _Section('Synchronisation'),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: Icon(syncStatusIcon(sync)),
                    title: const Text('Compte et synchronisation'),
                    subtitle: Text(
                      sync.config == null
                          ? syncStatusText(sync)
                          : '${sync.config!.summary}\n${syncStatusText(sync)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openAccountPage(context),
                  ),
                ],
              ),
              const _Section('Données'),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: const Text('Importer'),
                    subtitle: const Text(
                      'Texte collé, PDF ou export Microsoft To Do',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openImportPage(context),
                  ),
                ],
              ),
              const _Section('Intelligence artificielle'),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: const Icon(Icons.auto_awesome_outlined),
                    title: const Text('IA locale'),
                    subtitle: Text(
                      ai.hasModel
                          ? ai.config.mode.label
                          : 'Désactivée : règles simples',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openAiSettings(context),
                  ),
                ],
              ),
              const _Section('À propos'),
              const _SettingsCard(
                children: [
                  ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('Tâches et mémos'),
                    subtitle: Text(
                      'Logiciel libre sous licence GPL-3.0. Les données '
                      'restent sur vos appareils et sur l\'espace de '
                      'stockage choisi, chiffrées avant l\'envoi.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(
      title,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontWeight: FontWeight.w600),
    ),
  );
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(children: children),
  );
}
