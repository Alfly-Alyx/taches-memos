import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../update/update_controller.dart';
import '../update/version.dart';
import 'ai_settings_page.dart' show formatBytes;
import 'theme.dart';

class UpdateScope extends InheritedNotifier<UpdateController> {
  const UpdateScope({
    super.key,
    required UpdateController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Null hors de l'application (tests d'écrans).
  static UpdateController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UpdateScope>()?.notifier;
}

/// Carte « nouvelle version », juste au-dessus du champ d'ajout, tant
/// qu'une mise à jour attend.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final u = UpdateScope.maybeOf(context);
    if (u == null || u.update == null) return const SizedBox.shrink();
    final show = switch (u.status) {
      UpdateStatus.available ||
      UpdateStatus.downloading ||
      UpdateStatus.ready ||
      UpdateStatus.installing ||
      UpdateStatus.failed => true,
      _ => false,
    };
    if (!show) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: UpdateCard(controller: u),
    );
  }
}

class UpdateCard extends StatelessWidget {
  const UpdateCard({super.key, required this.controller});

  final UpdateController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final c = controller;
    final up = c.update!;
    final windows = c.platform == 'windows';
    final size = formatBytes(up.size);
    final (String title, String detail) = switch (c.status) {
      UpdateStatus.downloading => (
        tr('Nouvelle version {version}', {'version': up.version}),
        tr('Téléchargement : {v} sur {size} ({v2} %)', {
          'v': formatBytes(c.received),
          'size': size,
          'v2': (c.progress * 100).floor(),
        }),
      ),
      UpdateStatus.ready => (
        tr('Nouvelle version {version} prête', {'version': up.version}),
        windows
            ? tr(
                "L'application va se fermer, s'installer et se relancer. Windows demandera l'autorisation d'installer.",
              )
            : tr('Android va demander de confirmer l\'installation.'),
      ),
      UpdateStatus.installing => (
        tr('Installation de la version {version}…', {'version': up.version}),
        '',
      ),
      UpdateStatus.failed => (
        tr('Mise à jour {version} impossible', {'version': up.version}),
        c.error ?? '',
      ),
      _ => (
        tr('Nouvelle version {version} disponible', {'version': up.version}),
        tr('Version actuelle : {appVersion} · {size}', {
          'appVersion': appVersion,
          'size': size,
        }),
      ),
    };
    final action = switch (c.status) {
      UpdateStatus.ready => FilledButton(
        key: const ValueKey('update-install'),
        onPressed: c.install,
        child: Text(windows ? tr('Redémarrer et installer') : tr('Installer')),
      ),
      UpdateStatus.available => FilledButton(
        key: const ValueKey('update-install'),
        onPressed: c.install,
        child: Text(tr('Mettre à jour')),
      ),
      UpdateStatus.failed => TextButton(
        onPressed: c.download,
        child: Text(tr('Réessayer')),
      ),
      _ => null,
    };
    return Container(
      key: const ValueKey('update-card'),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: p.accentSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.system_update_alt_rounded, size: 18, color: p.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: p.text,
                      ),
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: p.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (action != null) ...[const SizedBox(width: 8), action],
            ],
          ),
          if (c.status == UpdateStatus.downloading) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: c.progress,
                minHeight: 6,
                backgroundColor: p.line,
                color: p.accent,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Ligne « Version » des paramètres, avec la recherche manuelle.
class UpdateSettingsTile extends StatelessWidget {
  const UpdateSettingsTile({super.key, required this.leading});

  final Widget leading;

  @override
  Widget build(BuildContext context) {
    final c = UpdateScope.maybeOf(context);
    final subtitle = switch (c?.status) {
      null => tr('Version {appVersion}', {'appVersion': appVersion}),
      UpdateStatus.checking => tr('Version {appVersion} · recherche…', {
        'appVersion': appVersion,
      }),
      UpdateStatus.upToDate => tr('Version {appVersion} · à jour', {
        'appVersion': appVersion,
      }),
      UpdateStatus.available ||
      UpdateStatus.downloading ||
      UpdateStatus.ready ||
      UpdateStatus.installing => tr(
        'Version {appVersion} · version {v} disponible',
        {'appVersion': appVersion, 'v': c!.update?.version},
      ),
      UpdateStatus.failed => tr('Version {appVersion} · {v}', {
        'appVersion': appVersion,
        'v': c!.error ?? '',
      }),
      UpdateStatus.idle =>
        c!.error == null
            ? tr('Version {appVersion}', {'appVersion': appVersion})
            : tr('Version {appVersion} · {error}', {
                'appVersion': appVersion,
                'error': c.error,
              }),
    };
    return ListTile(
      key: const ValueKey('update-tile'),
      leading: leading,
      title: Text(tr('Mises à jour')),
      subtitle: Text(subtitle),
      trailing: c == null || !c.supported
          ? null
          : switch (c.status) {
              // Une version attend : le bouton installe, comme la carte en
              // haut de la liste (avant, seul « Rechercher » était proposé).
              UpdateStatus.available || UpdateStatus.ready => FilledButton(
                key: const ValueKey('update-settings-install'),
                onPressed: c.install,
                child: Text(
                  c.status == UpdateStatus.ready && c.platform == 'windows'
                      ? tr('Redémarrer et installer')
                      : tr('Mettre à jour'),
                ),
              ),
              UpdateStatus.downloading || UpdateStatus.installing => null,
              _ => TextButton(
                key: const ValueKey('update-check'),
                onPressed: c.status == UpdateStatus.checking ? null : c.check,
                child: Text(tr('Rechercher')),
              ),
            },
    );
  }
}
