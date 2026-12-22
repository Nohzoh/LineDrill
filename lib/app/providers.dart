import 'dart:io';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/game_record.dart';
import 'board_style.dart';
import '../core/opening_tree.dart';
import '../core/repertoire.dart';
import '../core/weak_lines.dart';
import '../data/chesscom_client.dart';
import '../data/game_store.dart';
import '../data/import_service.dart';
import '../data/lichess_explorer.dart';
import '../data/repertoire_store.dart';

/// Dossier privé de l'appli, où vivent parties, répertoire et réglages.
final appDirProvider = FutureProvider<Directory>((ref) => getApplicationSupportDirectory());

/// Mode exemple : parties fictives, pour essayer l'appli sans compte.
///
/// Il vit dans son propre sous-dossier : rien de ce qu'on y fait (répertoire,
/// révisions, réglages) ne touche aux vraies données.
class ExampleNotifier extends Notifier<bool> {
  static const username = 'Exemple';

  @override
  bool build() => false;

  Future<Directory> _dir() async => Directory('${(await ref.read(appDirProvider.future)).path}/example');

  /// Repart d'un exemple neuf à chaque ouverture.
  Future<void> open() async {
    final pgn = await rootBundle.loadString('assets/example.pgn', cache: false);
    final dir = await _dir();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    Directory('${dir.path}/pgn').createSync(recursive: true);
    File('${dir.path}/username.txt').writeAsStringSync(username);
    File('${dir.path}/pgn/2026-11.pgn').writeAsStringSync(pgn);
    _switch(true);
  }

  void close() => _switch(false);

  void _switch(bool example) {
    ref.invalidate(filterProvider);
    ref.invalidate(lineProvider);
    state = example;
  }
}

final exampleProvider = NotifierProvider<ExampleNotifier, bool>(ExampleNotifier.new);

/// Dossier des données affichées : celui de l'appli, ou celui de l'exemple.
final dataDirProvider = FutureProvider<Directory>((ref) async {
  final example = ref.watch(exampleProvider);
  final root = await ref.watch(appDirProvider.future);
  return example ? Directory('${root.path}/example') : root;
});

final importServiceProvider = FutureProvider<ImportService>((ref) async {
  final dir = await ref.watch(dataDirProvider.future);
  final client = ChessComClient();
  ref.onDispose(client.close);
  return ImportService(client, GameStore(dir));
});

/// Parties importées et pseudo associé.
class GamesState {
  const GamesState({this.username, this.games = const []});

  final String? username;
  final List<GameRecord> games;
}

class GamesNotifier extends AsyncNotifier<GamesState> {
  @override
  Future<GamesState> build() async {
    final service = await ref.watch(importServiceProvider.future);
    return GamesState(
      username: await service.store.username(),
      games: await service.loadGames(),
    );
  }

  /// Importe les parties ; l'erreur éventuelle est relancée à l'appelant
  /// et l'état précédent est conservé.
  Future<void> sync(String username, {int monthsBack = 3, ImportProgress? onProgress}) async {
    final service = await ref.read(importServiceProvider.future);
    await service.sync(username, monthsBack: monthsBack, onProgress: onProgress);
    state = AsyncData(GamesState(
      username: await service.store.username(),
      games: await service.loadGames(),
    ));
  }
}

final gamesProvider = AsyncNotifierProvider<GamesNotifier, GamesState>(GamesNotifier.new);

class FilterNotifier extends Notifier<GameFilter> {
  @override
  GameFilter build() => const GameFilter(color: Side.white);

  void setColor(Side color) {
    if (color == state.color) return;
    state = state.copyWith(color: color);
    ref.read(lineProvider.notifier).set(const []);
  }

  void toggleTimeClass(TimeClass timeClass) {
    final classes = {...state.timeClasses};
    if (!classes.remove(timeClass)) classes.add(timeClass);
    state = state.copyWith(timeClasses: classes);
  }
}

final filterProvider = NotifierProvider<FilterNotifier, GameFilter>(FilterNotifier.new);

/// Arbre des parties filtrées ; `null` tant que les parties chargent.
final treeProvider = Provider<OpeningTree?>((ref) {
  final games = ref.watch(gamesProvider).value?.games;
  if (games == null) return null;
  return OpeningTree.build(games, ref.watch(filterProvider));
});

/// Arbre de toutes mes parties avec une couleur, sans filtre de cadence.
final fullTreeProvider = Provider.family<OpeningTree?, Side>((ref, color) {
  final games = ref.watch(gamesProvider).value?.games;
  return games == null ? null : OpeningTree.build(games, GameFilter(color: color));
});

