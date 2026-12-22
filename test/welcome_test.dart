import 'dart:async';
import 'dart:io';

import 'package:dartchess/dartchess.dart' hide File;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:linedrill/app/drill_controller.dart';
import 'package:linedrill/app/providers.dart';
import 'package:linedrill/app/reminders.dart';
import 'package:linedrill/core/reminders.dart';
import 'package:linedrill/data/chesscom_client.dart';
import 'package:linedrill/data/game_store.dart';
import 'package:linedrill/data/import_service.dart';
import 'package:linedrill/main.dart';
import 'package:linedrill/ui/home_shell.dart';
import 'package:linedrill/ui/welcome_screen.dart';

/// Notifications factices : garde les derniers rappels programmés.
class _FakeScheduler implements ReminderScheduler {
  bool granted = true;
  List<Reminder>? scheduled;

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<void> replaceAll(List<Reminder> reminders) async => scheduled = reminders;
}

/// Laisse finir les entrées-sorties réelles (fichiers) puis les animations.
/// Pas de `pumpAndSettle` tant qu'un indicateur de chargement tourne : il ne
/// se stabiliserait jamais.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (find.byType(CircularProgressIndicator).evaluate().isEmpty) await tester.pumpAndSettle();
}

void main() {
  late Directory dir;
  late _FakeScheduler scheduler;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('linedrill');
    scheduler = _FakeScheduler();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<ProviderContainer> pump(WidgetTester tester, {http.Client? chessCom, DateTime? now}) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        appDirProvider.overrideWith((ref) async => dir),
        reminderSchedulerProvider.overrideWithValue(scheduler),
        if (now != null) clockProvider.overrideWithValue(() => now),
        if (chessCom != null)
          importServiceProvider.overrideWith((ref) async => ImportService(
                ChessComClient(httpClient: chessCom),
                GameStore(await ref.watch(dataDirProvider.future)),
              )),
      ],
      child: const LineDrillApp(),
    ));
    await _settle(tester);
    return ProviderScope.containerOf(tester.element(find.byType(LineDrillApp)));
  }

  testWidgets('premier lancement : pseudo vide, inconnu, sans partie', (tester) async {
    var archives = '{"archives":[]}';
    var status = 404;
    await pump(tester, chessCom: MockClient((_) async => http.Response(archives, status)));
    expect(find.byType(WelcomeScreen), findsOneWidget);

    await tester.tap(find.text('Trouver mes points faibles'));
    await _settle(tester);
    expect(find.text('Saisis ton pseudo Chess.com.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'inconnu');
    await tester.tap(find.text('Trouver mes points faibles'));
    await _settle(tester);
    expect(find.textContaining('introuvable sur Chess.com'), findsOneWidget);

    status = 200;
    await tester.tap(find.text('Trouver mes points faibles'));
    await _settle(tester);
    expect(find.text('Aucune partie classique trouvée pour ce pseudo.'), findsOneWidget);
    expect(find.byType(HomeShell), findsNothing);
  });

  testWidgets('import : l\'accueil remplace la bienvenue', (tester) async {
    await pump(tester, chessCom: MockClient((request) async {
      if (request.url.path.endsWith('/archives')) {
        return http.Response('{"archives":["https://api.chess.com/pub/player/moi/games/2026/11"]}', 200);
      }
      return http.Response('[White "Moi"]\n[Black "x"]\n[Result "1-0"]\n[TimeControl "60"]\n\n1. e4 e5 1-0\n', 200);
    }));
    await tester.enterText(find.byType(TextField), 'Moi');
    await tester.tap(find.text('Trouver mes points faibles'));
    await _settle(tester);
    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.text('Prépare ton répertoire'), findsOneWidget);
    expect(find.text('Exemple avec des parties fictives'), findsNothing);
    expect(find.textContaining('Pas encore assez de parties'), findsOneWidget);
  });

  testWidgets('exemple : explorable, sans toucher aux vraies données', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.text('Voir un exemple sans compte'));
    await _settle(tester);
    expect(find.text('Exemple avec des parties fictives'), findsOneWidget);
    expect(find.text('114 parties'), findsOneWidget);
    expect(find.text('98 parties'), findsOneWidget);
    expect(find.byTooltip('Importer'), findsNothing);

    // Le point faible ouvre l'arbre sur la bonne ligne, avec la bonne couleur.
    await tester.tap(find.text('Voir la position'));
    await _settle(tester);
    expect(find.textContaining('Cette ligne : 14 parties'), findsOneWidget);
    expect(container.read(filterProvider).color, Side.black);

    // Un coup de référence de l'exemple reste dans l'exemple.
    unawaited(container.read(repertoireProvider.notifier).setReference(
        Side.white, Chess.initial.play(Move.parse('e2e4')!).play(Move.parse('c7c6')!), 'd4', const ['e4', 'c6']));
    await _settle(tester);
    expect(File('${dir.path}/example/repertoire.json').existsSync(), isTrue);
    expect(File('${dir.path}/repertoire.json').existsSync(), isFalse);

    await tester.tap(find.text('Accueil'));
    await _settle(tester);
    expect(find.text('1 coup à revoir'), findsOneWidget);
    await tester.tap(find.text('Utiliser mes parties'));
    await _settle(tester);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(scheduler.scheduled, isNull);

    // Rouvert, l'exemple repart de zéro.
    await tester.tap(find.text('Voir un exemple sans compte'));
    await _settle(tester);
    expect(find.text('Prépare ton répertoire'), findsOneWidget);
  });

  /// Une vraie partie importée et trois coups de référence.
  Future<ProviderContainer> withRepertoire(WidgetTester tester, {DateTime? now}) async {
    File('${dir.path}/username.txt').writeAsStringSync('Moi');
    Directory('${dir.path}/pgn').createSync();
    File('${dir.path}/pgn/2026-11.pgn').writeAsStringSync(
        '[White "Moi"]\n[Black "x"]\n[Result "1-0"]\n[TimeControl "60"]\n\n1. e4 e5 1-0\n');
    final container = await pump(tester, now: now);
    final e4 = Chess.initial.play(Move.parse('e2e4')!);
    final repertoire = container.read(repertoireProvider.notifier);
    for (final (uci, san, reply) in [('e7e5', 'Nf3', 'e5'), ('c7c5', 'Nf3', 'c5'), ('c7c6', 'd4', 'c6')]) {
      unawaited(repertoire.setReference(Side.white, e4.play(Move.parse(uci)!), san, ['e4', reply]));
      await _settle(tester);
    }
    return container;
  }

  Future<void> answerAll(WidgetTester tester, ProviderContainer container) async {
    final drill = container.read(drillProvider.notifier);
    while (!container.read(drillProvider).finished) {
      final card = container.read(drillProvider).card!;
      unawaited(drill.attempt(card.position.parseSan(card.entry.san)!));
      await tester.pump(const Duration(seconds: 1));
      await _settle(tester);
    }
  }

  testWidgets('rappels : proposés après une séance, programmés si acceptés', (tester) async {
    final container = await withRepertoire(tester, now: DateTime(2026, 12, 22, 21));
    expect(find.text('3 coups à revoir'), findsOneWidget);
    expect(scheduler.scheduled, isNull);

    await tester.tap(find.text('Blancs · 3'));
    await _settle(tester);
    await answerAll(tester, container);
    expect(find.text('Te prévenir quand des coups sont à revoir ?'), findsOneWidget);

    await tester.tap(find.text('Me prévenir'));
    await _settle(tester);
    expect(scheduler.scheduled, hasLength(3));
    expect(scheduler.scheduled!.first.at, DateTime(2026, 12, 24, 18, 30));
    expect(find.text('Te prévenir quand des coups sont à revoir ?'), findsNothing);

    // Désactivés dans les réglages : tout est annulé.
    await tester.tap(find.text('Terminer'));
    await _settle(tester);
    await tester.tap(find.byTooltip('Réglages'));
    await _settle(tester);
    expect(find.text('18 h 30'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await _settle(tester);
    expect(scheduler.scheduled, isEmpty);
    expect(find.text('18 h 30'), findsNothing);
  });

  testWidgets('rappels : refusés une fois, jamais reproposés', (tester) async {
    final container = await withRepertoire(tester);
    await tester.tap(find.text('Blancs · 3'));
    await _settle(tester);
    await answerAll(tester, container);
    await tester.tap(find.text('Non merci'));
    await _settle(tester);
    expect(find.text('Non merci'), findsNothing);
    expect(container.read(remindersProvider).value!.proposed, isTrue);
    expect(scheduler.scheduled, isEmpty);
  });

  testWidgets('rappels : autorisation Android refusée', (tester) async {
    scheduler.granted = false;
    final container = await withRepertoire(tester);
    await tester.tap(find.byTooltip('Réglages'));
    await _settle(tester);
    await tester.tap(find.byType(Switch));
    await _settle(tester);
    expect(find.textContaining('Android bloque les notifications'), findsOneWidget);
    expect(container.read(remindersProvider).value!.enabled, isFalse);
  });

  testWidgets('le retour ramène à l\'accueil', (tester) async {
    await withRepertoire(tester);
    await tester.tap(find.text('Répertoire'));
    await _settle(tester);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text('Tes résultats'), findsOneWidget);
  });
}
