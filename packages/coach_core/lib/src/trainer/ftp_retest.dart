/// Erinnerung, den FTP-Wert regelmäßig neu zu testen (Wunsch vom 15.12.2026). Der FTP sinkt oder steigt mit der Form;
/// veraltet er, stimmen Wattvorgaben, Zonen und der Zone-2-Modus nicht mehr. Die App erinnert anhand des Datums des
/// letzten FTP-Tests (`TestHistory.latest(TestKind.ftp)`) als lokale Mitteilung – ohne Server, also auch mit SideStore.
library;

import '../calendar/calendar_day.dart';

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

  static const hour = 18;
  static const minute = 0;

  static const title = 'FTP aktualisieren';

  /// Tag der nächsten Erinnerung: letzter Test (ohne Test ab [today]) plus [weeks] Wochen, nie in der Vergangenheit –
  /// ein überfälliger Test wird auf morgen gelegt.
  static CalendarDay dueDay({CalendarDay? lastTest, required CalendarDay today, int weeks = defaultWeeks}) {
    final span = weeks.clamp(minWeeks, maxWeeks);
    final due = (lastTest ?? today).adding(span * 7);
    return due > today ? due : today.adding(1);
  }

  /// Fällig: seit dem letzten Test sind mindestens [weeks] Wochen vergangen (oder es gibt noch keinen).
  static bool isDue({CalendarDay? lastTest, required CalendarDay today, int weeks = defaultWeeks}) {
    if (lastTest == null) return true;
    return lastTest.adding(weeks.clamp(minWeeks, maxWeeks) * 7) <= today;
  }

  static String body({CalendarDay? lastTest, int weeks = defaultWeeks}) => lastTest == null
      ? 'Mach einen kurzen FTP-Test, damit Watt, Zonen und Zone 2 stimmen. Tippen zum Starten.'
      : 'Dein FTP-Test ist fällig (etwa alle ${weeks.clamp(minWeeks, maxWeeks)} Wochen). Tippen zum Starten.';
}
