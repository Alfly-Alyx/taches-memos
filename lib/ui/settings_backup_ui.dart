import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:taches_memos/l10n/tr.dart';

import '../sync/settings_backup.dart';
import 'ai_scope.dart';
import 'appearance.dart';
import 'sync_scope.dart';

void _say(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// « Sauvegarder les réglages » : mot de passe, puis emplacement du fichier.
Future<void> saveSettings(BuildContext context) async {
  final sync = SyncScope.read(context);
  final password = await showDialog<String>(
    context: context,
    builder: (_) => _PasswordDialog(
      title: tr('Sauvegarder les réglages'),
      text: tr(
        'Le fichier contient vos réglages, vos comptes de synchronisation et leurs mots de passe. Il est chiffré avec le mot de passe que vous choisissez ici : sans lui, le fichier est inutilisable.\n\nLes tâches et mémos n\'y sont pas : ils reviennent par la synchronisation. Sans synchronisation, désinstaller l\'application les efface.',
      ),
      action: tr('Sauvegarder'),
      minLength: SettingsBackup.minPassword,
    ),
  );
  if (password == null) return;
  try {
    final bytes = await SettingsBackup(sync.db, sync.secrets).export(password);
    final uri = await FilePicker.saveFile(
      fileName: SettingsBackup.fileName,
      bytes: bytes,
    );
    if (uri == null || !context.mounted) return;
    _say(context, tr('Réglages sauvegardés.'));
  } catch (e) {
    if (context.mounted) _say(context, tr('Échec : {e}', {'e': e}));
  }
}

/// « Restaurer les réglages » : fichier, puis son mot de passe.
Future<void> restoreSettings(BuildContext context) async {
  final sync = SyncScope.read(context);
  final ai = AiScope.read(context);
  final appearance = context
      .getInheritedWidgetOfExactType<AppearanceScope>()
      ?.notifier;
  if (sync.isConfigured || sync.config != null) {
    _say(
      context,
      tr(
        'Cet appareil a déjà un compte de synchronisation : déconnectez-le avant de restaurer.',
      ),
    );
    return;
  }
  // Tous les fichiers : Android ne connaît pas l'extension .tmr.
  final picked = await FilePicker.pickFiles();
  final path = picked.isEmpty ? null : picked.first.path;
  if (path == null || !context.mounted) return;
  final password = await showDialog<String>(
    context: context,
    builder: (_) => _PasswordDialog(
      title: tr('Restaurer les réglages'),
      text: tr('Mot de passe choisi lors de la sauvegarde.'),
      action: tr('Restaurer'),
    ),
  );
  if (password == null) return;
  try {
    final file = File(path);
    if (await file.length() > 1 << 20) {
      throw SettingsBackupException(
        tr('Ce fichier n\'est pas une sauvegarde des réglages.'),
      );
    }
    await SettingsBackup(
      sync.db,
      sync.secrets,
    ).restore(await file.readAsBytes(), password);
    await appearance?.load();
    await ai.init();
    await sync.init();
    if (context.mounted) _say(context, tr('Réglages restaurés.'));
  } catch (e) {
    if (context.mounted) _say(context, tr('Échec : {e}', {'e': e}));
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({
    required this.title,
    required this.text,
    required this.action,
    this.minLength = 1,
  });

  final String title;
  final String text;
  final String action;
  final int minLength;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  bool _hidden = true;

  bool get _ok => _password.text.length >= widget.minLength;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    if (_ok) Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.text),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('backup-password'),
            controller: _password,
            autofocus: true,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: tr('Mot de passe du fichier'),
              helperText: widget.minLength > 1
                  ? tr('{n} caractères au moins', {'n': widget.minLength})
                  : null,
              suffixIcon: IconButton(
                tooltip: _hidden ? tr('Afficher') : tr('Masquer'),
                icon: Icon(
                  _hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => setState(() => _hidden = !_hidden),
              ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Annuler')),
      ),
      FilledButton(
        key: const ValueKey('backup-ok'),
        onPressed: _ok ? _submit : null,
        child: Text(widget.action),
      ),
    ],
  );
}
