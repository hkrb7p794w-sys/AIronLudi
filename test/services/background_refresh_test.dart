import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/services/ai/weekly_analysis_service.dart';
import 'package:aironludi/services/background/background_refresh.dart';
import 'package:aironludi/services/garmin/garmin_client.dart';
import 'package:aironludi/services/health/health_source.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/widgets/widget_providers.dart';
import 'package:aironludi/services/widgets/widget_store.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:workmanager/workmanager.dart';

import '../app_test.dart' show app;

const _longLivedToken = 'eyJhbGciOiJub25lIn0.eyJleHAiOjQxMDI0NDQ4MDB9.c2ln';

const _mealAnalysis = {
  'model': 'test',
  'provider': 'test',
  'output': {
    'titel': 'Käsespätzle',
    'items': [
      {
        'name': 'Käsespätzle',
        'menge_g': 400,
        'naehrwerte_100g': {'kcal': 175, 'protein_g': 8, 'carbs_g': 20, 'fat_g': 7},
      },
    ],
  },
};

HttpResponse _json(Object? value) => HttpResponse(200, utf8.encode(jsonEncode(value)));

final class _FakeWorkmanager implements Workmanager {
  final registered = <String>[];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    registered.add('${invocation.positionalArguments.first}');
    return Future<void>.value();
  }
}

final class _FakeHost extends BackgroundHost {
  _FakeHost(this.container, {this.isIOS = true});

  final ProviderContainer container;

  @override
  final bool isIOS;

  @override
  bool get isAndroid => !isIOS;

  @override
  final _FakeWorkmanager workmanager = _FakeWorkmanager();

  @override
  Future<ProviderContainer> openContainer() async => container;
}

final class _LoggingWidgetHost implements WidgetHost {
  _LoggingWidgetHost(this.folder, this.events);

  final Directory folder;
  final List<String> events;
  bool failing = false;

  @override
  Future<Directory?> container() async => folder;

  @override
  Future<bool> removeQueueEntries(File file, Set<String> ids) async => false;

  @override
  Future<void> reloadWidgets() async {
    if (failing) throw StateError('kaputt');
    events.add('Widgets');
  }
}

final class _LoggingHealth implements HealthSource {
  _LoggingHealth(this.events);

  final List<String> events;
  List<SleepSample> nights = [];
  Object? unavailable;

  @override
  bool wasInterrupted = false;

  @override
  bool get reportsBasalEnergyAsDailyRate => false;

  @override
  Future<bool> get isAvailable async {
    if (unavailable case final error?) throw error;
    return true;
  }

  @override
  Future<void> requestAccess() async {}

  @override
  Future<List<HealthQuantitySample>> quantities(
    HealthQuantity kind, {
    required DateTime from,
    required DateTime to,
  }) async => const [];

  @override
  Future<List<SleepSample>> sleep({required DateTime from, required DateTime to}) async {
    events.add('Health: Tage');
    return nights;
  }

  @override
  Future<List<HealthWorkout>> workouts({required DateTime from, required DateTime to}) async {
    events.add('Health: Aktivitäten');
    return const [];
  }
}

final class _LoggingWeeklyAnalysis extends WeeklyAnalysisService {
  _LoggingWeeklyAnalysis(super._ref, this.events);

  final List<String> events;

  @override
  Future<int?> runIfDue({bool notify = true}) async {
    events.add('Wochenanalyse');
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> events;
  late Directory folder;
  late _LoggingHealth health;
  late _LoggingWidgetHost widgetHost;
  late bool garminFails;
  late CalendarDay today;
  late bool garminNight;
  late bool whoopNight;
  late bool garminActivity;
  late Completer<HttpResponse>? hangingActivities;
  late Completer<void> activitiesReached;

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() {
    events = [];
    folder = Directory.systemTemp.createTempSync('background');
    health = _LoggingHealth(events);
    widgetHost = _LoggingWidgetHost(folder, events);
    garminFails = false;
    today = CalendarDay.today();
    garminNight = false;
    whoopNight = true;
    garminActivity = false;
    hangingActivities = null;
    activitiesReached = Completer<void>();
  });

  tearDown(() => folder.deleteSync(recursive: true));

