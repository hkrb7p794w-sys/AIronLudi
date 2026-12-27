// Store-Ausgabe: Der Name steht nur in `store/store.json`, das Werkzeug trägt ihn überall ein.
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/store_build.dart';

void main() {
  const brand = StoreBrand(
    name: 'Probe Name',
    id: 'app.probename.coach',
    appleSignIn: true,
    googleIosClientId: '12-ab.apps.googleusercontent.com',
  );
  final files = storeFiles(brand);

  test('kein alter Name, keine fremde Marke und keine private Kennung bleibt in den nativen Teilen', () {
    final folders = ['ios/Runner', 'ios/Shared', 'ios/CoachWidgets', 'ios/Runner.xcodeproj', 'android/app/src/main'];
    final left = <String>[
      for (final folder in folders)
        for (final file in Directory(folder).listSync(recursive: true).whereType<File>())
          if (RegExp(r'\.(swift|kt|xml|plist|strings|entitlements|pbxproj|json)$').hasMatch(file.path))
            if (file.path.replaceAll(r'\', '/') case final path)
              ...leftovers(path, files[path] ?? file.readAsStringSync()),
    ];
    expect(left, isEmpty);
  });

  test('Schriftzug in Großbuchstaben wird ersetzt und gemeldet, Kleinschreibung bleibt', () {
    const kotlin = 'android/app/src/main/kotlin/io/github/hkrb7p794w/aironludi';
    expect(files['ios/CoachWidgets/HomeWidgets.swift'], contains('"PROBE NAME"'));
    expect(files['$kotlin/HomeWidgets.kt'], contains('"PROBE NAME"'));
    expect(files['$kotlin/HomeWidgets.kt'], contains('package io.github.hkrb7p794w.aironludi'));
    final main = '$kotlin/MainActivity.kt';
    expect(files[main] ?? File(main).readAsStringSync(), contains('"aironludi/widgets"'));
    expect(leftovers('a.kt', 'val a = "AIRONLUDI"\nval b = "AIronLudi"\nval c = "aironludi/alarm"'), hasLength(2));
  });

  test('Name, Kennungen und Anmeldung stehen dort, wo iOS und Android sie lesen', () {
    final plist = files['ios/Runner/Info.plist']!;
    expect(plist, contains('<key>CFBundleDisplayName</key>\n\t<string>Probe Name</string>'));
    expect(plist, contains('<string>app.probename.coach.refresh</string>'));
    expect(plist, contains('<string>com.googleusercontent.apps.12-ab</string>'));
    expect(files['ios/Runner/Runner.entitlements'], contains('com.apple.developer.applesignin'));
    expect(files['ios/Runner/Runner.entitlements'], contains('group.app.probename.coach'));
    expect(files['ios/CoachWidgets/CoachWidgets.entitlements'], contains('group.app.probename.coach'));
    expect(files['ios/Runner.xcodeproj/project.pbxproj'], contains('= app.probename.coach.widgets;'));
    expect(files['android/app/build.gradle.kts'], contains('applicationId = "app.probename.coach"'));
    expect(files['android/app/build.gradle.kts'], contains('namespace = "io.github.hkrb7p794w.aironludi"'));
    expect(files['android/app/src/main/AndroidManifest.xml'], contains('android:label="Probe Name"'));
  });

  test('Kopfbild Schwimmen: eigene Fassung ohne Schriftzug, gleiche Pfade wie in der App', () {
    final store = File('$overlayFolder/assets/hero/swim.jpg');
    final own = File('assets/hero/swim.jpg');
    expect(own.existsSync(), isTrue);
    expect(store.readAsBytesSync(), isNot(own.readAsBytesSync()));
  });

  test('Google Play: keine Berechtigungen, die nur Wecker-Apps zustehen', () {
    final manifest = files['android/app/src/main/AndroidManifest.xml']!;
    expect(manifest, isNot(contains('permission.USE_EXACT_ALARM')));
    expect(manifest, isNot(contains('permission.USE_FULL_SCREEN_INTENT')));
    expect(manifest, contains('android:name="android.permission.SCHEDULE_EXACT_ALARM" />'));
  });

  test('englische Texte: Schlüssel deutsch wie im Code, Übersetzung englisch', () {
    final strings = files['ios/CoachWidgets/en.lproj/Localizable.strings']!;
    expect(strings, contains('"Energiereserve" = "${englishCatalog['Energiereserve']}";'));
    expect(strings, contains('"Bitte Probe Name einmal öffnen." = "Please open Probe Name once.";'));
    final kotlin = jsonDecode(files['android/app/src/main/res/raw/native_en.json']!) as Map;
    expect(kotlin['Energiereserve'], englishCatalog['Energiereserve']);
    expect(files['android/app/src/main/res/values-en/widget_strings.xml'], isNot(contains('Energiereserve')));
  });

  test('store.json: Name fehlt, ist ungültig oder ergibt die Kennung', () {
    StoreBrand read(String name, [String id = '']) =>
        StoreBrand.fromJson({'EDITION': 'store', 'APP_NAME': name, 'APP_ID': id});
    expect(() => read(''), throwsFormatException);
    expect(() => read('A "B"'), throwsFormatException);
    expect(() => read('x' * 31), throwsFormatException);
    expect(() => read('Gut', 'Nur-So'), throwsFormatException);
    expect(read('Über Fit').id, 'app.ueberfit.coach');
    expect(read('Über Fit', 'de.firma.app').id, 'de.firma.app');
  });

  test('Hochladen ist gesperrt, solange Name, Server oder Pflicht-Adressen fehlen', () {
    expect(missingForUpload({}), ['APP_NAME', 'TERMS_URL', 'PRIVACY_URL', 'SSO_SERVER']);
    const complete = {
      'APP_NAME': 'Probe',
      'TERMS_URL': 'https://example.com/terms',
      'PRIVACY_URL': 'https://example.com/privacy',
      'SSO_SERVER': 'https://example.com',
    };
    expect(missingForUpload(complete), isEmpty);
    expect(missingForUpload({...complete, 'PRIVACY_URL': 'http://example.com'}), ['PRIVACY_URL']);
    final workflow = File('.github/workflows/store.yml').readAsStringSync();
    expect('--upload-check'.allMatches(workflow), hasLength(2), reason: 'Android und iOS');
  });

  test('store.json nennt genau die Angaben, die der Code liest', () {
    final keys = (jsonDecode(File(storeFile).readAsStringSync()) as Map).keys.toSet();
    final read = <String>{};
    for (final folder in ['lib', 'packages/coach_core/lib']) {
      for (final file in Directory(folder).listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        read.addAll([
          for (final match in RegExp(r"fromEnvironment\(\s*'(\w+)'").allMatches(file.readAsStringSync())) match[1]!,
        ]);
      }
    }
    expect(read.difference(keys), {'ENGLISH'});
    expect(keys.difference(read), {'APP_ID'});
  });

  test('Store-Texte halten die Grenzen beider Stores ein und nennen keine fremden Marken', () {
    const limits = {'Titel': 30, 'Untertitel': 30, 'Kurzbeschreibung': 80, 'Suchwörter': 100, 'Beschreibung': 4000};
    for (final language in ['de', 'en']) {
      final text = File('store/listing/$language.md').readAsStringSync().replaceAll('\r\n', '\n');
      final parts = text.split('\n## ').skip(1).map((part) => part.split('\n\n'));
      final sections = {for (final part in parts) part.first: part.skip(1).join('\n\n').trim()};
      expect(sections.keys, limits.keys);
      for (final MapEntry(:key, :value) in sections.entries) {
        final filled = value.replaceAll('{Name}', key == 'Beschreibung' ? 'x' * 30 : brand.name);
        expect(filled.length, lessThanOrEqualTo(limits[key]!), reason: '$language: $key');
      }
      expect(
        text,
        isNot(
          matches(RegExp('Garmin|WHOOP|Zwift|Strava|Ironman|IronLudi|IronQuads|Apple|Google', caseSensitive: false)),
        ),
      );
    }
  });

  test('Store-Texte versprechen Widgets nur für den Homescreen', () {
    final german = File('store/listing/de.md').readAsLinesSync();
    final english = File('store/listing/en.md').readAsLinesSync();
    expect(german.where((line) => line.contains('Widgets')), ['• Widgets für den Homescreen']);
    expect(english.where((line) => line.contains('Widgets')), ['• Widgets for your Home Screen']);
  });

  test('jedes Symbol der privaten App hat ein Gegenstück für den Store', () {
    final icons = [
      for (final folder in ['android/app/src/main/res', 'ios/Runner/Assets.xcassets/AppIcon.appiconset'])
        for (final file in Directory(folder).listSync(recursive: true).whereType<File>())
          if (file.path.endsWith('.png')) file.path.replaceAll(r'\', '/'),
      'assets/images/app_icon.png',
    ];
    expect([
      for (final icon in icons)
        if (!File('$overlayFolder/$icon').existsSync()) icon,
    ], isEmpty);
  });
}
