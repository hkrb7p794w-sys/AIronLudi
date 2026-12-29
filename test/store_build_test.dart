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

  group('Widgets', () {
    const swiftPath = 'ios/CoachWidgets/HomeWidgets.swift';
    const kotlinPath = 'android/app/src/main/kotlin/io/github/hkrb7p794w/aironludi/HomeWidgets.kt';
    const manifestPath = 'android/app/src/main/AndroidManifest.xml';
    const resources = 'android/app/src/main/res';
    String private(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');
    String store(String path) => files[path] ?? private(path);

    test('ein Schalter je Plattform, nur im Store an; Kennungen und Kachelschlüssel bleiben gleich', () {
      const switches = {swiftPath: 'static let isStore = ', kotlinPath: 'const val IS_STORE = '};
      switches.forEach((path, declaration) {
        expect(private(path), contains('${declaration}false'));
        expect(private(path), isNot(contains('${declaration}true')));
        expect(store(path), contains('${declaration}true'));
        expect(store(path), isNot(contains('${declaration}false')));
      });
      List<String> all(RegExp pattern, String source) => [for (final match in pattern.allMatches(source)) match[1]!];
      final kinds = RegExp(r'"[\w.]+\.(widget\.\w+)"');
      const storePath = 'ios/CoachWidgets/WidgetStore.swift';
      expect(all(kinds, store(storePath)), all(kinds, private(storePath)));
      expect(all(kinds, private(storePath)), hasLength(13));
      final cases = RegExp(r'enum WidgetTile: [\s\S]*?(case [\s\S]*?)static let');
      expect(all(cases, store(swiftPath)), all(cases, private(swiftPath)));
    });

    test('Energiereserve und Stress sind im Store nirgends Voreinstellung', () {
      final defaults = RegExp(r'default: \.(?:bodyBattery|stress)\) var (\w+)');
      final privateDefaults = defaults.allMatches(private(swiftPath)).map((match) => match[1]);
      expect(privateDefaults, containsAll(['slot3', 'topRight', 'metric', 'tile']));
      final lockStress = RegExp(r'struct LockStressIntent[\s\S]*?\n}\n');
      final swift = store(swiftPath).replaceFirst(lockStress, '');
      expect(defaults.allMatches(swift), isEmpty);
      expect(swift, contains('default: .restingHeartRate) var metric: HealthWidgetMetric'));
      expect(swift, contains('default: .steps) var topRight: WidgetTile'));
      expect(swift, isNot(contains('(.streak, .bodyBattery)')));

      final kotlin = private(kotlinPath);
      expect(kotlin, contains('val defaultTile = if (IS_STORE) "steps" else "bodyBattery"'));
      expect(kotlin, contains('val defaultMetric = if (IS_STORE) "restingHeartRate" else "bodyBattery"'));
      expect(kotlin, isNot(matches(RegExp(r'"(?:slot\d|topRight|metric)"(?: to|,)\s+"bodyBattery"'))));
      expect(kotlin, contains('if (IS_STORE) setOf("bodyBattery", "stress") else emptySet()'));
      expect(kotlin, contains('options.filter { WidgetEdition.offers(it.first) }'));
      expect(kotlin, contains(').filter { WidgetEdition.offers(it.first) },'));
      expect(kotlin, contains('.filter { WidgetEdition.offers(it.optString("metric")) }'));
    });

    test('Fitnessalter und Stress fehlen nur im Store', () {
      for (final widget in ['FitnessAgeWidget', 'LockStressWidget']) {
        expect(private(swiftPath), contains('    $widget()\n'));
        expect(store(swiftPath), isNot(contains('$widget()')));
      }
      expect(private(manifestPath), contains('".FitnessAgeWidget"'));
      expect(store(manifestPath), isNot(contains('FitnessAge')));
      expect(store(manifestPath), isNot(contains('fitness_age')));
      final receiver = RegExp('<receiver ');
      expect(receiver.allMatches(store(manifestPath)).length, receiver.allMatches(private(manifestPath)).length - 1);
      expect(
        '</receiver>'.allMatches(store(manifestPath)).length,
        '</receiver>'.allMatches(private(manifestPath)).length - 1,
      );
    });

    test('Namen und Beschreibungen nennen im Store weder Ringe noch Energiereserve', () {
      final forbidden = RegExp(
        r'\b(?:drei )?ring(?:e|s)?\b|Energiereserve|Energy reserve|Body Battery',
        caseSensitive: false,
      );
      for (final folder in ['values', 'values-en']) {
        final path = '$resources/$folder/widget_strings.xml';
        expect(private(path), matches(forbidden));
        expect(store(path), isNot(matches(forbidden)));
      }
      final shown = RegExp(r'(?:configurationDisplayName|description|IntentDescription)\("([^"]*)"\)|title: "([^"]*)"');
      Iterable<String> texts(String source) => shown.allMatches(source).map((match) => match[1] ?? match[2]!);
      expect(texts(private(swiftPath)).where(forbidden.hasMatch), isNotEmpty);
      expect(texts(store(swiftPath)).where(forbidden.hasMatch), isEmpty);
      expect(store(swiftPath), contains('.configurationDisplayName("Drei Werte")'));
      expect(store('$resources/values/widget_strings.xml'), contains('>Drei Werte</string>'));
      expect(store('$resources/values-en/widget_strings.xml'), contains('>Three values</string>'));
      expect(store('$resources/raw/native_en.json'), isNot(contains('Ringe')));
    });

    test('jeder deutsche Name hat im Store eine englische Fassung und steht nur einmal in der Datei', () {
      final entry = RegExp(r'^"((?:[^"\\]|\\.)*)" = ', multiLine: true);
      final english = [
        for (final match in entry.allMatches(store('ios/CoachWidgets/en.lproj/Localizable.strings'))) match[1]!,
      ];
      expect(english.toSet(), hasLength(english.length));
      expect(english, containsAll(['Drei Werte', 'Wert links', 'Wert rechts', 'Wert 1', 'Wert 2', 'Wert 3']));
      final declared = RegExp(r'(?:configurationDisplayName|description)\("([^"]*)"\)');
      expect(english, containsAll({for (final match in declared.allMatches(store(swiftPath))) match[1]}));
    });

    test('Android stellt jede ausgeblendete Ansicht wieder her, weil Widgets vorhandene Ansichten weiterverwenden', () {
      final kotlin = private(kotlinPath);
      expect(kotlin, contains('setViewVisibility(view, if (ring.isBar) View.GONE else View.VISIBLE)'));
      expect(kotlin, contains('setViewVisibility(view, if (ring.isBar) View.VISIBLE else View.GONE)'));
      expect(kotlin, contains('intArrayOf(images[index], values[index])'));
      expect(kotlin, contains('intArrayOf(bars[index], barValues[index])'));
      final single = kotlin.substring(
        kotlin.indexOf('abstract class SingleRingWidget'),
        kotlin.indexOf('class SleepRingWidget'),
      );
      final hidden = RegExp(r'hideOnMissing\(views: RemoteViews\) = views\.show\(R\.id\.(\w+), null\)');
      expect(hidden.allMatches(kotlin).map((match) => match[1]), ['ring_label']);
      expect(single, contains('views.show(R.id.ring_label, WidgetEdition.label(tile.title))'));
    });

    test('Android zeigt im Store beim Hinzufügen schon die eigene Darstellung', () {
      const layouts = {
        'vitals': 'widget_balance',
        'rings': 'widget_values_three',
        'sleep_ring': 'widget_value_single',
        'recovery_ring': 'widget_value_single',
        'strain_ring': 'widget_value_single',
      };
      layouts.forEach((widget, layout) {
        final path = '$resources/xml/widget_${widget}_info.xml';
        expect(store(path), contains('android:initialLayout="@layout/$layout"'));
        expect(private(path), isNot(contains('@layout/$layout"')));
        final sizes = RegExp(r'autoSizeMaxTextSize="(\d+)sp"\s+android:autoSizeMinTextSize="(\d+)sp"');
        final source = private('$resources/layout/$layout.xml');
        expect(sizes.allMatches(source), hasLength('autoSizeTextType'.allMatches(source).length));
        for (final match in sizes.allMatches(source)) {
          expect(int.parse(match[1]!), greaterThan(int.parse(match[2]!)), reason: 'sonst stürzt Android beim Laden ab');
        }
        expect(private(kotlinPath), contains('if (WidgetEdition.IS_STORE) R.layout.$layout else R.layout.'));
      });
    });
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

  test('nicht gespeicherte Änderungen werden genannt, store.json zählt nicht', () {
    expect(unsavedFiles(''), isEmpty);
    expect(unsavedFiles(' M store/store.json\n'), isEmpty);
    expect(unsavedFiles(' M store/store.json\n M ios/Podfile.lock\nM  pubspec.lock\n'), [
      'ios/Podfile.lock',
      'pubspec.lock',
    ]);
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

  test('die Testfreischaltung ist in store.json immer verboten, auch ausgeschaltet', () {
    for (final value in <Object>['true', 'false', '', true]) {
      expect(
        () => StoreBrand.fromJson({'EDITION': 'store', 'APP_NAME': 'Probe', 'STORE_TEST': value}),
        throwsFormatException,
      );
      expect(missingForUpload({'STORE_TEST': value}), contains('STORE_TEST'));
    }
  });

  test('nur der Testlauf für SideStore schaltet die Testversion ein', () {
    final builds = {
      for (final file in Directory('.github/workflows').listSync().whereType<File>())
        if (file.readAsStringSync().contains('STORE_TEST')) file.uri.pathSegments.last,
    };
    expect(builds, {'ios-build.yml'});
    final workflow = File('.github/workflows/ios-build.yml').readAsStringSync().replaceAll('\r\n', '\n');
    expect(workflow, contains('        default: private\n'));
    expect('STORE_TEST'.allMatches(workflow), hasLength(1));
    expect(
      workflow,
      contains(
        'if [ "\$EDITION" = "store" ]; then\n'
        '            DEFINES+=(--dart-define-from-file=store/store.json --dart-define=STORE_TEST=true)',
      ),
    );
    expect(workflow, contains("if: success() || steps.sidestore.outputs.too_large == 'true'\n"));
    final withoutSso = workflow.indexOf('--without-sso');
    expect(withoutSso, greaterThan(0));
    expect(workflow.indexOf('bash store/prepare.sh'), greaterThan(withoutSso));
  });

  test('Testlauf ohne Apple und Google: keine Berechtigung, kein Link-Schema, sonst alles gleich', () {
    final values = withoutSso({
      'EDITION': 'store',
      'APP_NAME': 'Probe Name',
      'SSO_SERVER': 'https://example.com',
      'SSO_APPLE': 'true',
      'SSO_GOOGLE_SERVER_CLIENT_ID': 'a',
      'SSO_GOOGLE_IOS_CLIENT_ID': '12-ab.apps.googleusercontent.com',
    });
    expect(values, {
      'EDITION': 'store',
      'APP_NAME': 'Probe Name',
      'SSO_SERVER': 'https://example.com',
      'SSO_APPLE': '',
      'SSO_GOOGLE_SERVER_CLIENT_ID': '',
      'SSO_GOOGLE_IOS_CLIENT_ID': '',
    });
    final testFiles = storeFiles(StoreBrand.fromJson(values));
    expect(testFiles['ios/Runner/Runner.entitlements'], isNot(contains('applesignin')));
    expect(testFiles['ios/Runner/Info.plist'], isNot(contains('googleusercontent')));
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
    expect(read.difference(keys), {'ENGLISH', 'STORE_TEST'});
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
