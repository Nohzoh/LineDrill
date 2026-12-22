import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:linedrill/app/reminders.dart';
import 'package:linedrill/core/drill.dart';
import 'package:linedrill/core/reminders.dart';
import 'package:linedrill/core/repertoire.dart';

RepertoireEntry _e(String line, String san, {Side color = Side.white}) => RepertoireEntry(
      color: color,
      positionKey: 'pos:$line',
      san: san,
      line: line.isEmpty ? const [] : line.split(' '),
    );

/// Révisée avec succès plusieurs fois, la prochaine révision tombant dans [days] jours.
DrillDeck _learn(DrillDeck deck, RepertoireEntry entry, DateTime now, int days) {
  DrillDeck run(DateTime start) {
    var d = deck;
    var t = start;
    for (var i = 0; i < 5; i++) {
      d = d.rate(entry.id, fsrs.Rating.good, t);
      t = d.cardFor(entry.id, now).due;
    }
    return d;
  }

  // Les intervalles ne dépendent pas de la date de départ : on la décale.
  final offset = run(now).cardFor(entry.id, now).due.difference(now.toUtc());
  return run(now.add(Duration(days: days)).subtract(offset));
}

void main() {
  final now = DateTime(2026, 12, 22, 21);
  const on = ReminderSettings(enabled: true);
  final entries = [_e('e4 c6', 'd4'), _e('e4 e5', 'Nf3'), _e('e4 c5', 'Nf3'), _e('e4 d5', 'exd5')];

  test('désactivés par défaut, et rien sans répertoire', () {
    final rep = Repertoire(entries);
    expect(const ReminderSettings().enabled, isFalse);
    expect(planReminders(rep, DrillDeck(), now: now, settings: const ReminderSettings()), isEmpty);
    expect(planReminders(Repertoire(), DrillDeck(), now: now, settings: on), isEmpty);
  });

  test('trois rappels de plus en plus espacés, puis le silence', () {
    final plan = planReminders(Repertoire(entries), DrillDeck(), now: now, settings: on);
    expect(plan.map((r) => r.at), [
      DateTime(2026, 12, 24, 18, 30),
      DateTime(2026, 12, 28, 18, 30),
      DateTime(2027, 1, 4, 18, 30),
    ]);
    expect(plan.map((r) => r.isLast), [false, false, true]);
  });

  test('rythme léger et heure choisie', () {
    final plan = planReminders(
      Repertoire(entries),
      DrillDeck(),
      now: now,
      settings: on.copyWith(pace: ReminderPace.light, minuteOfDay: 8 * 60),
    );
    expect(plan.first.at, DateTime(2026, 12, 29, 8));
  });

  test('garde l\'heure locale au changement d\'heure', () {
    // Passage à l'heure d'été en Europe dans la nuit du 27 au 28 mars 2027.
    final plan = planReminders(Repertoire(entries), DrillDeck(), now: DateTime(2027, 3, 26, 20), settings: on);
    expect(plan.first.at.hour, 18);
    expect(plan.first.at.minute, 30);
  });

  test('attend qu\'il y ait assez de coups à revoir', () {
    var deck = DrillDeck();
    for (final e in entries.take(2)) {
      deck = _learn(deck, e, now, 10);
    }
    // Deux coups à revoir seulement dans deux jours : pas de rappel ce jour-là.
    final plan = planReminders(Repertoire(entries), deck, now: now, settings: on);
    expect(plan.first.at, DateTime(2027, 1, 2, 18, 30));
    expect(plan.first.due, 4);
  });

  test('rien si tout est acquis pour longtemps', () {
    var deck = DrillDeck();
    for (final e in entries) {
      deck = _learn(deck, e, now, 90);
      expect(deck.isMastered(e.id), isTrue);
    }
    expect(planReminders(Repertoire(entries), deck, now: now, settings: on), isEmpty);
    expect(DrillDeck().isMastered(entries.first.id), isFalse);
  });

  test('un tout petit répertoire a droit à ses rappels', () {
    final plan = planReminders(Repertoire([entries.first]), DrillDeck(), now: now, settings: on);
    expect(plan, hasLength(3));
    expect(reminderText(plan.first).title, '1 coup à revoir');
  });

  test('le texte met en avant le coup le plus souvent oublié', () {
    final plan = planReminders(
      Repertoire(entries),
      DrillDeck(),
      now: now,
      settings: on,
      missRate: {entries[0].id: 0.4, entries[1].id: 0.1},
    );
    final text = reminderText(plan.first);
    expect(text.title, '4 coups à revoir');
    expect(text.body, 'Surtout ta réponse après 1. e4 c6, que tu oublies dans 40 % de tes parties. Environ 1 min.');
    // La réponse ne doit pas être donnée.
    expect(text.body, isNot(contains('d4')));
    expect(reminderText(plan.last).body, contains('dernier rappel'));

    final plain = planReminders(Repertoire(entries), DrillDeck(), now: now, settings: on);
    expect(reminderText(plain.first).body, startsWith('On commence par ta réponse après 1. e4'));
  });

  test('réglages : aller-retour JSON, valeurs invalides ignorées', () {
    final s = on.copyWith(pace: ReminderPace.light, minuteOfDay: 615, proposed: true);
    final back = ReminderSettings.fromJson(s.toJson());
    expect((back.enabled, back.pace, back.minuteOfDay, back.proposed), (true, ReminderPace.light, 615, true));
    final bad = ReminderSettings.fromJson({'pace': 'x', 'minuteOfDay': 5000});
    expect((bad.enabled, bad.pace, bad.minuteOfDay), (false, ReminderPace.regular, 18 * 60 + 30));
  });
}
