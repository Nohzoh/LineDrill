import 'dart:convert';

import '../core/drill.dart';
import '../core/repertoire.dart';
import 'chesscom_client.dart';
import 'game_store.dart';
import 'repertoire_store.dart';

class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Toutes les données de l'appli dans un seul fichier JSON, à ranger ailleurs
/// ou à reprendre dans une autre installation.
///
/// Le jeton Lichess n'en fait pas partie : c'est un secret, et il se recrée
/// en une minute.
class Backup {
  Backup({
    required this.createdAt,
    required this.username,
    required this.pgnByMonth,
    required this.repertoire,
    required this.deck,
    required this.settings,
  });

  /// Reconnaît le fichier, quel que soit le nom de l'appli qui l'a écrit.
  static const _format = 'chess-openings-backup';
  static const _version = 1;

  final DateTime createdAt;
  final String username;
  final Map<ArchiveMonth, String> pgnByMonth;
  final Repertoire repertoire;
  final DrillDeck deck;
  final Map<String, Object?> settings;

  /// Nombre de parties, variantes comprises.
  late final int gameCount =
      pgnByMonth.values.fold(0, (sum, pgn) => sum + '[White "'.allMatches(pgn).length);

  static Future<Backup> read(GameStore games, RepertoireStore store, {required DateTime now}) async {
    final username = await games.username();
    if (username == null) throw const BackupException('Il n\'y a encore rien à sauvegarder.');
    return Backup(
      createdAt: now,
      username: username,
      pgnByMonth: {for (final m in await games.storedMonths()) m: await games.readMonth(m)},
      repertoire: await store.loadRepertoire(),
      deck: await store.loadDeck(),
      settings: await store.settings(),
    );
  }

  /// Remplace toutes les données par celles de la sauvegarde.
  Future<void> restore(GameStore games, RepertoireStore store) async {
    await games.clearGames();
    await games.setUsername(username);
    for (final entry in pgnByMonth.entries) {
      await games.writeMonth(entry.key, entry.value);
    }
    await store.saveRepertoire(repertoire);
    await store.saveDeck(deck);
    await store.replaceSettings(settings);
  }

  String encode() => jsonEncode({
        'format': _format,
        'version': _version,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'username': username,
        'repertoire': repertoire.toJson(),
        'drill': deck.toJson(),
        'settings': settings,
        'pgn': {for (final e in pgnByMonth.entries) e.key.key: e.value},
      });

  /// Lit et vérifie tout le fichier : une sauvegarde abîmée est refusée avant
  /// d'avoir touché aux données en place.
  static Backup decode(String source) {
    const unknown = BackupException('Ce fichier n\'est pas une sauvegarde de l\'appli, ou il est abîmé.');
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      throw unknown;
    }
    if (json is! Map || json['format'] != _format) throw unknown;
    final version = json['version'];
    if (version is! int) throw unknown;
    if (version > _version) {
      throw const BackupException('Cette sauvegarde vient d\'une version plus récente. Mets d\'abord l\'appli à jour.');
    }
    try {
      final username = (json['username'] as String).trim();
      if (username.isEmpty) throw unknown;
      return Backup(
        createdAt: DateTime.parse(json['createdAt'] as String),
        username: username,
        pgnByMonth: {
          for (final e in (json['pgn'] as Map).entries) _month(e.key as String): e.value as String,
        },
        repertoire: Repertoire.fromJson(json['repertoire'] as List<Object?>),
        deck: DrillDeck.fromJson((json['drill'] as Map).cast<String, Object?>()),
        settings: (json['settings'] as Map).cast<String, Object?>(),
      );
    } on BackupException {
      rethrow;
    } catch (_) {
      // Champ absent ou du mauvais type.
      throw unknown;
    }
  }

  static ArchiveMonth _month(String key) {
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(key);
    if (match == null) throw const FormatException('mois invalide');
    return ArchiveMonth(int.parse(match[1]!), int.parse(match[2]!));
  }
}
