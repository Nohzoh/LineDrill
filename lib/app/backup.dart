import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup.dart';
import 'drill_controller.dart';
import 'providers.dart';
import 'reminders.dart';

/// Choix du fichier sur le téléphone. Remplacé en test.
abstract class BackupFiles {
  /// `false` si l'utilisateur annule.
  Future<bool> save(String name, Uint8List bytes);

  /// `null` si l'utilisateur annule.
  Future<Uint8List?> open();
}

class PickerBackupFiles implements BackupFiles {
  @override
  Future<bool> save(String name, Uint8List bytes) async =>
      await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'application/json') != null;

  // Pas de filtre sur l'extension : certains gestionnaires de fichiers
  // grisent les .json.
  @override
  Future<Uint8List?> open() async => (await FilePicker.pickFile())?.readAsBytes();
}

final backupFilesProvider = Provider<BackupFiles>((ref) => PickerBackupFiles());

/// Sauvegarde et restauration de toutes les données.
class BackupController {
  BackupController(this.ref);

  final Ref ref;

  /// Propose d'enregistrer un fichier de sauvegarde ; `false` si annulé.
  Future<bool> save() async {
    final now = ref.read(clockProvider)();
    final backup = await Backup.read(
      (await ref.read(importServiceProvider.future)).store,
      await ref.read(repertoireStoreProvider.future),
      now: now,
    );
    final day = '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'${now.day}'.padLeft(2, '0')}';
    return ref.read(backupFilesProvider).save('ouvertures-$day.json', utf8.encode(backup.encode()));
  }

  /// Fait choisir une sauvegarde et la vérifie, sans rien remplacer encore.
  Future<Backup?> pick() async {
    final bytes = await ref.read(backupFilesProvider).open();
    if (bytes == null) return null;
    return Backup.decode(utf8.decode(bytes, allowMalformed: true));
  }

  /// Remplace les données par [backup] et recharge l'appli.
  ///
  /// `false` si la sauvegarde avait des rappels qu'Android refuse ici.
  Future<bool> restore(Backup backup) async {
    await backup.restore(
      (await ref.read(importServiceProvider.future)).store,
      await ref.read(repertoireStoreProvider.future),
    );
    ref.invalidate(filterProvider);
    ref.invalidate(lineProvider);
    ref.invalidate(repertoireStoreProvider);
    ref.invalidate(importServiceProvider);
    // Une nouvelle installation n'a pas encore l'autorisation de notifier.
    if (!(await ref.read(remindersProvider.future)).enabled) return true;
    return ref.read(remindersProvider.notifier).enable();
  }
}

final backupProvider = Provider<BackupController>(BackupController.new);
