// Homescreen-Widgets: Wasser aus dem Widget übernehmen, Stand im Format der Swift-App schreiben, ohne Ordner nichts.
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/data/repositories/meal_repository.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/services/widgets/widget_publisher.dart';
import 'package:aironludi/services/widgets/widget_store.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;

void main() {
  late CoachDatabase db;
  late SettingsStore store;
  late Directory folder;
  final now = DateTime(2026, 11, 16, 12);
  final today = CalendarDay.fromDate(now);

  setUpAll(() => initializeDateFormatting('de_DE'));

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
    folder = Directory.systemTemp.createTempSync('widgets');
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  WidgetPublisher publisher(WidgetHost host, {bool onboarded = true}) {
    final settings = CoachSettings(store, clock: () => now);
    settings.profile = settings.profile.copy()
      ..onboardingDone = onboarded
      ..mode = ProfileMode.personal
      ..sports = [TrainingSport.run, TrainingSport.strength];
    return WidgetPublisher(
      store: WidgetStore(host),
      settings: settings,
      settingsStore: store,
      metrics: MetricsRepository(db),
      activities: ActivityRepository(db),
      gymSessions: GymRepository(db),
      meals: MealRepository(db),
      gym: GymController(store: store, clock: () => now),
      garminProfile: () => null,
      schedule: null,
    );
  }

  test('Wasser aus dem Widget: heutige und gestrige Einträge übernommen, verfallene entfernt', () async {
    final queue = WidgetActionQueue()
      ..addWater(250, at: now.subtract(const Duration(hours: 1)))
      ..addWater(500, at: now.subtract(const Duration(days: 1)))
      ..addWater(300, at: now.subtract(const Duration(days: 9)));
    File('${folder.path}/${WidgetActionQueue.fileName}').writeAsStringSync(jsonEncode(queue.toJson()));
    final widgets = publisher(DirectoryWidgetHost(folder));

    expect(await widgets.takeQueuedActions(now: now), 2);
    final meals = await MealRepository(db).all();
    expect(meals.map((meal) => (meal.title, meal.day)), [('Wasser', today.adding(-1)), ('Wasser', today)]);
    expect(meals.every((meal) => meal.isWater), isTrue);
    // Alles übernommen oder verfallen: die Datei ist leer.
    expect((await WidgetStore(DirectoryWidgetHost(folder)).loadQueue()).entries, isEmpty);
    // Zweites Öffnen übernimmt nichts doppelt.
    expect(await widgets.takeQueuedActions(now: now), 0);
  });

  test('Stand schreiben: lesbar wie in Swift, Wasser, letzte Mahlzeit, Gym und Serie; Widgets neu geladen', () async {
    final host = DirectoryWidgetHost(folder);
    final widgets = publisher(host);
    final meals = MealRepository(db);
    await meals.save(
      StoredMeal(
        day: today,
        createdAt: now.subtract(const Duration(hours: 4)),
        category: MealCategory.breakfast,
        title: 'Porridge',
        items: [
          MealItem(
            name: 'Haferflocken',
            grams: 100,
            source: MealItemSource.manual,
            per100g: NutrientValues({Nutrient.kcal: 370, Nutrient.protein: 13}),
          ),
        ],
      ),
    );
    await meals.save(
      StoredMeal(
        day: today,
        createdAt: now.subtract(const Duration(hours: 2)),
        category: MealCategory.snack,
        title: 'Wasser',
        items: [MealItem.water(milliliters: 400)],
      ),
    );
    await widgets.publish(now: now);
    expect(host.reloads, 1);
    // Danach richten sich die nativen Texte (`NativeText.swift`, `NativeText.kt`).
    final language = File('${folder.path}/${WidgetStore.languageFile}');
    expect(jsonDecode(language.readAsStringSync()), 'de');
    L10n.language = AppLanguage.english;
    addTearDown(() => L10n.language = AppLanguage.german);
    await widgets.publish(now: now);
    expect(jsonDecode(language.readAsStringSync()), 'en');
    L10n.language = AppLanguage.german;
    await widgets.publish(now: now);

    final raw = jsonDecode(File('${folder.path}/${WidgetSnapshot.fileName}').readAsStringSync()) as Map;
    // Zeitpunkte wie `JSONEncoder` (Sekunden seit 2001), damit die nativen Widgets sie lesen.
    expect(raw['createdAt'], isA<num>());
    final snapshot = (await WidgetStore(host).loadSnapshot())!;
    expect(snapshot.day, today);
    expect(snapshot.nutrition!.kcal, 370);
    expect(snapshot.nutrition!.waterMilliliters, greaterThanOrEqualTo(400));
    expect(snapshot.nutrition!.lastMeal!.title, 'Porridge');
    expect(snapshot.nutrition!.meals!.firstWhere((part) => part.category == MealCategory.breakfast).kcal, 370);
    expect(snapshot.gym, isNotNull);
    expect(snapshot.gym!.running, isFalse);
    expect(snapshot.mealStreak!.days, 1);
    expect(snapshot.streak!.activeToday, isTrue);
  });

  test('Ringe der Widgets wie auf Heute: Schlaf, Erholung, Belastung, HRV, Kalorien, Fitnessalter', () async {
    final host = DirectoryWidgetHost(folder);
    final metrics = MetricsRepository(db);
    await metrics.merge(DailyMetrics(today.adding(-20))..fitnessAge = 27);
    await metrics.merge(DailyMetrics(today.adding(-3))..fitnessAge = 25.6);
    await metrics.merge(
      DailyMetrics(today)
        ..trainingReadiness = 69
        ..sleepScore = 82
        ..hrvLastNightAverage = 51
        ..activeKilocalories = 1079
        ..dayStrain = 14.2
        ..steps = 5283
        ..stressAverage = 31
        ..heartRateCurve = const [HeartRateSample(minute: 0, bpm: 60), HeartRateSample(minute: 2, bpm: 80)],
    );
    await publisher(host).publish(now: now);
    final vitals = (await WidgetStore(host).loadSnapshot())!.vitals!;
    expect(vitals.recovery.value, '69 %');
    expect(vitals.recovery.fraction, closeTo(0.69, 1e-9));
    expect(vitals.recovery.status, KpiStatus.good);
    expect(vitals.strain.value, '14,2');
    expect(vitals.strain.fraction, closeTo(14.2 / 21, 1e-9));
    expect(vitals.sleep!.value, '82');
    expect(vitals.hrv, 51);
    expect(vitals.activeKilocalories, 1079);
    // Jüngster Wert der Uhr; ohne Garmin-Profil kein Lebensalter.
    expect(vitals.fitnessAge, 25.6);
    expect(vitals.age, isNull);
    // Sperrbildschirm: Schritte, Stress und Ø-Puls von heute.
    expect(vitals.steps, 5283);
    expect(vitals.stress, 31);
    expect(vitals.averageHeartRate, 70);
  });

  test('Morgen-Check: Stand zeigt Schlaf und Erholung aus der Eingabe von heute', () async {
    final host = DirectoryWidgetHost(folder);
    CoachSettings(store, clock: () => now).morningChecks = const MorningCheckLog().saving(
      MorningCheck(day: today, sleepMinutes: 450, feeling: MorningFeeling.tired),
    );
    await publisher(host).publish(now: now);
    final vitals = (await WidgetStore(host).loadSnapshot())!.vitals!;
    expect(vitals.recovery.value, 'Mäßig');
    expect(vitals.sleep?.value, '7,5 h');
  });

  test('Morgen-Check: Ruhepuls und HRV von gestern bleiben im Stand stehen', () async {
    final host = DirectoryWidgetHost(folder);
    await MetricsRepository(db).merge(
      DailyMetrics(today.adding(-1))
        ..restingHeartRate = 52
        ..hrvLastNightAverage = 61
        ..sleepSeconds = 7 * 3600,
    );
    Future<(double?, List<String?>)> published() async {
      await publisher(host).publish(now: now);
      final snapshot = (await WidgetStore(host).loadSnapshot())!;
      return (
        snapshot.vitals?.hrv,
        [
          for (final item in snapshot.health)
            if ({HealthMetric.restingHeartRate, HealthMetric.hrv}.contains(item.metric)) item.value,
        ],
      );
    }

    final before = await published();
    expect(before.$1, 61);
    expect(before.$2, hasLength(2));
    CoachSettings(store, clock: () => now).morningChecks = const MorningCheckLog().saving(
      MorningCheck(day: today, sleepMinutes: 450, feeling: MorningFeeling.good),
    );
    final after = await published();
    expect(after.$1, 61);
    expect(after.$2, before.$2);
  });

  test('Ampel der Widgets rechnet die Form über denselben Zeitraum wie die Screens', () async {
    final activities = [
      for (var offset = 0; offset < 175; offset++)
        GarminActivity(offset + 1)
          ..typeKey = 'running'
          ..startLocal = '${today.adding(-offset).iso} 07:00:00'
          ..durationSeconds = 3600
          ..trainingLoad = offset > 120 ? 400 : (offset < 7 ? 55 : 30),
    ];
    final day = DailyMetrics(today)..sleepSeconds = 8 * 3600;
    await ActivityRepository(db).upsertAll(activities);
    await MetricsRepository(db).merge(day);
    RecoveryLevel? level(Iterable<GarminActivity> known) =>
        RecoveryEvaluator.todayFromActivities(days: [day], activities: [...known], gym: const [], today: today).level;
    expect(level(activities.take(121)), RecoveryLevel.locker);
    expect(level(activities), RecoveryLevel.normal);
    final snapshot = await publisher(DirectoryWidgetHost(folder)).snapshot(now: now);
    expect(snapshot.today.level, RecoveryLevel.normal);
  });

  test('Aktivkalorien aus Gesamt- und Grundumsatz, wenn Garmin sie nicht direkt liefert', () async {
    final host = DirectoryWidgetHost(folder);
    await MetricsRepository(db).merge(
      DailyMetrics(today)
        ..trainingReadiness = 70
        ..totalKilocalories = 2400
        ..restingKilocalories = 1750,
    );
    await publisher(host).publish(now: now);
    expect((await WidgetStore(host).loadSnapshot())!.vitals!.activeKilocalories, 650);
  });

  test('ohne gemeinsamen Ordner oder vor dem Onboarding: nichts geschrieben', () async {
    final none = DirectoryWidgetHost(null);
    await publisher(none).publish(now: now);
    expect(await publisher(none).takeQueuedActions(now: now), 0);
    expect(none.reloads, 0);

    final host = DirectoryWidgetHost(folder);
    await publisher(host, onboarded: false).publish(now: now);
    expect(File('${folder.path}/${WidgetSnapshot.fileName}').existsSync(), isFalse);
    expect(host.reloads, 0);
  });

  test('Wasser aus dem Widget zählt bei gleichzeitigen Übernahmen einmal', () async {
    final queue = WidgetActionQueue()..addWater(250, at: now.subtract(const Duration(hours: 1)));
    final file = File('${folder.path}/${WidgetActionQueue.fileName}')..writeAsStringSync(jsonEncode(queue.toJson()));
    final widgets = publisher(DirectoryWidgetHost(folder));
    await Future.wait([widgets.takeQueuedActions(now: now), widgets.takeQueuedActions(now: now)]);
    expect(await MealRepository(db).all(), hasLength(1));

    // Abbruch zwischen Speichern und Leeren: Der Eintrag steht noch in der Datei.
    file.writeAsStringSync(jsonEncode(queue.toJson()));
    await publisher(DirectoryWidgetHost(folder)).takeQueuedActions(now: now);
    expect(await MealRepository(db).all(), hasLength(1));
  });

  test('Kommende Tage, Wettkämpfe, Kohlenhydrate und Fett stehen im Stand', () async {
    final host = DirectoryWidgetHost(folder);
    final widgets = publisher(host);
    widgets.settings.profile = widgets.settings.profile.copy()
      ..schedule = WeekSchedule([
        const [],
        const [SessionSlot(TrainingSport.strength, SessionIntensity.easy)],
        const [],
        const [SessionSlot(TrainingSport.run, SessionIntensity.long)],
        const [],
        const [],
        const [],
      ])
      ..event = EventGoal(name: 'Stadtlauf', date: today.adding(42), kind: EventKind.run10k);
    await widgets.publish(now: now);
    final snapshot = (await WidgetStore(host).loadSnapshot())!;
    expect(snapshot.nutrition!.carbs, 0);
    expect(snapshot.races!.single.name, 'Stadtlauf');
    expect(snapshot.upcoming!.map((item) => item.day), [for (var i = 1; i <= 7; i++) today.adding(i)]);
    // 16.11.2026 ist ein Montag.
    final tuesday = snapshot.upcoming!.first;
    expect(tuesday.sessions.single.symbol, TrainingSport.strength.symbol);
    expect(tuesday.sessions.single.done, isFalse);
    expect(tuesday.gym, tuesday.sessions.single.title);
    expect(snapshot.upcoming![1].sessions, isEmpty);
    expect(snapshot.upcoming![2].sessions.single.symbol, TrainingSport.run.symbol);
    // Nächste Woche: derselbe Wochenplan.
    expect(snapshot.upcoming!.last.sessions, isEmpty);
    expect(snapshot.display(today.adding(1)).snapshot.today.nextSession, tuesday.sessions.single);
  });

  test('US-Maße: Stand trägt fl oz, Wasser bleibt in ml; metrisch fehlt das Feld', () async {
    final host = DirectoryWidgetHost(folder);
    Future<Map<Object?, Object?>> published() async {
      await publisher(host).publish(now: now);
      return jsonDecode(File('${folder.path}/${WidgetSnapshot.fileName}').readAsStringSync()) as Map;
    }

    await MealRepository(db).save(
      StoredMeal(
        day: today,
        createdAt: now,
        category: MealCategory.other,
        title: 'Wasser',
        items: [MealItem.water(milliliters: 237)],
      ),
    );
    expect((await published()).containsKey('waterInFluidOunces'), isFalse);
    Units.system = UnitSystem.imperial;
    addTearDown(() => Units.system = UnitSystem.metric);
    final raw = await published();
    expect(raw['waterInFluidOunces'], isTrue);
    expect((raw['nutrition']! as Map)['waterMilliliters'], 237);
  });

  test('Wasserknopf der Widgets: „+8 fl oz“ trägt 237 ml ein, sonst 250 ml', () {
    final swift = File(p.join('ios', 'CoachWidgets', 'HomeWidgets.swift')).readAsStringSync();
    final core = File(p.join('ios', 'CoachWidgets', 'WidgetCore.swift')).readAsStringSync();
    final kotlin = File(
      p.join('android', 'app', 'src', 'main', 'kotlin', 'io', 'github', 'hkrb7p794w', 'aironludi', 'HomeWidgets.kt'),
    ).readAsStringSync();
    expect(core, contains('public var waterInFluidOunces: Bool?'));
    expect(kotlin, contains('optBoolean("waterInFluidOunces", false)'));
    expect(swift, contains('AddWaterIntent(milliliters: fluidOunces ? 237 : 250)'));
    expect(swift, contains('fluidOunces ? value.showing("+8 fl oz") : value'));
    expect(kotlin, contains('showsFluidOunces(WidgetData.snapshot(context))) 237.0 else 250.0'));
    expect('if (display.fluidOunces) "+8 fl oz" else "+ '.allMatches(kotlin), hasLength(2));
    expect(kotlin, contains('if (fluidOunces && key == ADD_WATER) tr("Wasser +8 fl oz (Knopf)") else name'));
    expect(kotlin, contains('WidgetTiles.optionsFor(WidgetData.showsFluidOunces(WidgetData.snapshot(this)))'));
    expect('tileOptions'.allMatches(kotlin), hasLength(3));
    expect('WidgetTiles.options.'.allMatches(kotlin), isEmpty);
    for (final source in [swift, kotlin]) {
      expect(source, contains('${Units.millilitersPerFluidOunce}'));
    }
  });

  test('Kachel-Katalog und Widgets sind auf iPhone und Android gleich', () {
    final swift = File(p.join('ios', 'CoachWidgets', 'HomeWidgets.swift')).readAsStringSync();
    final main = p.join('android', 'app', 'src', 'main');
    final kotlin = File(p.join(main, 'kotlin', 'io', 'github', 'hkrb7p794w', 'aironludi', 'HomeWidgets.kt'))
        .readAsStringSync();

    Map<String, String> entries(String source, String start, String end, RegExp pattern) {
      final from = source.indexOf(start);
      final part = source.substring(from, source.indexOf(end, from));
      return {for (final match in pattern.allMatches(part)) match.group(1)!: match.group(2)!};
    }

    final ios = entries(
      swift.substring(swift.indexOf('enum WidgetTile')),
      'caseDisplayRepresentations',
      '\n  ]',
      RegExp(r'\.(\w+): "([^"]+)"'),
    );
    final android = entries(kotlin, 'val options get() = listOf(', '\n    )', RegExp(r'"(\w+)" to (?:tr\()?"([^"]+)"'));
    expect(android.keys.toSet(), ios.keys.toSet());
    expect(android.keys, containsAll(['carbs', 'fat', 'race']));

    // Jedes Android-Widget ist angemeldet und wird aktualisiert.
    final manifest = File(p.join(main, 'AndroidManifest.xml')).readAsStringSync();
    for (final widget in ['RaceWidget', 'WeekPlanWidget']) {
      expect(manifest, contains('android:name=".$widget"'));
      expect(kotlin, contains('$widget::class.java'));
    }
  });
}
