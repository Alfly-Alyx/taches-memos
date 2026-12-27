import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ai/ai_controller.dart';

import '../store/play_store.dart';
import 'ai_scope.dart';
import 'ai_settings_page.dart';
import 'appearance.dart';
import 'import_page.dart';
import 'settings_backup_ui.dart';
import 'sync_scope.dart';
import 'sync_status.dart';
import 'theme.dart';
import 'update_ui.dart';

void openSettings(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'parametres'),
      builder: (_) => const SettingsPage(),
    ),
  );
}

/// Page « Paramètres » : tous les réglages au même endroit.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = SyncScope.of(context);
    final ai = AiScope.of(context);
    final p = Palette.of(context);
    return Scaffold(
      backgroundColor: p.sidebar,
      appBar: AppBar(backgroundColor: p.sidebar, title: Text(tr('Paramètres'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              _Section(tr('Apparence')),
              const _SettingsCard(children: [_AccentPicker()]),
              _Section(tr('Synchronisation')),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: _Badge(syncStatusIcon(sync)),
                    title: Text(tr('Compte et synchronisation')),
                    subtitle: Text(
                      [
                        if (sync.config != null) sync.config!.summary,
                        if (sync.supports.supports.isNotEmpty)
                          sync.supports.supports
                              .map((s) => sync.supports.nameOf(s.key))
                              .join(', '),
                        syncStatusText(sync),
                      ].join('\n'),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => openAccountPage(context),
                  ),
                ],
              ),
              _Section(tr('Données')),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: _Badge(Icons.download_outlined),
                    title: Text(tr('Importer')),
                    subtitle: Text(
                      tr('Texte, fichiers, export d\'un autre logiciel'),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => openImportPage(context),
                  ),
                  ListTile(
                    key: const ValueKey('settings-save'),
                    leading: _Badge(Icons.save_outlined),
                    title: Text(tr('Sauvegarder les réglages')),
                    subtitle: Text(
                      tr(
                        'Dans un fichier, avant de réinstaller l\'application',
                      ),
                    ),
                    onTap: () => saveSettings(context),
                  ),
                  ListTile(
                    key: const ValueKey('settings-restore'),
                    leading: _Badge(Icons.settings_backup_restore_rounded),
                    title: Text(tr('Restaurer les réglages')),
                    subtitle: Text(tr('Depuis ce fichier')),
                    onTap: () => restoreSettings(context),
                  ),
                ],
              ),
              _Section(tr('Intelligence artificielle')),
              _SettingsCard(
                children: [
                  ListTile(
                    leading: _Badge(Icons.auto_awesome_outlined),
                    title: Text(tr('IA intégrée')),
                    subtitle: Text(
                      ai.hasModel && ai.modelAvailable
                          ? tr('Activée · {v}', {
                              'v': ai.models?.spec.label ?? tr('modèle choisi'),
                            })
                          : ai.config.mode == AiMode.none &&
                                ai.config.userDisabled
                          ? tr('Désactivée : règles simples')
                          : tr(
                              'Modèle en préparation : règles simples en attendant',
                            ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                    onTap: () => openAiSettings(context),
                  ),
                ],
              ),
              _Section(tr('À propos')),
              _SettingsCard(
                children: [
                  UpdateSettingsTile(
                    leading: _Badge(Icons.system_update_alt_rounded),
                  ),
                  if (playStore)
                    ListTile(
                      key: const ValueKey('privacy-tile'),
                      leading: _Badge(Icons.privacy_tip_outlined),
                      title: Text(tr('Règles de confidentialité')),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                      onTap: () => launchUrl(
                        Uri.parse(privacyUrl),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  ListTile(
                    leading: _Badge(Icons.info_outline),
                    title: Text(tr('Tâches et mémos')),
                    subtitle: Text(
                      tr(
                        'Logiciel libre sous licence GPL-3.0. Les données restent sur vos appareils et sur les supports choisis. Elles sont chiffrées avant l\'envoi vers un stockage, mais lisibles par un service de tâches.',
                      ),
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

/// Icône d'un réglage, dans un carré arrondi teinté.
class _Badge extends StatelessWidget {
  const _Badge(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, size: 18, color: p.accent),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
    child: Text(
      title.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: Palette.of(context).faint),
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

/// Choix de la couleur d'accent : pastilles rondes.
class _AccentPicker extends StatelessWidget {
  const _AccentPicker();

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceScope.of(context);
    final p = Palette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ListTile(
      leading: const _Badge(Icons.palette_outlined),
      title: Text(tr('Couleur')),
      subtitle: Text(appearance.accent.label),
      trailing: Wrap(
        spacing: 10,
        children: [
          for (final a in AccentChoice.values)
            Tooltip(
              message: a.label,
              child: InkResponse(
                key: ValueKey('accent-${a.name}'),
                radius: 18,
                onTap: () => appearance.setAccent(a),
                child: Container(
                  width: 26,
                  height: 26,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: a == appearance.accent
                          ? p.text
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dark ? a.dark : a.light,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
