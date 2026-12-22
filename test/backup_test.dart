import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' show Rating;
import 'package:linedrill/app/backup.dart';
import 'package:linedrill/app/drill_controller.dart';
import 'package:linedrill/app/providers.dart';
import 'package:linedrill/app/reminders.dart';
import 'package:linedrill/core/opening_tree.dart';
import 'package:linedrill/core/reminders.dart';
import 'package:linedrill/core/repertoire.dart';
import 'package:linedrill/data/backup.dart';
import 'package:linedrill/data/chesscom_client.dart';
import 'package:linedrill/data/game_store.dart';
import 'package:linedrill/data/repertoire_store.dart';
import 'package:linedrill/main.dart';
import 'package:linedrill/ui/home_shell.dart';
import 'package:linedrill/ui/welcome_screen.dart';

const _pgn = '[White "Moi"]\n[Black "Zoé"]\n[Result "1-0"]\n[TimeControl "60"]\n\n1. e4 e5 1-0\n\n'
    '[White "y"]\n[Black "Moi"]\n[Result "1-0"]\n[TimeControl "60"]\n\n1. d4 d5 1-0\n';

/// Le « téléphone » : un seul fichier, partagé entre deux installations.
class _FakeFiles implements BackupFiles {
  String? name;
  Uint8List? bytes;

  @override
  Future<bool> save(String name, Uint8List bytes) async {
    this.name = name;
    this.bytes = bytes;
    return true;
  }

  @override
  Future<Uint8List?> open() async => bytes;
}

class _FakeScheduler implements ReminderScheduler {
  bool granted = true;
  int asked = 0;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return granted;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {}
}

/// Données d'une installation utilisée : parties, répertoire, révision, réglages, jeton.
Future<void> _fill(Directory dir) async {
  final games = GameStore(dir);
  await games.setUsername('Moi');
  await games.writeMonth(const ArchiveMonth(2026, 11), _pgn);
  final store = RepertoireStore(dir);
  final entry = RepertoireEntry(
    color: Side.white,
    positionKey: positionKey(Chess.initial),
    san: 'e4',
    line: const [],
  );
  await store.saveRepertoire(Repertoire([entry]));
  await store.saveDeck((await store.loadDeck()).rate(entry.id, Rating.good, DateTime.utc(2026, 12, 1)));
  await store.updateSetting('reminders', const ReminderSettings(enabled: true, proposed: true).toJson());
  await store.updateSetting('board', {'theme': 'blue'});
  await store.setLichessToken('lip_secret');
}

/// Contenu de tous les fichiers d'une installation, sans le jeton.
Map<String, String> _content(Directory dir) => {
      for (final f in dir.listSync(recursive: true).whereType<File>())
        if (!f.path.endsWith('lichess_token.txt')) f.path.substring(dir.path.length): f.readAsStringSync(),
    };

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (find.byType(CircularProgressIndicator).evaluate().isEmpty) await tester.pumpAndSettle();
}

