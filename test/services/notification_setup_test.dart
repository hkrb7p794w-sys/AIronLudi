import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android: Wecker und laufende Mitteilungen haben eigene Nummern', () {
    // Gleiche Nummer = dieselbe Mitteilung: Wer „Mahlzeiten“ aktualisiert, würde sonst den klingelnden Wecker löschen.
    final numbers = <int, String>{};
    final folder = Directory('android/app/src/main/kotlin');
    for (final file in folder.listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.kt'))) {
      for (final match in RegExp(r'const val \w*NOTIFICATION_ID = (\d+)').allMatches(file.readAsStringSync())) {
        final number = int.parse(match.group(1)!);
        expect(numbers, isNot(contains(number)), reason: '${file.path} und ${numbers[number]}');
        numbers[number] = file.path;
      }
    }
    expect(numbers.length, greaterThanOrEqualTo(4));
  });

  test('iOS: Mitteilungsaktionen, die die App braucht, öffnen sie', () {
    final source = File('lib/platform/notifications.dart').readAsStringSync();
    for (final action in ['moveAction', 'skipAction']) {
      final start = source.indexOf('NotificationCategories.$action,');
      expect(
        source.substring(start, source.indexOf('\n            ),', start)),
        contains('ActionOption.foreground'),
        reason: action,
      );
    }
  });
}
