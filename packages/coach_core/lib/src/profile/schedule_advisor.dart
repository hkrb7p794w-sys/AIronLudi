import '../calendar/calendar_day.dart';
import '../coach/recovery_level.dart';
import '../l10n/l10n.dart';
import 'user_profile.dart';
import 'week_schedule.dart';

/// Art der Tagesempfehlung.
enum ScheduleAdviceMode {
  /// Einheit wie geplant.
  asPlanned,

  /// Dieselbe Einheit, aber lockerer.
  lighter,

  /// Heute besser frei, ggf. mit Vorschlag zum Verschieben.
  rest,

  /// Laut Plan frei.
  restDay,

  /// Heute schon trainiert.
  done,
}

/// Empfehlung für heute, abgeleitet aus dem eigenen Wochenplan und der Erholung. Die Regeln entscheiden;
/// formuliert wird mit festen Sätzen, die KI kann sie bei Bedarf umschreiben.
final class ScheduleAdvice {
  const ScheduleAdvice({
    required this.mode,
    required this.headline,
    required this.detail,
    required this.move,
    required this.plannedTitles,
    required this.evidenceIDs,
  });

  final ScheduleAdviceMode mode;
  final String headline;
  final String detail;

  /// Vorgeschlagener Tag, auf den eine Einheit verschoben werden kann.
  final Weekday? move;
  final List<String> plannedTitles;
  final List<String> evidenceIDs;

  @override
  String toString() => 'ScheduleAdvice($mode, $headline)';
}

abstract final class ScheduleAdvisor {
  /// [recovery]: Tagesampel aus Garmin-Werten; `null`, wenn heute noch keine Werte vorliegen. [trainedToday]: Für
  /// heute ist schon eine Aktivität aufgezeichnet. [schedule]: Plan dieser Woche mit Ausnahmen (`PlanAdjustments`);
  /// Standard ist der Wochenplan des Profils.
  static ScheduleAdvice advice({
    required UserProfile profile,
    WeekSchedule? schedule,
    required CalendarDay day,
    required RecoveryLevel? recovery,
    required bool trainedToday,
  }) {
    final plan = schedule ?? profile.schedule;
    final weekday = Weekday.of(day);
    final slots = plan.slots(weekday);
    final titles = [for (final slot in slots) slot.title];
    final joined = titles.join(' + ');
    // Im Satz in Anführungszeichen: „Halte „Lockerer Lauf“ heute ruhig“ statt „Halte Lockerer Lauf heute ruhig“.
    final quoted = titles.map((title) => tr('„{0}“', [title])).join(' + ');
    final demanding = slots.any((slot) => slot.intensity.isDemanding);
    final tomorrow = tomorrowNote(plan.slots(weekday.next), weekday.next);
    const recoveryEvidence = ['recovery.hrv', 'recovery.subjective'];

    if (slots.isEmpty) {
      final base = recovery == RecoveryLevel.pause
          ? tr(
              'Dein Plan sieht heute frei vor – gut, denn deine Erholung ist niedrig. Schlafe ausreichend und bewege '
              'dich nur locker.',
            )
          : tr('Heute ist laut deinem Plan frei. Nutze den Tag zur Erholung; ein Spaziergang ist in Ordnung.');
      return ScheduleAdvice(
        mode: ScheduleAdviceMode.restDay,
        headline: tr('Ruhetag'),
        detail: '$base $tomorrow',
        move: null,
        plannedTitles: const [],
        evidenceIDs: recovery == RecoveryLevel.pause ? recoveryEvidence : const [],
      );
    }

    if (trainedToday) {
      return ScheduleAdvice(
        mode: ScheduleAdviceMode.done,
        headline: tr('Geschafft'),
        detail: tr('Heute hast du trainiert. Jetzt gut essen und erholen. {0}', [tomorrow]),
        move: null,
        plannedTitles: titles,
        evidenceIDs: const [],
      );
    }

    switch (recovery) {
      case RecoveryLevel.pause:
        if (demanding) {
          // Der Plan ist zyklisch: Ein freier Tag in der nächsten Woche liegt für diese Woche in der Vergangenheit.
          final candidate = plan.nextRestDay(weekday, within: 3);
          final target = candidate != null && candidate.rawValue > weekday.rawValue ? candidate : null;
          var detail = tr(
            'Deine Erholung ist niedrig. Mache heute nur einen lockeren Spaziergang und hole '
            '{0} nach, sobald die Erholung wieder passt.',
            [joined],
          );
          if (target != null) {
            detail = tr(
              'Deine Erholung ist niedrig. Verschiebe {0} auf {1}, deinen nächsten freien Tag, '
              'und ruhe dich heute aus.',
              [joined, target.long],
            );
          }
          return ScheduleAdvice(
            mode: ScheduleAdviceMode.rest,
            headline: tr('Heute besser frei'),
            detail: detail,
            move: target,
            plannedTitles: titles,
            evidenceIDs: recoveryEvidence,
          );
        }
        return ScheduleAdvice(
          mode: ScheduleAdviceMode.rest,
          headline: tr('Heute nur ganz locker oder frei'),
          detail: tr('Deine Erholung ist niedrig. Statt {0} reicht heute Bewegung im Alltag oder ein Spaziergang.', [
            joined,
          ]),
          move: null,
          plannedTitles: titles,
          evidenceIDs: recoveryEvidence,
        );
      case RecoveryLevel.locker:
        final detail = demanding
            ? tr(
                'Deine Erholung ist nur mittel. Mache {0} heute lockerer: kürzer, ohne Tempo bzw. mit leichteren '
                'Gewichten, und höre auf deinen Körper.',
                [quoted],
              )
            : tr('Deine Erholung ist nur mittel. Halte {0} heute ruhig und eher kurz.', [quoted]);
        return ScheduleAdvice(
          mode: ScheduleAdviceMode.lighter,
          headline: RecoveryLevel.locker.headline,
          detail: '$detail $tomorrow',
          move: null,
          plannedTitles: titles,
          evidenceIDs: recoveryEvidence,
        );
      case RecoveryLevel.normal:
        return ScheduleAdvice(
          mode: ScheduleAdviceMode.asPlanned,
          headline: joined,
          detail: tr('Deine Erholung passt – ziehe die Einheit wie geplant durch. {0}', [tomorrow]),
          move: null,
          plannedTitles: titles,
          evidenceIDs: const [],
        );
      case null:
        return ScheduleAdvice(
          mode: ScheduleAdviceMode.asPlanned,
          headline: joined,
          detail: tr('Für heute liegen noch keine Erholungswerte vor. Richte dich nach deinem Gefühl. {0}', [tomorrow]),
          move: null,
          plannedTitles: titles,
          evidenceIDs: const [],
        );
    }
  }

  static String tomorrowNote(List<SessionSlot> slots, Weekday weekday) => slots.isEmpty
      ? tr('Morgen ({0}) ist frei.', [weekday.long])
      : tr('Morgen ({0}): {1}.', [weekday.long, slots.map((slot) => slot.title).join(' + ')]);
}