void main() {
  late Directory from;
  late Directory to;
  setUp(() {
    from = Directory.systemTemp.createTempSync('from');
    to = Directory.systemTemp.createTempSync('to');
  });
  tearDown(() {
    from.deleteSync(recursive: true);
    to.deleteSync(recursive: true);
  });

  group('fichier', () {
    Future<String> encoded() async {
      await _fill(from);
      return (await Backup.read(GameStore(from), RepertoireStore(from), now: DateTime(2026, 12, 22))).encode();
    }

    test('aller-retour : les fichiers sont identiques, sans le jeton', () async {
      final source = await encoded();
      expect(source, isNot(contains('lip_secret')));

      // Une installation déjà utilisée est entièrement remplacée.
      await GameStore(to).setUsername('Autre');
      await GameStore(to).writeMonth(const ArchiveMonth(2025, 1), 'ancien');
      await RepertoireStore(to).updateSetting('vieux', 1);
      final backup = Backup.decode(source);
      expect(backup.gameCount, 2);
      await backup.restore(GameStore(to), RepertoireStore(to));
      expect(_content(to), _content(from));
      expect(await RepertoireStore(to).lichessToken(), isNull);
    });

    test('rien à sauvegarder', () {
      expect(Backup.read(GameStore(to), RepertoireStore(to), now: DateTime(2026)), throwsA(isA<BackupException>()));
    });

    test('fichiers refusés', () async {
      final good = jsonDecode(await encoded()) as Map<String, Object?>;
      for (final bad in [
        '',
        'pas du json',
        '[]',
        '{"format":"autre"}',
        jsonEncode({...good, 'version': 'x'}),
        jsonEncode({...good}..remove('drill')),
        jsonEncode({...good, 'username': ' '}),
        jsonEncode({...good, 'repertoire': [{'color': 'rouge'}]}),
        // Un nom de mois ne doit jamais pouvoir désigner un autre fichier.
        jsonEncode({...good, 'pgn': {'../../settings': 'x'}}),
      ]) {
        expect(() => Backup.decode(bad), throwsA(isA<BackupException>()), reason: bad);
      }
      expect(
        () => Backup.decode(jsonEncode({...good, 'version': 2})),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains('plus récente'))),
      );
    });
  });

  group('appli', () {
    late _FakeFiles files;
    late _FakeScheduler scheduler;
    setUp(() {
      files = _FakeFiles();
      scheduler = _FakeScheduler();
    });

    Future<ProviderContainer> open(WidgetTester tester, Directory dir) async {
      tester.view.physicalSize = const Size(1080, 5000);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          appDirProvider.overrideWith((ref) async => dir),
          reminderSchedulerProvider.overrideWithValue(scheduler),
          backupFilesProvider.overrideWithValue(files),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 22, 14)),
        ],
        child: const LineDrillApp(),
      ));
      await _settle(tester);
      return ProviderScope.containerOf(tester.element(find.byType(LineDrillApp)));
    }

    Future<void> tapInSettings(WidgetTester tester, String label) async {
      await tester.tap(find.byTooltip('Réglages'));
      await _settle(tester);
      await tester.tap(find.text(label));
      await _settle(tester);
    }

    testWidgets('d\'une installation à l\'autre', (tester) async {
      await tester.runAsync(() => _fill(from));
      await open(tester, from);
      await tapInSettings(tester, 'Sauvegarder');
      expect(find.text('Sauvegarde enregistrée'), findsOneWidget);
      expect(files.name, 'ouvertures-2026-12-22.json');

      scheduler.asked = 0;
      final container = await open(tester, to);
      expect(find.byType(WelcomeScreen), findsOneWidget);
      await tester.tap(find.text('Reprendre une sauvegarde'));
      await _settle(tester);
      expect(find.textContaining('2 parties et 1 coup de référence restaurés.'), findsOneWidget);
      await _settle(tester);
      expect(find.byType(HomeShell), findsOneWidget);
      expect(container.read(gamesProvider).value!.games, hasLength(2));
      expect(container.read(repertoireProvider).value!.entries.single.san, 'e4');
      expect(container.read(deckProvider).value!.toJson(), hasLength(1));
      // Les rappels repris demandent l'autorisation à la nouvelle installation.
      expect(scheduler.asked, 1);
      expect(container.read(remindersProvider).value!.enabled, isTrue);
    });

    testWidgets('rappels coupés si Android les refuse', (tester) async {
      await tester.runAsync(() => _fill(from));
      await open(tester, from);
      await tapInSettings(tester, 'Sauvegarder');
      scheduler.granted = false;
      final container = await open(tester, to);
      await tester.tap(find.text('Reprendre une sauvegarde'));
      await _settle(tester);
      expect(find.textContaining('Les rappels sont coupés'), findsOneWidget);
      expect(container.read(remindersProvider).value!.enabled, isFalse);
    });

    testWidgets('confirmation avant de remplacer, et fichier abîmé sans effet', (tester) async {
      await tester.runAsync(() => _fill(from));
      await open(tester, from);
      await tapInSettings(tester, 'Sauvegarder');

      await tester.runAsync(() async {
        await _fill(to);
        await RepertoireStore(to).saveRepertoire(Repertoire());
      });
      final container = await open(tester, to);
      final before = _content(to);
      await tapInSettings(tester, 'Restaurer');
      expect(find.textContaining('Sauvegarde du 22/12/2026, pseudo Moi : 2 parties et 1 coup'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await _settle(tester);
      expect(_content(to), before);

      final good = files.bytes;
      files.bytes = utf8.encode('{"format":');
      await tester.tap(find.text('Restaurer'));
      await _settle(tester);
      expect(find.textContaining('n\'est pas une sauvegarde'), findsOneWidget);
      expect(_content(to), before);

      files.bytes = good;
      await tester.tap(find.text('Restaurer'));
      await _settle(tester);
      await tester.tap(find.text('Remplacer'));
      await _settle(tester);
      expect(container.read(repertoireProvider).value!.entries, hasLength(1));
    });

    testWidgets('pas de sauvegarde en mode exemple', (tester) async {
      await open(tester, to);
      await tester.tap(find.text('Voir un exemple sans compte'));
      await _settle(tester);
      await tester.tap(find.byTooltip('Réglages'));
      await _settle(tester);
      expect(find.text('Sauvegarder'), findsNothing);
    });
  });
}
