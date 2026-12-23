import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../services/task_service.dart';
import '../sync/supports.dart';
import '../sync/sync_controller.dart';
import 'theme.dart';

/// Supports connectés en plus du stockage principal, dans l'écran Compte :
/// répartition des tâches, puis une carte par support.
class SupportsSection extends StatelessWidget {
  const SupportsSection({
    super.key,
    required this.controller,
    required this.onReconnect,
  });

  final SyncController controller;

  /// Ouvre la saisie d'un nouvel accès à un support.
  final void Function(Support) onReconnect;

  @override
  Widget build(BuildContext context) {
    final m = controller.supports;
    if (m.supports.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (m.several)
          _ModeCard(controller: controller)
        else
          SwitchListTile(
            key: const ValueKey('support-all'),
            contentPadding: EdgeInsets.zero,
            value: m.mirrorAll,
            title: Text(
              tr('Envoyer toutes les tâches à {label}', {
                'label': m.nameOf(m.supports.first.key),
              }),
            ),
            subtitle: Text(
              tr(
                'Sinon, vous choisissez où va chaque nouvelle tâche, et les autres restent sur cet appareil.',
              ),
            ),
            onChanged: controller.status == SyncStatus.syncing
                ? null
                : (v) => controller.setAloneChosen(!v),
          ),
        if (m.choosable) _DefaultSupport(controller: controller),
        const SizedBox(height: 12),
        for (final s in m.supports)
          _SupportCard(
            key: ValueKey('support-${s.key}'),
            controller: controller,
            support: s,
            onReconnect: () => onReconnect(s),
          ),
      ],
    );
  }
}

/// Choix entre « Combiné » et « Cloné ».
class _ModeCard extends StatelessWidget {
  const _ModeCard({required this.controller});

  final SyncController controller;

