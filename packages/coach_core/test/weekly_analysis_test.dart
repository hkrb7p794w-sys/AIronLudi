// Wochenanalyse: einmal je Kalenderwoche automatisch (neu in AIronLudi, docs/decisions.md „KI kostenlos“).
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  // Mittwoch, 9. Dezember 2026, 10 Uhr.
  final wednesday = DateTime(2026, 12, 9, 10);

  group('WeeklyAnalysis.isDue', () {
    test('aus: nie', () {
      expect(WeeklyAnalysis.isDue(const WeeklyAnalysisSettings(), now: wednesday), isFalse);
    });

    test('an und noch nie gelaufen: sofort', () {
      expect(WeeklyAnalysis.isDue(const WeeklyAnalysisSettings(enabled: true), now: wednesday), isTrue);
    });

    test('einmal je Kalenderwoche, ab Montag', () {
      final monday = DateTime(2026, 12, 7, 6);
      final ranMonday = WeeklyAnalysisSettings(enabled: true, lastRun: monday);
      expect(WeeklyAnalysis.isDue(ranMonday, now: wednesday), isFalse);
      // Sonntag derselben Woche: noch nicht wieder.
      expect(WeeklyAnalysis.isDue(ranMonday, now: DateTime(2026, 12, 13, 22)), isFalse);
      // Nächster Montag früh: fällig.
      expect(WeeklyAnalysis.isDue(ranMonday, now: DateTime(2026, 12, 14, 0, 5)), isTrue);
      // Lief am Sonntag der Vorwoche: am Montag fällig, auch wenn kaum Zeit vergangen ist.
      final ranSunday = WeeklyAnalysisSettings(enabled: true, lastRun: DateTime(2026, 12, 6, 23));
      expect(WeeklyAnalysis.isDue(ranSunday, now: DateTime(2026, 12, 7, 0, 30)), isTrue);
    });

    test('nach einem Fehlversuch erst nach 6 Stunden erneut', () {
      final failed = WeeklyAnalysisSettings(enabled: true, lastAttempt: wednesday);
      expect(WeeklyAnalysis.isDue(failed, now: wednesday.add(const Duration(hours: 5))), isFalse);
      expect(WeeklyAnalysis.isDue(failed, now: wednesday.add(const Duration(hours: 6))), isTrue);
    });
  });

  group('WeeklyAnalysisSettings', () {
    test('JSON hin und zurück, tolerant', () {
      final settings = WeeklyAnalysisSettings(enabled: true, lastRun: wednesday, lastAttempt: wednesday);
      expect(WeeklyAnalysisSettings.fromJson(jsonDecode(jsonEncode(settings.toJson()))), settings);
      expect(WeeklyAnalysisSettings.fromJson(null), const WeeklyAnalysisSettings());
      expect(WeeklyAnalysisSettings.fromJson({'enabled': 'ja', 'lastRun': 42}), const WeeklyAnalysisSettings());
      expect(const WeeklyAnalysisSettings().toJson(), {'enabled': false});
    });

    test('Mitteilung', () {
      expect(WeeklyAnalysis.notificationBody(1), startsWith('1 neue Empfehlung –'));
      expect(WeeklyAnalysis.notificationBody(3), startsWith('3 neue Empfehlungen –'));
    });
  });
}
