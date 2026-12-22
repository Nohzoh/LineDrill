import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/backup.dart';
import '../app/providers.dart';
import '../data/backup.dart';

/// Enregistre une sauvegarde là où l'utilisateur le choisit.
Future<void> saveBackup(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (await ref.read(backupProvider).save()) {
      messenger.showSnackBar(const SnackBar(content: Text('Sauvegarde enregistrée')));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_message(e, 'La sauvegarde n\'a pas pu être enregistrée.'))));
  }
}

/// Reprend une sauvegarde, après confirmation si des données sont en place.
Future<void> restoreBackup(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(backupProvider);
  final hasData = ref.read(gamesProvider).value?.games.isNotEmpty ?? false;
  try {
    final backup = await controller.pick();
    if (backup == null || !context.mounted) return;
    if (hasData && !await _confirm(context, backup)) return;
    final reminders = await controller.restore(backup);
    messenger.showSnackBar(SnackBar(
      content: Text('${_games(backup)} et ${_moves(backup)} restaurés.'
          '${reminders ? '' : ' Les rappels sont coupés : Android bloque les notifications.'}'),
    ));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_message(e, 'La sauvegarde n\'a pas pu être restaurée.'))));
  }
}

String _message(Object error, String fallback) => error is BackupException ? error.message : fallback;

String _games(Backup backup) => '${backup.gameCount} partie${backup.gameCount > 1 ? 's' : ''}';

String _moves(Backup backup) {
  final count = backup.repertoire.entries.length;
  return '$count coup${count > 1 ? 's' : ''} de référence';
}

Future<bool> _confirm(BuildContext context, Backup backup) async {
  final date = backup.createdAt.toLocal();
  final day = '${'${date.day}'.padLeft(2, '0')}/${'${date.month}'.padLeft(2, '0')}/${date.year}';
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Remplacer tes données ?'),
          content: Text('Sauvegarde du $day, pseudo ${backup.username} : '
              '${_games(backup)} et ${_moves(backup)}. '
              'Elle remplace les parties, le répertoire, les révisions et les réglages de ce téléphone.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remplacer')),
          ],
        ),
      ) ??
      false;
}