/// Ma ligne la plus coûteuse, toutes couleurs confondues, avec sa position.
final worstLineProvider = Provider<({Side color, WeakLine line, OpeningTree tree})?>((ref) {
  ({Side color, WeakLine line, OpeningTree tree})? worst;
  for (final color in Side.values) {
    final tree = ref.watch(fullTreeProvider(color));
    if (tree == null) continue;
    for (final line in weakLines(tree)) {
      // Le tout premier coup adverse (1.d4) est trop vague pour s'y entraîner.
      if (line.line.length < 2) continue;
      if (worst == null || line.cost > worst.line.cost) worst = (color: color, line: line, tree: tree);
      break;
    }
  }
  return worst;
});

/// Ligne affichée dans l'arbre, en SAN depuis la position initiale.
class LineNotifier extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  void set(List<String> line) => state = List.unmodifiable(line);
}

final lineProvider = NotifierProvider<LineNotifier, List<String>>(LineNotifier.new);

/// Lignes faibles de l'arbre filtré.
final weakLinesProvider = Provider<List<WeakLine>>((ref) {
  final tree = ref.watch(treeProvider);
  return tree == null ? const [] : weakLines(tree);
});

final repertoireStoreProvider = FutureProvider<RepertoireStore>(
  (ref) async => RepertoireStore(await ref.watch(dataDirProvider.future)),
);

/// Répertoire de l'utilisateur, enregistré à chaque modification.
class RepertoireNotifier extends AsyncNotifier<Repertoire> {
  @override
  Future<Repertoire> build() async =>
      (await ref.watch(repertoireStoreProvider.future)).loadRepertoire();

  Future<void> _save(Repertoire Function(Repertoire) change) async {
    // État courant s'il est chargé : deux modifications rapprochées ne
    // s'écrasent pas.
    final next = change(state.value ?? await future);
    state = AsyncData(next);
    await (await ref.read(repertoireStoreProvider.future)).saveRepertoire(next);
  }

  Future<void> setReference(Side color, Position position, String san, List<String> line) =>
      _save((r) => r.withEntry(RepertoireEntry(
            color: color,
            positionKey: positionKey(position),
            san: san,
            line: List.unmodifiable(line),
          )));

  Future<void> remove(Side color, String key) => _save((r) => r.without(color, key));

  /// Ajoute ou remplace plusieurs coups de référence en une fois.
  Future<void> addAll(Iterable<RepertoireEntry> entries) => _save((r) {
        var next = r;
        for (final e in entries) {
          next = next.withEntry(e);
        }
        return next;
      });
}

final repertoireProvider =
    AsyncNotifierProvider<RepertoireNotifier, Repertoire>(RepertoireNotifier.new);

/// Respect du répertoire dans les parties filtrées (couleur et cadence).
final repertoireUsageProvider = Provider<Map<String, EntryUsage>>((ref) {
  final tree = ref.watch(treeProvider);
  final repertoire = ref.watch(repertoireProvider).value;
  if (tree == null || repertoire == null) return const {};
  return repertoireUsage(tree.games, repertoire);
});

/// Jeton personnel Lichess pour l'explorateur.
class LichessTokenNotifier extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async => (await ref.watch(repertoireStoreProvider.future)).lichessToken();

  Future<void> set(String? token) async {
    await (await ref.read(repertoireStoreProvider.future)).setLichessToken(token);
    state = AsyncData(await (await ref.read(repertoireStoreProvider.future)).lichessToken());
  }
}

final lichessTokenProvider =
    AsyncNotifierProvider<LichessTokenNotifier, String?>(LichessTokenNotifier.new);

final explorerClientProvider = Provider<LichessExplorerClient>((ref) {
  final client = LichessExplorerClient();
  ref.onDispose(client.close);
  return client;
});

/// Apparence de l'échiquier, enregistrée dans les réglages.
class BoardStyleNotifier extends AsyncNotifier<BoardStyle> {
  @override
  Future<BoardStyle> build() async {
    final settings = await (await ref.watch(repertoireStoreProvider.future)).settings();
    final board = settings['board'];
    return board is Map ? BoardStyle.fromJson(board.cast<String, Object?>()) : const BoardStyle();
  }

  Future<void> set(BoardStyle style) async {
    state = AsyncData(style);
    await (await ref.read(repertoireStoreProvider.future)).updateSetting('board', style.toJson());
  }
}

final boardStyleProvider =
    AsyncNotifierProvider<BoardStyleNotifier, BoardStyle>(BoardStyleNotifier.new);
