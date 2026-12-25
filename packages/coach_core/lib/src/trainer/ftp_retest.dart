/// Erinnerung, den FTP-Wert regelmäßig neu zu testen (Wunsch vom 15.12.2026). Der FTP sinkt oder steigt mit der Form;
/// veraltet er, stimmen Wattvorgaben, Zonen und der Zone-2-Modus nicht mehr. Die App erinnert anhand des Datums des
/// letzten FTP-Tests (`TestHistory.latest(TestKind.ftp)`) als lokale Mitteilung – ohne Server, also auch mit SideStore.
library;

import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';

abstract final class FtpRetest {
  /// Übliche Abstände für einen neuen FTP-Test.
  static const defaultWeeks = 6;
  static const minWeeks = 3;
  static const maxWeeks = 26;

  /// Auswahl in den Einstellungen.
  static const weekChoices = [4, 6, 8, 12];

  /// Kennung der Mitteilung; beginnt mit dem Präfix, das der `ReminderService` bei jeder Neuplanung aufräumt.
  static const reminderId = 'coach.reminder.ftp-retest';
  static const reminderKind = 'ftpRetest';

  /// Erinnerung an den ersten Test: samstags.
  static const firstWeekday = DateTime.saturday;

  static const hour = 18;
  static const minute = 0;

  static String get title => tr('FTP aktualisieren');

  /// Tag der nächsten Erinnerung, frühestens [today]: letzter Test plus [weeks] Wochen, danach jede Woche am selben
  /// Wochentag. Ohne Test der nächste [firstWeekday]. Der Tag hängt nicht davon ab, wann neu geplant wird – sonst schöbe
  /// jedes Öffnen der App die Erinnerung weiter hinaus.
  static CalendarDay dueDay({CalendarDay? lastTest, required CalendarDay today, int weeks = defaultWeeks}) {
    if (lastTest == null) return today.adding((firstWeekday - 1 - today.weekdayIndex) % 7);
    final due = lastTest.adding(weeks.clamp(minWeeks, maxWeeks) * 7);
    if (due >= today) return due;
    return due.adding((due.daysUntil(today) + 6) ~/ 7 * 7);
  }

  /// Fällig: seit dem letzten Test sind mindestens [weeks] Wochen vergangen (oder es gibt noch keinen).
  static bool isDue({CalendarDay? lastTest, required CalendarDay today, int weeks = defaultWeeks}) {
    if (lastTest == null) return true;
    return lastTest.adding(weeks.clamp(minWeeks, maxWeeks) * 7) <= today;
  }

  static String body({CalendarDay? lastTest, int weeks = defaultWeeks}) => lastTest == null
      ? tr('Mach einen kurzen FTP-Test, damit Watt, Zonen und Zone 2 stimmen. Tippen zum Starten.')
      : tr('Dein FTP-Test ist fällig (etwa alle {0} Wochen). Tippen zum Starten.', [weeks.clamp(minWeeks, maxWeeks)]);
}