  void log(String event) {
    if (events.lastOrNull != event) events.add(event);
  }

  FutureOr<HttpResponse> garmin(HttpRequest request) {
    final path = request.url.path;
    if (garminFails) return HttpResponse(500, const []);
    if (path.endsWith('/token')) return HttpResponse(200, utf8.encode(_longLivedToken));
    if (path.contains('/activities/search')) {
      log('Garmin: Aktivitäten');
      if (!activitiesReached.isCompleted) activitiesReached.complete();
      return hangingActivities?.future ??
          _json([
            if (garminActivity)
              {
                'activityId': 7,
                'startTimeLocal': '${today.iso} 07:00:00',
                'activityType': {'typeKey': 'running'},
                'duration': 1800,
                'distance': 5000,
              },
          ]);
    }
    if (RegExp('userprofile|heartRateZones|activity|download').hasMatch(path)) return _json(const <Object>[]);
    log('Garmin: Tage');
    return garminNight && path.toLowerCase().contains('sleep')
        ? _json([
            {'calendarDate': today.iso, 'sleepTimeSeconds': 25200},
          ])
        : _json(const <Object>[]);
  }

  HttpResponse whoop(HttpRequest request) {
    final path = request.url.path;
    if (path.contains('/user/')) return HttpResponse(404, const []);
    log(path.endsWith('/workout') ? 'WHOOP: Aktivitäten' : 'WHOOP: Tage');
    if (!path.endsWith('/sleep') || !whoopNight) return _json({'records': const <Object>[]});
    return _json({
      'records': [
        {
          'id': 's1',
          'cycle_id': 1,
          'user_id': 7,
          'start': '${today.adding(-1).iso}T22:00:00.000Z',
          'end': '${today.iso}T06:00:00.000Z',
          'timezone_offset': '+00:00',
          'nap': false,
          'score_state': 'SCORED',
          'score': {
            'stage_summary': {
              'total_in_bed_time_milli': 28800000,
              'total_awake_time_milli': 3600000,
              'total_light_sleep_time_milli': 14400000,
              'total_slow_wave_sleep_time_milli': 5400000,
              'total_rem_sleep_time_milli': 5400000,
            },
          },
        },
      ],
    });
  }

  Future<_FakeHost> open({
    bool onboarded = true,
    bool demo = false,
    bool withGarmin = true,
    bool withWhoop = false,
    bool withHealth = false,
    bool withPhoto = false,
    bool photoFails = false,
    bool isIOS = true,
  }) async {
    final secrets = Secrets.memory({if (withGarmin) SecretKey.garminAPIKey: 'k'});
    final scope = await app(
      onboarded: onboarded,
      overrides: [
        garminClientProvider.overrideWithValue(GarminClient(secrets: secrets, transport: FakeHttpTransport(garmin))),
        whoopTransportProvider.overrideWithValue(FakeHttpTransport(whoop)),
        healthSourceProvider.overrideWithValue(health),
        workerTransportProvider.overrideWithValue(
          FakeHttpTransport((_) {
            events.add('Foto');
            return photoFails ? HttpResponse(503, utf8.encode('{"error": "overloaded"}')) : _json(_mealAnalysis);
          }),
        ),
        widgetHostProvider.overrideWithValue(widgetHost),
        weeklyAnalysisProvider.overrideWith((ref) => _LoggingWeeklyAnalysis(ref, events)),
      ],
    ) as UncontrolledProviderScope;
    final container = scope.container;
    final settings = container.read(settingsStoreProvider);
    if (demo) await settings.setBool(SettingsKeys.demo, true);
    if (withHealth) await settings.setBool(SettingsKeys.healthImportEnabled, true);
    if (withWhoop) {
      await container
          .read(secretsProvider)
          .set(
            SecretKey.whoopToken,
            jsonEncode(
              WhoopToken(
                accessToken: 'a1',
                refreshToken: 'r1',
                expiresAt: DateTime.now().add(const Duration(hours: 1)),
              ).toJson(),
            ),
          );
    }
    if (withPhoto) {
      await settings.setString(SettingsKeys.workerURL, 'https://coach-ai.example.workers.dev');
      await container.read(secretsProvider).set(SecretKey.aiAppToken, 'tok');
      container.read(pendingAnalysisStoreProvider).create(text: 'Käsespätzle', autoLog: true);
    }
    return _FakeHost(container, isIOS: isIOS);
  }

