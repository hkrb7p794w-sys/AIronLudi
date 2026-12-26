// Widgets, Live-Aktivitäten, Siri und Systemabfragen auf Englisch: vollständig, und die erzeugten Dateien sind aktuell.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/native_texts.dart';

void main() {
  test('Jeder native Text hat eine englische Fassung', () => expect(missingNativeTexts(), isEmpty));

  test('Kein deutscher Text steht ohne tr(…) im nativen Code', () {
    const internal = {
      // Fahrt: „Pause“ heißt auf Englisch genauso (im Gym ist es „Rest“)
      'Pause',
      'PAUSE',
      'Pause · {0}',
      // Stufe der Tagesampel im Stand der App
      'locker',
      // Protokoll für Entwickler
      'Vordergrunddienst für den Puls nicht möglich',
    };
    expect(untranslatedNativeTexts().difference(internal), isEmpty);
  });

  test('Die erzeugten Dateien passen zum Katalog (sonst: dart run tool/native_texts.dart)', () {
    nativeTextFiles().forEach((path, content) {
      expect(File(path).readAsStringSync().replaceAll('\r\n', '\n'), content, reason: path);
    });
  });

  test('Eingesetzte Ausdrücke werden Platzhalter, verschachtelte Texte zählen mit', () {
    final swift = nativeLiterals(r'Text(tr("Noch {0}", x)); "\(a ? tr("Heute") : f(b)): \(c)" // "nein"', swift: true);
    expect(swift.map((literal) => (literal.template, literal.isCall)), [
      ('Noch {0}', true),
      ('Heute', true),
      ('{0}: {1}', false),
    ]);
    final kotlin = nativeLiterals(r'''val a = '"'; "$days Tage ${it.x("k")}"''', swift: false);
    expect(kotlin.last.template, '{0} Tage {1}');
    expect(kotlin.last.values, ['days', 'it.x("k")']);
  });

  test('Siri-Sätze nennen die App wie iOS es erwartet', () {
    final phrases = nativeTextFiles()['ios/Runner/en.lproj/AppShortcuts.strings']!;
    expect(phrases, contains(r'"${amount} Wasser in ${applicationName} eintragen" = "Log ${amount} of water in'));
    final entries = RegExp('^"(.*)" = "(.*)";\$', multiLine: true).allMatches(phrases);
    expect(entries, isNotEmpty);
    for (final entry in entries) {
      expect(entry[2], contains(r'${applicationName}'), reason: entry[1]);
    }
  });

  test('Sichtbare Texte von iOS und Android nennen keine fremden Marken', () {
    final brands = RegExp('Garmin|WHOOP|Zwift|Strava|Wahoo', caseSensitive: false);
    expect([
      for (final path in [
        'ios/Runner/de.lproj/InfoPlist.strings',
        'ios/Runner/de.lproj/Localizable.strings',
        'ios/Runner/en.lproj/InfoPlist.strings',
        'ios/Runner/en.lproj/Localizable.strings',
        'ios/CoachWidgets/en.lproj/Localizable.strings',
        'android/app/src/main/res/raw/native_en.json',
      ])
        for (final line in File(path).readAsLinesSync())
          if (brands.hasMatch(line)) '$path: $line',
    ], isEmpty);
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final shown = RegExp(
      r'<key>(?:\w*UsageDescription|UTTypeDescription|CFBundleTypeName)</key>\s*<string>([^<]*)</string>',
    );
    expect([
      for (final match in shown.allMatches(plist))
        if (brands.hasMatch(match[1]!)) match[1],
    ], isEmpty);
  });
}
