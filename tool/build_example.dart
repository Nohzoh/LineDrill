// ignore_for_file: avoid_print
// Génère les parties fictives du mode exemple :
//   dart run tool/build_example.dart > assets/example.pgn
//
// Un joueur inventé, quelques ouvertures courantes, des résultats tirés au
// sort (graine fixe). Aucune partie réelle, aucun vrai pseudo.
import 'dart:math';

import 'package:dartchess/dartchess.dart';

/// (coups, poids, chances de gain du joueur d'exemple)
const _white = [
  ('e4 e5 Nf3 Nc6 Bc4 Bc5 c3 Nf6 d3 d6 O-O O-O Re1 a6 Bb3 Ba7', 16, .60),
  ('e4 e5 Nf3 Nc6 Bc4 Nf6 d3 Be7 O-O O-O Re1 d6 c3 Na5 Bb5 a6', 12, .58),
  ('e4 e5 Nf3 Nf6 Nxe5 d6 Nf3 Nxe4 d4 d5 Bd3 Bd6 O-O O-O c4 c6', 6, .55),
  ('e4 c5 Nf3 d6 d4 cxd4 Nxd4 Nf6 Nc3 a6 Be2 e5 Nb3 Be7 O-O O-O', 16, .52),
  ('e4 c5 Nf3 Nc6 d4 cxd4 Nxd4 g6 Nc3 Bg7 Be3 Nf6 Bc4 O-O Bb3 d6', 12, .54),
  ('e4 c6 d4 d5 e5 Bf5 Nf3 e6 Be2 c5 O-O Nc6 c3 cxd4 cxd4 Nge7', 11, .28),
  ('e4 c6 d4 d5 exd5 cxd5 Bd3 Nc6 c3 Nf6 Bf4 Bg4 Qb3 Qd7 Nd2 e6', 9, .36),
  ('e4 e6 d4 d5 e5 c5 c3 Nc6 Nf3 Qb6 a3 c4 Nbd2 Na5 Be2 Bd7', 10, .47),
  ('e4 e6 d4 d5 exd5 exd5 Nf3 Nf6 Bd3 Bd6 O-O O-O Bg5 Bg4 Nbd2 Nbd7', 5, .50),
  ('e4 d5 exd5 Qxd5 Nc3 Qa5 d4 Nf6 Nf3 c6 Bc4 Bf5 Bd2 e6 Nd5 Qd8', 11, .56),
  ('e4 g6 d4 Bg7 Nc3 d6 Be3 a6 Qd2 b5 f3 Nd7 h4 h5 Nh3 Bb7', 6, .50),
];
const _black = [
  ('e4 e5 Nf3 Nc6 Bc4 Bc5 c3 Nf6 d3 d6 O-O O-O Re1 a6 Bb3 Ba7', 16, .55),
  ('e4 e5 Nf3 Nc6 Bb5 a6 Ba4 Nf6 O-O Be7 Re1 b5 Bb3 d6 c3 O-O', 13, .54),
  ('e4 e5 Nf3 Nc6 d4 exd4 Nxd4 Nf6 Nc3 Bb4 Nxc6 bxc6 Bd3 d5 exd5 cxd5', 10, .52),
  ('e4 e5 f4 exf4 Nf3 g5 h4 g4 Ne5 Nf6 Bc4 d5 exd5 Bd6 d4 Nh5', 6, .50),
  ('e4 e5 Nc3 Nf6 f4 exf4 e5 Ng8 Nf3 d6 d4 dxe5 Qe2 Be7 Qxe5 Nf6', 11, .30),
  ('d4 d5 c4 dxc4 e3 b5 a4 c6 axb5 cxb5 Qf3 Nc6 Qxc6+ Bd7 Qa6 e5', 14, .20),
  ('d4 d5 Bf4 Nf6 e3 e6 Nf3 Bd6 Bg3 O-O Bd3 c5 c3 Nc6 Nbd2 b6', 14, .56),
  ('d4 d5 Nf3 Nf6 c4 e6 Nc3 Be7 Bg5 O-O e3 h6 Bh4 b6 cxd5 Nxd5', 8, .50),
  ('c4 e5 Nc3 Nf6 g3 d5 cxd5 Nxd5 Bg2 Nb6 Nf3 Nc6 O-O Be7 d3 O-O', 6, .50),
];

void main() {
  final random = Random(64);
  final games = [
    for (final (white, lines) in [(true, _white), (false, _black)])
      for (final (line, weight, win) in lines)
        for (var i = 0; i < weight; i++) (white, line, win),
  ]..shuffle(random);
  for (final (i, (white, line, win)) in games.indexed) {
    final sans = line.split(' ');
    Position position = Chess.initial;
    for (final san in sans) {
      final move = position.parseSan(san);
      if (move == null) throw StateError('Coup illégal : $san dans $line');
      position = position.play(move);
    }
    final kept = sans.take(sans.length - random.nextInt(4)).toList();
    final roll = random.nextDouble();
    // 6 % de nulles, le reste selon les chances de gain.
    final result = roll < .06
        ? '1/2-1/2'
        : (roll - .06) / .94 < win == white
            ? '1-0'
            : '0-1';
    final day = DateTime.utc(2026, 9).add(Duration(days: i * 85 ~/ games.length));
    final date = '${day.year}.${'${day.month}'.padLeft(2, '0')}.${'${day.day}'.padLeft(2, '0')}';
    final opponent = 'Adversaire ${i + 1}';
    final myElo = 1180 + i * 60 ~/ games.length + random.nextInt(20);
    final theirElo = 1120 + random.nextInt(180);
    final text = [
      for (final (ply, san) in kept.indexed) ply.isEven ? '${ply ~/ 2 + 1}. $san' : san,
    ].join(' ');
    print('[White "${white ? 'Exemple' : opponent}"]\n[Black "${white ? opponent : 'Exemple'}"]\n'
        '[Result "$result"]\n[UTCDate "$date"]\n[TimeControl "300"]\n'
        '[WhiteElo "${white ? myElo : theirElo}"]\n[BlackElo "${white ? theirElo : myElo}"]\n\n'
        '$text $result\n');
  }
}