  Future<WidgetSnapshot?> snapshot() => WidgetStore(DirectoryWidgetHost(folder)).loadSnapshot();

  Future<void> expectNightWhileActivitiesHang(_FakeHost host) async {
    final hanging = hangingActivities = Completer<HttpResponse>();
    final run = BackgroundRefresh.run(RefreshTrigger.schedule, host);
    await activitiesReached.future;
    expect((await snapshot())?.vitals?.sleep?.value, '7,0 h');
    hanging.completeError(const HttpTransportException('abgebrochen'));
    expect(await run, isTrue);
  }

  group('Abbruch bei den Aktivitäten: die Nacht steht schon in den Widgets', () {
    test('von Garmin', () async {
      garminNight = true;
      await expectNightWhileActivitiesHang(await open());
    });

    test('von WHOOP neben Garmin', () async {
      await expectNightWhileActivitiesHang(await open(withWhoop: true));
    });

    test('von Apple Health neben Garmin', () async {
      final wake = today.referenceDate;
      final end = DateTime(wake.year, wake.month, wake.day, 6);
      health.nights = [
        SleepSample(start: end.subtract(const Duration(hours: 7)), end: end, stage: SleepStage.core, source: 'watch'),
      ];
      await expectNightWhileActivitiesHang(await open(withHealth: true));
    });
  });

  test('Reihenfolge: Tageswerte aller Quellen, Aktivitäten, Widgets, Fotos, Widgets, Wochenanalyse', () async {
    garminActivity = true;
    final host = await open(withWhoop: true, withHealth: true, withPhoto: true);
    expect(await BackgroundRefresh.run(RefreshTrigger.schedule, host), isTrue);
    expect(events, [
      'Garmin: Tage',
      'Widgets',
      'WHOOP: Tage',
      'Widgets',
      'Health: Tage',
      'Garmin: Aktivitäten',
      'WHOOP: Aktivitäten',
      'Health: Aktivitäten',
      'Widgets',
      'Foto',
      'Widgets',
      'Wochenanalyse',
    ]);
    expect((await snapshot())?.nutrition?.kcal, 700);
    expect(host.workmanager.registered, [BackgroundRefresh.task]);
  });

  group('Neuladen der Widgets', () {
    int reloads() => events.where((event) => event == 'Widgets').length;

    Future<_FakeHost> openWithStoredSnapshot({bool allSources = false}) async {
      final host = await open(withWhoop: allSources, withHealth: allSources);
      final publisher = host.container.read(widgetPublisherProvider);
      await publisher.publish(now: DateTime.now().subtract(const Duration(seconds: 1)));
      events.clear();
      return host;
    }

    test('nichts Neues: einmal am Ende', () async {
      final host = await openWithStoredSnapshot();
      await BackgroundRefresh.run(RefreshTrigger.schedule, host);
      expect(reloads(), 1);
      expect(events.indexOf('Widgets'), greaterThan(events.indexOf('Garmin: Aktivitäten')));
    });

    test('Nacht von einer Quelle, danach nichts: einmal vor den Aktivitäten', () async {
      garminNight = true;
      final host = await openWithStoredSnapshot();
      await BackgroundRefresh.run(RefreshTrigger.schedule, host);
      expect(reloads(), 1);
      expect(events.indexOf('Widgets'), lessThan(events.indexOf('Garmin: Aktivitäten')));
    });

    test('Nacht von Garmin, danach neue Aktivitäten: zweimal', () async {
      garminNight = true;
      garminActivity = true;
      final host = await openWithStoredSnapshot();
      await BackgroundRefresh.run(RefreshTrigger.schedule, host);
      expect(reloads(), 2);
      expect(events.indexOf('Widgets'), lessThan(events.indexOf('Garmin: Aktivitäten')));
      expect((await snapshot())?.streak?.activeToday, isTrue);
    });

    test('drei Quellen ohne Änderung: einmal am Ende', () async {
      whoopNight = false;
      final host = await openWithStoredSnapshot(allSources: true);
      await BackgroundRefresh.run(RefreshTrigger.schedule, host);
      expect(reloads(), 1);
      expect(events.indexOf('Widgets'), greaterThan(events.indexOf('Health: Aktivitäten')));
    });

    test('geöffnete App: jede Versorgung lädt neu, auch ohne Änderung', () async {
      final host = await openWithStoredSnapshot();
      final publisher = host.container.read(widgetPublisherProvider);
      await publisher.publish();
      await publisher.publish();
      expect(reloads(), 2);
    });
  });

