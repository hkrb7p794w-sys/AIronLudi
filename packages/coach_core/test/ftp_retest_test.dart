import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('FTP-Test-Erinnerung', () {
    final today = CalendarDay(2026, 12, 16);

    test('Fälligkeit nach dem letzten Test', () {
      expect(FtpRetest.isDue(lastTest: today.adding(-42), today: today, weeks: 6), isTrue);
      expect(FtpRetest.isDue(lastTest: today.adding(-41), today: today, weeks: 6), isFalse);
      expect(FtpRetest.isDue(lastTest: null, today: today), isTrue, reason: 'ohne Test immer fällig');
    });

    test('Tag der nächsten Erinnerung', () {
      // Letzter Test vor 2 Wochen, Abstand 6 → in 4 Wochen.
      expect(FtpRetest.dueDay(lastTest: today.adding(-14), today: today, weeks: 6), today.adding(28));
      // Überfällig → morgen.
      expect(FtpRetest.dueDay(lastTest: today.adding(-70), today: today, weeks: 6), today.adding(1));
      // Ohne Test → ab heute plus Abstand (gibt Zeit für einen ersten Test).
      expect(FtpRetest.dueDay(lastTest: null, today: today, weeks: 6), today.adding(42));
    });

    test('Abstand wird begrenzt', () {
      expect(FtpRetest.dueDay(lastTest: today, today: today, weeks: 1), today.adding(FtpRetest.minWeeks * 7));
      expect(FtpRetest.dueDay(lastTest: today, today: today, weeks: 999), today.adding(FtpRetest.maxWeeks * 7));
    });

    test('Text mit und ohne letzten Test', () {
      expect(FtpRetest.body(lastTest: null), contains('FTP-Test'));
      expect(FtpRetest.body(lastTest: today, weeks: 8), contains('8 Wochen'));
    });

    test('ReminderSettings: Standard an, Abstand begrenzt, bleibt erhalten', () {
      final settings = ReminderSettings();
      expect(settings.ftpRetest, isTrue);
      expect(settings.ftpRetestWeeks, FtpRetest.defaultWeeks);
      settings
        ..ftpRetest = false
        ..ftpRetestWeeks = 8;
      final restored = ReminderSettings.fromJson(settings.toJson());
      expect(restored.ftpRetest, isFalse);
      expect(restored.ftpRetestWeeks, 8);
      // Zu kleiner Wert aus älteren Daten wird begrenzt.
      expect(ReminderSettings.fromJson({'ftpRetestWeeks': 1}).ftpRetestWeeks, FtpRetest.minWeeks);
      // Fehlt der Schlüssel (ältere Sicherung), gilt der Standard „an“.
      expect(ReminderSettings.fromJson({'enabled': true}).ftpRetest, isTrue);
    });
  });
}