  Future<void> _change(BuildContext context, SyncMode mode) async {
    final m = controller.supports;
    if (mode == m.mode) return;
    if (mode == SyncMode.cloned) {
      final readable = m.supports.any((s) => s.config.service != null);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Copier toutes les tâches partout ?')),
          content: SizedBox(
            width: 440,
            child: Text(
              [
                tr(
                  'Les tâches en cours de chaque support sont copiées dans tous les autres. Ensuite, toute création, modification ou suppression est faite partout.',
                ),
                if (readable)
                  tr(
                    'Un service de tâches peut lire ce qu\'il reçoit, contrairement au stockage principal, où tout est chiffré.',
                  ),
                tr(
                  'En revenant au mode combiné, les tâches déjà copiées restent dans tous les supports.',
                ),
              ].join('\n\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Annuler')),
            ),
            FilledButton(
              key: const ValueKey('clone-confirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Copier partout')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await controller.setSyncMode(mode);
  }

  @override
  Widget build(BuildContext context) {
    final mode = controller.supports.mode;
    final busy = controller.status == SyncStatus.syncing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<SyncMode>(
          key: const ValueKey('sync-mode'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: SyncMode.combined,
              icon: const Icon(Icons.call_merge_rounded, size: 18),
              label: Text(tr('Combiné')),
            ),
            ButtonSegment(
              value: SyncMode.cloned,
              icon: const Icon(Icons.copy_all_rounded, size: 18),
              label: Text(tr('Cloné')),
            ),
          ],
          selected: {mode},
          onSelectionChanged: busy ? null : (v) => _change(context, v.first),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4, right: 4),
          child: Text(
            mode == SyncMode.combined
                ? tr(
                    'Les tâches de tous les supports sont dans une seule liste. Chaque nouvelle tâche va dans le support choisi.',
                  )
                : tr(
                    'Toutes les tâches sont dans tous les supports. Une création, une modification ou une suppression est faite partout.',
                  ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _DefaultSupport extends StatelessWidget {
  const _DefaultSupport({required this.controller});

  final SyncController controller;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: DropdownButtonFormField<String>(
      key: ValueKey('default-support-${controller.supports.defaultSupport}'),
      initialValue: controller.supports.defaultSupport ?? '',
      isExpanded: true,
      decoration: InputDecoration(
        labelText: tr('Nouvelles tâches dans'),
        border: const OutlineInputBorder(),
      ),
      items: [
        for (final (key, label) in supportChoices(controller))
          DropdownMenuItem(
            value: key ?? '',
            child: Text(label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) => controller.setDefaultSupport(v!.isEmpty ? null : v),
    ),
  );
}

/// Supports où une tâche peut aller ; clé `null` : le stockage principal,
/// ou cet appareil.
List<(String?, String)> supportChoices(SyncController c) => [
  (null, c.mainStorageLabel),
  for (final s in c.supports.supports) (s.key, c.supports.nameOf(s.key)),
];

class _SupportCard extends StatelessWidget {
  const _SupportCard({
    super.key,
    required this.controller,
    required this.support,
    required this.onReconnect,
  });

  final SyncController controller;
  final Support support;
  final VoidCallback onReconnect;

  Future<void> _remove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          tr('Déconnecter {label} ?', {'label': support.config.label}),
        ),
        content: Text(
          tr(
            'Les tâches restent dans l\'application et sur {label}. Elles ne sont plus synchronisées entre les deux depuis cet appareil.',
            {'label': support.config.label},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            key: const ValueKey('support-remove-ok'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Déconnecter')),
          ),
        ],
      ),
    );
    if (ok == true) await controller.removeSupport(support);
  }

  Future<void> _confirmDeletions(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Supprimer {n} tâches ?', {'n': support.heldDeletions})),
        content: Text(
          tr(
            'Elles n\'existent plus dans {label}. Elles seront supprimées de l\'application et de vos autres appareils.',
            {'label': support.config.label},
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Annuler')),
          ),
          FilledButton(
            key: const ValueKey('support-delete-ok'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Supprimer')),
          ),
        ],
      ),
    );
    if (ok == true) await controller.confirmDeletions(support);
  }

  Future<void> _chooseList(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final List<RemoteList> lists;
    try {
      lists = await controller.supports.listsOf(support);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(describeSyncError(e))));
      return;
    }
    if (!context.mounted) return;
    final current = support.config.preferredList;
    final chosen = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(tr('Liste des tâches sans liste')),
        children: [
          for (final l in lists)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, l.id),
              child: Row(
                children: [
                  Expanded(child: Text(l.name)),
                  if (l.id == current) const Icon(Icons.check, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null && chosen != current) {
      await controller.setPreferredList(support, chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = Palette.of(context);
    final s = support;
    final busy = controller.status == SyncStatus.syncing;
    final type = s.config.service;
    final small = theme.textTheme.bodySmall;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  s.lastError == null
                      ? Icons.cloud_done_outlined
                      : Icons.sync_problem,
                  color: s.lastError == null ? p.muted : p.danger,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type?.experimental ??
                                s.config.account!.type.experimental
                            ? '${s.config.label} (test)'
                            : s.config.label,
                        style: theme.textTheme.titleSmall,
                      ),
                      Text(s.config.summary, style: small),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              [
                type == null
                    ? tr('Données chiffrées')
                    : tr('Tâches lisibles par le service'),
                s.lastSync == null
                    ? tr('Pas encore synchronisé')
                    : tr('Dernière réussite : {v}', {
                        'v': DateFormat(
                          'd MMM y, HH:mm',
                          AppLanguage.intlLocale,
                        ).format(s.lastSync!),
                      }),
              ].join(' · '),
              style: small,
            ),
            if (s.lastError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: Text(
                  s.lastError!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Wrap(
              children: [
                if (s.heldDeletions > 0)
                  TextButton(
                    key: const ValueKey('support-deletions'),
                    onPressed: busy ? null : () => _confirmDeletions(context),
                    child: Text(tr('Voir les suppressions')),
                  ),
                if (type == ServiceType.caldav || type == ServiceType.vikunja)
                  TextButton(
                    key: const ValueKey('support-list'),
                    onPressed: busy || s.service == null
                        ? null
                        : () => _chooseList(context),
                    child: Text(tr('Liste par défaut')),
                  ),
                TextButton(
                  key: const ValueKey('support-access'),
                  onPressed: busy ? null : onReconnect,
                  child: Text(tr('Modifier l\'accès')),
                ),
                TextButton(
                  key: const ValueKey('support-remove'),
                  onPressed: busy ? null : () => _remove(context),
                  child: Text(tr('Déconnecter')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