  test('geöffnete App: hängende Garmin-Aktivitäten sperren WHOOP und Health nicht', () async {
    final hanging = hangingActivities = Completer<HttpResponse>();
    final host = await open(withWhoop: true, withHealth: true);
    final container = host.container;
    final model = container.read(appModelProvider);
    await model.start();
    final sync = model.syncNow();
    await activitiesReached.future;
    expect(container.read(healthImportServiceProvider).isImporting, isFalse);
    expect(container.read(whoopServiceProvider).isSyncing, isFalse);
    hanging.complete(_json(const <Object>[]));
    await sync;
    expect(events, [
      'Garmin: Tage',
      'Garmin: Aktivitäten',
      'WHOOP: Tage',
      'WHOOP: Aktivitäten',
      'Health: Tage',
      'Health: Aktivitäten',
    ]);
    await container.read(databaseProvider).close();
    container.dispose();
  });

  test('Datenbankfehler im Garmin-Abschluss: WHOOP und Health laufen weiter und bleiben nicht hängen', () async {
    final hanging = hangingActivities = Completer<HttpResponse>();
    final host = await open(withWhoop: true, withHealth: true);
    final whoopService = host.container.read(whoopServiceProvider);
    final healthService = host.container.read(healthImportServiceProvider);
    final run = BackgroundRefresh.run(RefreshTrigger.shortcut, host);
    await activitiesReached.future;
    await host.container
        .read(databaseProvider)
        .customStatement(
          'CREATE TRIGGER voll BEFORE INSERT ON setting_records '
          "WHEN NEW.key = '${SettingsKeys.sourcesSyncStates}' BEGIN SELECT RAISE(ABORT, 'voll'); END",
        );
    hanging.complete(_json(const <Object>[]));
    expect(await run, isFalse);
    expect(events, containsAllInOrder(['Garmin: Aktivitäten', 'WHOOP: Aktivitäten', 'Health: Aktivitäten']));
    expect(whoopService.isSyncing, isFalse);
    expect(healthService.isImporting, isFalse);
  });

  test('Fehler beim Versorgen der Widgets bricht die Aktivitäten nicht ab', () async {
    widgetHost.failing = true;
    final host = await open(withWhoop: true, withHealth: true);
    await BackgroundRefresh.run(RefreshTrigger.schedule, host);
    expect(events, containsAllInOrder(['Garmin: Aktivitäten', 'WHOOP: Aktivitäten', 'Health: Aktivitäten']));
  });

  test('scheitern die Tageswerte von Garmin, laufen WHOOP und Health weiter', () async {
    garminFails = true;
    final host = await open(withWhoop: true, withHealth: true);
    final model = host.container.read(appModelProvider);
    await BackgroundRefresh.run(RefreshTrigger.schedule, host);
    expect(model.syncErrors.keys, [DataProvider.garmin]);
    expect(events, [
      'WHOOP: Tage',
      'Widgets',
      'Health: Tage',
      'WHOOP: Aktivitäten',
      'Health: Aktivitäten',
      'Wochenanalyse',
    ]);
  });

  test('geöffnete App: scheitern die Tageswerte von Garmin, laufen WHOOP und Health weiter', () async {
    garminFails = true;
    final host = await open(withWhoop: true, withHealth: true);
    final model = host.container.read(appModelProvider);
    await model.start();
    await model.syncNow();
    expect(model.syncErrors.keys, [DataProvider.garmin]);
    expect(events, ['WHOOP: Tage', 'WHOOP: Aktivitäten', 'Health: Tage', 'Health: Aktivitäten']);
    await host.container.read(databaseProvider).close();
    host.container.dispose();
  });

