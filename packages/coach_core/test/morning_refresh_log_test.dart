import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const today = CalendarDay(2026, 12, 14);
final now = DateTime.utc(2026, 12, 14, 8);

MorningRefreshLog logOf(Map<int, RefreshOrigin> daysAgo) => daysAgo.entries.fold(
  const MorningRefreshLog(),
  (log, entry) => log.recording(today.adding(-entry.key), entry.value),
);

bool suggests(MorningRefreshLog log, {DateTime? lastShortcut, bool hasSource = true}) =>
    log.suggestsAutomation(today: today, lastShortcut: lastShortcut, now: now, hasSource: hasSource);

void main() {
  group('MorningRefreshLog', () {
    const app = RefreshOrigin.app;

    test('Der erste Eintrag des Tages bleibt, das Protokoll ändert sich nicht am Ort', () {
      const empty = MorningRefreshLog();
      final first = empty.recording(today, RefreshOrigin.background);
      expect(empty.days, isEmpty);
      expect(first.recording(today, app).days, {today: RefreshOrigin.background});
      expect(() => first.days[today] = app, throwsUnsupportedError);
    });

    test('Höchstens 14 Tage, die neuesten bleiben', () {
      final log = logOf({for (var ago = 19; ago >= 0; ago--) ago: app});
      expect(log.days.length, 14);
      expect(log.days.keys.first, today.adding(-13));
      expect(log.days.keys.last, today);
      expect(log.recording(today.adding(-30), app).days.keys, log.days.keys);
    });

    test('JSON hin und zurück', () {
      final log = logOf({2: RefreshOrigin.background, 1: RefreshOrigin.shortcut, 0: app});
      final restored = MorningRefreshLog.fromJson(jsonDecode(jsonEncode(log.toJson())));
      expect(restored.days, log.days);
      expect(log.toJson(), {'2026-12-12': 'background', '2026-12-13': 'shortcut', '2026-12-14': 'app'});
    });

    test('Unlesbares JSON ergibt ein leeres Protokoll', () {
      for (final json in <Object?>[
        null,
        'kaputt',
        3,
        const <Object?>[],
        {'gestern': 'app'},
        {'2026-12-14': 'x'},
      ]) {
        expect(MorningRefreshLog.fromJson(json).days, isEmpty, reason: '$json');
      }
      expect(MorningRefreshLog.fromJson({'2026-12-13': 7, '2026-12-14': 'app'}).days, {today: app});
    });

    test('Hinweis ab drei Öffnungen in den letzten sieben Tagen einschließlich heute', () {
      expect(suggests(logOf({0: app, 3: app, 6: app})), isTrue);
      expect(suggests(logOf({0: app, 3: app})), isFalse);
      expect(suggests(logOf({0: app, 3: app, 7: app})), isFalse);
      expect(suggests(logOf({0: app, 3: app, 4: RefreshOrigin.background, 5: RefreshOrigin.shortcut})), isFalse);
    });

    test('Tage in der Zukunft zählen nicht', () {
      expect(suggests(logOf({0: app, 1: app, -1: app})), isFalse);
    });

    test('Ohne Quelle oder mit Kurzbefehl in den letzten sieben Tagen kein Hinweis', () {
      final log = logOf({0: app, 1: app, 2: app});
      expect(suggests(log, hasSource: false), isFalse);
      expect(suggests(log, lastShortcut: now.subtract(const Duration(hours: 1))), isFalse);
      expect(suggests(log, lastShortcut: now.subtract(const Duration(days: 7))), isFalse);
      expect(suggests(log, lastShortcut: now.subtract(const Duration(days: 7, minutes: 1))), isTrue);
    });
  });
}
