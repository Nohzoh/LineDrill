import 'dart:math' as math;

import 'drill.dart';
import 'repertoire.dart';

/// Quand rappeler l'utilisateur : jours d'absence avant le premier rappel,
/// puis entre un rappel ignoré et le suivant. Après le dernier, plus rien.
///
/// Le compte repart de zéro chaque fois que l'appli est ouverte : quelqu'un
/// qui s'entraîne régulièrement ne reçoit donc aucun rappel.
enum ReminderPace {
  regular('Après 2 jours', [2, 4, 7]),
  light('Après 1 semaine', [7, 7, 14]);

  const ReminderPace(this.label, this.gaps);

  final String label;
  final List<int> gaps;
}

/// Nombre de coups à revoir en dessous duquel un rappel ne vaut pas la peine.
const reminderMinDue = 3;

/// Au-delà, on ne programme plus rien : le répertoire est à jour.
const _horizonDays = 60;

/// Réglages des rappels. Désactivés tant que l'utilisateur ne les demande pas.
class ReminderSettings {
  const ReminderSettings({
    this.enabled = false,
    this.pace = ReminderPace.regular,
    this.minuteOfDay = 18 * 60 + 30,
    this.proposed = false,
  });

  final bool enabled;
  final ReminderPace pace;

  /// Heure locale du rappel, en minutes depuis minuit.
  final int minuteOfDay;

  /// Les rappels ont déjà été proposés : on ne repose pas la question.
  final bool proposed;

  ReminderSettings copyWith({bool? enabled, ReminderPace? pace, int? minuteOfDay, bool? proposed}) =>
      ReminderSettings(
        enabled: enabled ?? this.enabled,
        pace: pace ?? this.pace,
        minuteOfDay: minuteOfDay ?? this.minuteOfDay,
        proposed: proposed ?? this.proposed,
      );

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'pace': pace.name,
        'minuteOfDay': minuteOfDay,
        'proposed': proposed,
      };

  factory ReminderSettings.fromJson(Map<String, Object?> json) {
    const defaults = ReminderSettings();
    final minute = json['minuteOfDay'];
    return ReminderSettings(
      enabled: json['enabled'] == true,
      pace: ReminderPace.values.asNameMap()[json['pace']] ?? defaults.pace,
      minuteOfDay: minute is int && minute >= 0 && minute < 24 * 60 ? minute : defaults.minuteOfDay,
      proposed: json['proposed'] == true,
    );
  }
}

/// Un rappel à afficher à [at] (heure locale).
class Reminder {
  const Reminder({
    required this.at,
    required this.due,
    required this.focus,
    required this.focusMissRate,
    required this.isLast,
  });

  final DateTime at;

  /// Nombre de coups à revoir à ce moment-là.
  final int due;

  /// Le coup à revoir le plus utile : celui qui manque le plus souvent en partie.
  final RepertoireEntry focus;

  /// Part des parties où [focus] n'a pas été joué, si elle est connue.
  final double? focusMissRate;

  /// Dernier rappel avant le silence.
  final bool isLast;
}

/// Rappels à programmer si l'utilisateur ne revient pas après [now].
///
/// Rien n'est tiré d'un serveur : les dates de révision sont déjà connues,
/// on sait donc aujourd'hui combien de coups seront à revoir dans deux jours.
/// Un rappel attend qu'il y ait au moins [reminderMinDue] coups à revoir.
List<Reminder> planReminders(
  Repertoire repertoire,
  DrillDeck deck, {
  required DateTime now,
  required ReminderSettings settings,
  Map<String, double> missRate = const {},
}) {
  final entries = repertoire.entries.toList();
  if (!settings.enabled || entries.isEmpty) return const [];
  final minDue = math.min(reminderMinDue, entries.length);
  final gaps = settings.pace.gaps;

  // `DateTime(année, mois, jour + n)` reste à la bonne heure locale au
  // changement d'heure, contrairement à une addition de durées.
  DateTime at(int day) =>
      DateTime(now.year, now.month, now.day + day, settings.minuteOfDay ~/ 60, settings.minuteOfDay % 60);
  List<RepertoireEntry> dueAt(DateTime t) => [
        for (final e in entries)
          if (!deck.cardFor(e.id, now).due.isAfter(t.toUtc())) e,
      ];

  final reminders = <Reminder>[];
  var day = 0;
  for (var i = 0; i < gaps.length; i++) {
    day += gaps[i];
    var due = dueAt(at(day));
    while (due.length < minDue && day < _horizonDays) {
      due = dueAt(at(++day));
    }
    if (due.length < minDue) break;
    final focus = due.reduce((a, b) {
      final byMiss = (missRate[b.id] ?? 0).compareTo(missRate[a.id] ?? 0);
      if (byMiss != 0) return byMiss > 0 ? b : a;
      return b.line.length < a.line.length ? b : a;
    });
    reminders.add(Reminder(
      at: at(day),
      due: due.length,
      focus: focus,
      focusMissRate: missRate[focus.id],
      isLast: i == gaps.length - 1,
    ));
  }
  return reminders;
}

/// Durée approximative d'une séance de [cards] coups, en minutes.
int sessionMinutes(int cards) => math.max(1, (math.min(cards, 20) * 8 / 60).ceil());