  test('während der Garmin-Aktivitäten getrennte Quellen liefern keine Aktivitäten mehr', () async {
    final hanging = hangingActivities = Completer<HttpResponse>();
    final host = await open(withWhoop: true, withHealth: true);
    final run = BackgroundRefresh.run(RefreshTrigger.schedule, host);
    await activitiesReached.future;
    final model = host.container.read(appModelProvider);
    await host.container.read(whoopServiceProvider).disconnect();
    host.container.read(healthImportServiceProvider).isEnabled = false;
    hanging.complete(_json(const <Object>[]));
    expect(await run, isTrue);
    expect(model.syncErrors, isEmpty);
    expect(events, contains('Garmin: Aktivitäten'));
    expect(events, isNot(contains('WHOOP: Aktivitäten')));
    expect(events, isNot(contains('Health: Aktivitäten')));
  });

  test('nur Health verbunden: Widgets auch dort vor den Aktivitäten', () async {
    final host = await open(withGarmin: false, withHealth: true);
    await BackgroundRefresh.run(RefreshTrigger.schedule, host);
    expect(events, ['Health: Tage', 'Widgets', 'Health: Aktivitäten', 'Wochenanalyse']);
  });

  test('ohne eingetragenes Foto keine zweite Versorgung der Widgets', () async {
    final host = await open(withGarmin: false, withPhoto: true, photoFails: true);
    await BackgroundRefresh.run(RefreshTrigger.schedule, host);
    expect(events, ['Widgets', 'Foto', 'Wochenanalyse']);
  });

  test('Abruf scheitert: Widgets und Fotos trotzdem, Garmin-Aktivitäten ebenso', () async {
    health.unavailable = StateError('kaputt');
    garminActivity = true;
    final host = await open(withHealth: true, withPhoto: true);
    expect(await BackgroundRefresh.run(RefreshTrigger.schedule, host), isTrue);
    expect(events, ['Garmin: Tage', 'Widgets', 'Garmin: Aktivitäten', 'Widgets', 'Foto', 'Widgets', 'Wochenanalyse']);
  });

  test('Kurzbefehl: weder Fotos noch Wochenanalyse', () async {
    final host = await open(withPhoto: true);
    expect(await BackgroundRefresh.run(RefreshTrigger.shortcut, host), isTrue);
    expect(events, ['Garmin: Tage', 'Widgets', 'Garmin: Aktivitäten']);
  });

  test('Kurzbefehl meldet einen gescheiterten Abruf und versorgt die Widgets trotzdem', () async {
    health.unavailable = StateError('kaputt');
    final host = await open(withGarmin: false, withHealth: true);
    expect(await BackgroundRefresh.run(RefreshTrigger.shortcut, host), isFalse);
    expect(events, ['Widgets']);
  });

  test('Foto-Lauf: eingetragenes Foto steht danach in den Widgets', () async {
    final host = await open(withPhoto: true);
    expect(await BackgroundRefresh.runMeals(host: host), isTrue);
    expect(events, ['Foto', 'Widgets']);
    expect((await snapshot())?.nutrition?.kcal, 700);
  });

  test('Foto-Lauf ohne Eintrag: Widgets bleiben, iOS plant neu, Android versucht es erneut', () async {
    final ios = await open(withPhoto: true, photoFails: true);
    expect(await BackgroundRefresh.runMeals(host: ios), isTrue);
    expect(ios.workmanager.registered, [BackgroundRefresh.mealsTask]);
    final android = await open(withPhoto: true, photoFails: true, isIOS: false);
    expect(await BackgroundRefresh.runMeals(host: android), isFalse);
    expect(android.workmanager.registered, isEmpty);
    expect(events, ['Foto', 'Foto']);
  });

  test('Demo und nicht eingerichtete App rufen nichts ab', () async {
    for (final host in [
      await open(demo: true, withWhoop: true, withHealth: true, withPhoto: true),
      await open(onboarded: false, withWhoop: true, withHealth: true, withPhoto: true),
    ]) {
      expect(await BackgroundRefresh.run(RefreshTrigger.schedule, host), isTrue);
      expect(host.workmanager.registered, isEmpty);
    }
    expect(events, isEmpty);
  });
}
