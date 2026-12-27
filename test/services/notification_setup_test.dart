import 'dart:io';

import 'package:aironludi/app/bootstrap.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('iOS: Knöpfe erst mit bekannter Sprache anmelden, nach einem Wechsel neu', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    final titles = <List<String>>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'initialize') return null;
      final categories = ((call.arguments as Map)['notificationCategories'] as List).cast<Map<Object?, Object?>>();
      titles.add([
        for (final category in categories)
          for (final action in (category['actions']! as List).cast<Map<Object?, Object?>>()) '${action['title']}',
      ]);
      return true;
    });
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      L10n.language = AppLanguage.german;
      messenger.setMockMethodCallHandler(channel, null);
    });

    final center = await DeviceNotificationCenter.create(onAnswer: (_) {});
    expect(titles, [isEmpty]);
    L10n.language = AppLanguage.english;
    await center.updateLanguage();
    expect(titles.last, contains(englishCatalog['Diese Woche auslassen']));
    L10n.language = AppLanguage.german;
    await center.updateLanguage();
    expect(titles.last, ['Erledigt', 'Verschieben …', 'Diese Woche auslassen', 'Erledigt']);
  });

  test('Start und Hintergrundabruf melden die Knöpfe in der gewählten Sprache an', () async {
    final folder = Directory.systemTemp.createTempSync('sprache');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    L10n.language = AppLanguage.english;
    final center = FakeNotificationCenter();
    final container = await createAppContainer(notificationCenter: center, background: true);
    addTearDown(() async {
      final database = container.read(databaseProvider);
      container.dispose();
      await database.close();
      L10n.language = AppLanguage.german;
      messenger.setMockMethodCallHandler(paths, null);
      folder.deleteSync(recursive: true);
    });
    expect(center.languages, [AppLanguage.german]);
  });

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
