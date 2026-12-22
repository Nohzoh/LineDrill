import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/drill.dart';
import '../core/reminders.dart';
import '../core/repertoire.dart';
import '../ui/format.dart';
import 'drill_controller.dart';
import 'providers.dart';

/// Texte d'un rappel : ce qu'il y a à revoir, pourquoi, et combien de temps.
({String title, String body}) reminderText(Reminder reminder) {
  final due = reminder.due;
  final line = reminder.focus.line;
  final where = line.isEmpty ? 'ton premier coup' : 'ta réponse après ${lineLabel(line)}';
  final miss = reminder.focusMissRate ?? 0;
  final focus = miss >= 0.2
      ? 'Surtout $where, que tu oublies dans ${percent(miss)} de tes parties.'
      : 'On commence par $where.';
  final time = 'Environ ${sessionMinutes(due)} min.';
  final last = reminder.isLast ? ' C\'est le dernier rappel, reviens quand tu veux.' : '';
  return (title: due == 1 ? '1 coup à revoir' : '$due coups à revoir', body: '$focus $time$last');
}

/// Programme les notifications du téléphone. Remplacé en test.
abstract class ReminderScheduler {
  /// Demande l'autorisation d'Android ; `false` si elle est refusée.
  Future<bool> requestPermission();

  /// Remplace tous les rappels programmés par [reminders].
  Future<void> replaceAll(List<Reminder> reminders);
}

class LocalReminderScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
        ),
      );

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> requestPermission() async {
    await _init();
    return await _android?.requestNotificationsPermission() ?? false;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    await _init();
    await _plugin.cancelAll();
    for (final (id, reminder) in reminders.indexed) {
      final text = reminderText(reminder);
      await _plugin.zonedSchedule(
        id: id,
        title: text.title,
        body: text.body,
        // L'heure locale est déjà calculée : l'instant UTC suffit.
        scheduledDate: tz.TZDateTime.from(reminder.at, tz.UTC),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'reminders',
            'Rappels d\'entraînement',
            channelDescription: 'Quand des coups de ton répertoire sont à revoir',
            // Importance par défaut : pas de bandeau par-dessus l'écran.
            importance: Importance.defaultImportance,
            styleInformation: BigTextStyleInformation(text.body),
          ),
        ),
        // À quelques minutes près : pas besoin de la permission d'alarme exacte.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}

final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) => LocalReminderScheduler());

/// Réglages des rappels, et leur programmation.
class RemindersNotifier extends AsyncNotifier<ReminderSettings> {
  @override
  Future<ReminderSettings> build() async {
    final json = (await (await ref.watch(repertoireStoreProvider.future)).settings())['reminders'];
    return json is Map ? ReminderSettings.fromJson(json.cast<String, Object?>()) : const ReminderSettings();
  }

  /// Active les rappels ; `false` si Android refuse les notifications.
  Future<bool> enable() async {
    final granted = await ref.read(reminderSchedulerProvider).requestPermission();
    await _save((s) => s.copyWith(enabled: granted, proposed: true));
    return granted;
  }

  Future<void> disable() => _save((s) => s.copyWith(enabled: false, proposed: true));

  /// « Non merci » : ne plus proposer.
  Future<void> dismiss() => _save((s) => s.copyWith(proposed: true));

  Future<void> setPace(ReminderPace pace) => _save((s) => s.copyWith(pace: pace));

  Future<void> setMinuteOfDay(int minute) => _save((s) => s.copyWith(minuteOfDay: minute));

  Future<void> _save(ReminderSettings Function(ReminderSettings) change) async {
    final next = change(state.value ?? await future);
    state = AsyncData(next);
    await (await ref.read(repertoireStoreProvider.future)).updateSetting('reminders', next.toJson());
    await reschedule();
  }

  /// Recalcule les rappels à partir de maintenant. Appelé à l'ouverture de
  /// l'appli, à sa mise en arrière-plan et après chaque changement de réglage.
  Future<void> reschedule() async {
    // L'exemple ne doit jamais envoyer de notification.
    if (ref.read(exampleProvider)) return;
    final settings = state.value ?? await future;
    // Jamais activés : il n'y a rien à programmer ni à annuler.
    if (!settings.enabled && !settings.proposed) return;
    final Repertoire repertoire = ref.read(repertoireProvider).value ?? await ref.read(repertoireProvider.future);
    final DrillDeck deck = ref.read(deckProvider).value ?? await ref.read(deckProvider.future);
    await ref.read(reminderSchedulerProvider).replaceAll(planReminders(
          repertoire,
          deck,
          now: ref.read(clockProvider)(),
          settings: settings,
          missRate: ref.read(missRateProvider),
        ));
  }
}

final remindersProvider = AsyncNotifierProvider<RemindersNotifier, ReminderSettings>(RemindersNotifier.new);
