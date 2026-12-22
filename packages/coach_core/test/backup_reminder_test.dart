import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 22, 12);
  DateTime ago(int days) => now.subtract(Duration(days: days));

  test('noch keine Sicherung: erst nach zwei Wochen', () {
    expect(BackupReminder.check(now: now, since: ago(13)), isNull);
    final reminder = BackupReminder.check(now: now, since: ago(14))!;
    expect(reminder.title(now), 'Noch keine Datensicherung');
  });

  test('täglicher Ordner: nach einer Woche, von Hand: nach 30 Tagen', () {
    expect(BackupReminder.check(now: now, since: ago(99), lastAutomatic: ago(6), automatic: true), isNull);
    final folder = BackupReminder.check(now: now, since: ago(99), lastAutomatic: ago(8), automatic: true)!;
    expect(folder.title(now), 'Letzte Sicherung vor 8 Tagen');
    expect(folder.text, contains('klappt gerade nicht'));
    expect(BackupReminder.check(now: now, since: ago(99), lastManual: ago(29)), isNull);
    expect(BackupReminder.check(now: now, since: ago(99), lastManual: ago(30)), isNotNull);
    // Es zählt die jüngere von beiden.
    expect(
      BackupReminder.check(now: now, since: ago(99), lastAutomatic: ago(20), lastManual: ago(1), automatic: true),
      isNull,
    );
  });

  test('„Später“ gilt zwei Wochen; ein Zeitpunkt in der Zukunft zählt nicht', () {
    expect(BackupReminder.check(now: now, since: ago(99), snoozedAt: ago(13)), isNull);
    expect(BackupReminder.check(now: now, since: ago(99), snoozedAt: ago(14)), isNotNull);
    expect(BackupReminder.check(now: now, since: ago(99), snoozedAt: ago(-3)), isNotNull);
  });
}
