import 'dart:async';
import 'dart:io';

import 'package:aironludi/app/day_change.dart';
import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/app/user_session.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/preferences.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/data/users/user_storage.dart';
import 'package:aironludi/features/settings/demo_section.dart';
import 'package:aironludi/services/activities/live_activities.dart';
import 'package:aironludi/services/widgets/widget_providers.dart';
import 'package:aironludi/services/widgets/widget_store.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

typedef _Gate = ({Completer<void> completer, List<String> opened});

Future<UserSession> _openSettings(WidgetTester tester, {_Gate? gate}) async {
  final root = Directory.systemTemp.createTempSync('demo');
  addTearDown(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      return;
    }
  });
  final session = (await tester.runAsync(() async {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    final preferences = await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(),
    );
    final store = UserDirectoryStore(root.path);
    final session = UserSession(
      directory: await store.load(),
      store: store,
      folders: (documents: root.path, support: root.path, cache: null),
      secrets: (_) => InMemorySecretStore(),
      waitForFrame: () async {},
      open: (user, session) async {
        if (!user.isLegacy) {
          gate?.opened.add(user.username);
          await gate?.completer.future;
        }
        final location = UserLocation(user);
        final storage = await AppStorage.open(
          executor: NativeDatabase(File(p.join(root.path, '${location.databaseName}.sqlite'))),
          secrets: InMemorySecretStore(),
          location: location,
        );
        return ProviderContainer(
          overrides: [
            preferencesProvider.overrideWithValue(preferences),
            appStorageProvider.overrideWithValue(storage),
            currentUserProvider.overrideWithValue(user),
            userSessionProvider.overrideWithValue(session),
            midnightTimerProvider.overrideWithValue(false),
            widgetHostProvider.overrideWithValue(DirectoryWidgetHost(root)),
            liveActivityHostProvider.overrideWithValue(FakeLiveActivityHost()),
            if (!user.isLegacy) metricsRepositoryProvider.overrideWith((ref) => throw StateError('voll')),
          ],
        );
      },
    );
    await session.start();
    return session;
  }))!;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: session.container,
      child: MaterialApp(
        home: Scaffold(body: ListView(children: const [DemoSection()])),
      ),
    ),
  );
  return session;
}

Future<void> _settle(WidgetTester tester) =>
    tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));

Future<void> _startDemo(WidgetTester tester) async {
  await tester.tap(find.text('Demo ansehen'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Demo öffnen'));
  await _settle(tester);
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('Demo ansehen, Befüllen scheitert: Meldung, nur der bisherige Benutzer, weiter aktiv', (tester) async {
    final session = await _openSettings(tester);
    await _startDemo(tester);
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(session.users, hasLength(1));
    expect(session.user.isLegacy, isTrue);
    expect(find.textContaining('Die Demo ließ sich nicht starten'), findsOneWidget);
  });

  testWidgets('während der Vorbereitung: Ladeanzeige und kein zweiter Start', (tester) async {
    final gate = (completer: (await tester.runAsync(() async => Completer<void>()))!, opened: <String>[]);
    await _openSettings(tester, gate: gate);
    await _startDemo(tester);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Demo ansehen'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertDialog), findsNothing);
    expect(gate.opened, [DemoSection.username]);

    await tester.runAsync(() async => gate.completer.complete());
    for (var round = 0; round < 50 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; round++) {
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
