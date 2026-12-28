// Abo der Store-Ausgabe: Kaufbildschirm, Sperren im Gym, Abo unter „Ich“. Die private App zeigt nichts davon.
import 'dart:async';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/data/settings/preferences.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/chat_screen.dart';
import 'package:aironludi/features/endurance/endurance_screens.dart';
import 'package:aironludi/features/gym/exercise_picker.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_library.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/nutrition/day_targets.dart';
import 'package:aironludi/features/settings/settings_screen.dart';
import 'package:aironludi/features/subscription/paywall_screen.dart';
import 'package:aironludi/features/subscription/plus_views.dart';
import 'package:aironludi/features/today/today_start_button.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/app_store.dart';
import 'package:aironludi/services/store/device_store.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

GymSession _session(DateTime start, {double weight = 60}) => GymSession(
  workoutKey: null,
  title: 'Ganzkörper',
  start: start,
  exercises: [
    for (final id in ['bankdruecken', 'rudern_langhantel'])
      LoggedExercise(
        exerciseID: id,
        name: ExerciseLibrary.byID[id]!.name,
        group: ExerciseLibrary.byID[id]!.group,
        sets: [for (var i = 0; i < 3; i++) LoggedSet(reps: 15, weightKg: weight)],
      ),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  late FakeStore store;
  var opened = 0;
  setUp(() {
    store = FakeStore();
    opened = 0;
  });
  tearDown(() => store.controller.close());

  Future<ProviderContainer> start(
    WidgetTester tester, {
    AppEdition edition = AppEdition.store,
    bool onboarded = true,
  }) async {
    tester.view.physicalSize = const Size(1170, 4500);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final scope = await tester.runAsync(
      () => app(
        onboarded: onboarded,
        overrides: [
          editionProvider.overrideWithValue(edition),
          appStoreProvider.overrideWith((ref) {
            opened++;
            return store;
          }),
          legalLinksProvider.overrideWithValue(
            const LegalLinks(terms: 'https://example.com/agb', privacy: 'https://example.com/datenschutz'),
          ),
        ],
      ),
    );
    await tester.pumpWidget(scope!);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  }

  Future<void> push(WidgetTester tester, Widget page) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar, skipOffstage: false)))
          .push(MaterialPageRoute<void>(builder: (_) => page)),
    );
    await tester.pumpAndSettle();
  }

  /// Feste Schritte für Seiten mit Ladekreis, dort endet `pumpAndSettle` nie.
  Future<void> steps(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> pushLoading(WidgetTester tester, Widget page) async {
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar, skipOffstage: false)))
          .push(MaterialPageRoute<void>(builder: (_) => page)),
    );
    await steps(tester);
  }

  Future<void> paywall(WidgetTester tester, [PlusFeature? feature]) async {
    unawaited(PaywallScreen.show(tester.element(find.byType(LiquidTabBar)), feature));
    await tester.pumpAndSettle();
  }

  group('Kaufbildschirm', () {
    testWidgets('Preise vom Store, Jahresabo mit Testphase vorausgewählt', (tester) async {
      await start(tester);
      await paywall(tester, PlusFeature.exercises);
      expect(find.text('Alle ${ExerciseLibrary.all.length} Übungen freischalten'), findsOneWidget);
      expect(find.text('7 Tage kostenlos, danach 49,99\u00a0€ pro Jahr'), findsOneWidget);
      expect(find.text('4,17\u00a0€ im Monat'), findsOneWidget);
      expect(find.text('7 Tage kostenlos testen'), findsOneWidget);
      expect(find.textContaining('Danach 49,99\u00a0€ pro Jahr. Verlängert sich automatisch'), findsOneWidget);
      for (final link in ['Käufe wiederherstellen', 'Nutzungsbedingungen', 'Datenschutz']) {
        expect(find.text(link), findsOneWidget);
      }
      await tester.tap(find.text('Monatlich'));
      await tester.pump();
      expect(find.text('Monatlich abonnieren'), findsOneWidget);
      expect(find.textContaining('7,99\u00a0€ pro Monat. Verlängert sich automatisch'), findsOneWidget);
      await tester.tap(find.byTooltip('Schließen'));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallScreen), findsNothing);
    });

    testWidgets('ohne Anspruch auf die Testphase ist nirgends von ihr die Rede', (tester) async {
      store.trialDays = 0;
      await start(tester);
      await paywall(tester);
      expect(find.text('Jährlich abonnieren'), findsOneWidget);
      expect(find.textContaining('kostenlos'), findsNothing);
    });

    testWidgets('Store nicht erreichbar: Meldung und neuer Versuch', (tester) async {
      store.offline = true;
      await start(tester);
      await paywall(tester);
      expect(find.text('Der Store ist gerade nicht erreichbar.'), findsOneWidget);
      store.offline = false;
      await tester.tap(find.text('Erneut versuchen'));
      await tester.pumpAndSettle();
      expect(find.text('49,99\u00a0€'), findsOneWidget);
    });

    testWidgets('Abbrechen lässt alles, wie es war; Kauf schaltet frei und schließt', (tester) async {
      final container = await start(tester);
      await paywall(tester, PlusFeature.muscleMap);
      await tester.tap(find.text('7 Tage kostenlos testen'));
      await tester.pump();
      expect(store.bought, [PlanPeriod.yearly]);
      store.controller.add(StoreEvent.cancelled);
      await tester.pumpAndSettle();
      expect(find.text('7 Tage kostenlos testen'), findsOneWidget);
      expect(container.read(appAccessProvider).hasEverything, isFalse);

      await tester.tap(find.text('7 Tage kostenlos testen'));
      await tester.pump();
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await tester.pumpAndSettle();
      expect(find.byType(PaywallScreen), findsNothing);
      expect(container.read(appAccessProvider).hasEverything, isTrue);
      expect(container.read(gymControllerProvider).access.hasEverything, isTrue);
    });

    testWidgets('offene Freigabe, Fehler und nichts zum Wiederherstellen', (tester) async {
      await start(tester);
      await paywall(tester);
      store.controller.add(StoreEvent.pending);
      await tester.pump();
      expect(find.textContaining('wartet noch auf eine Freigabe'), findsOneWidget);
      store.controller.add(StoreEvent.failed);
      await tester.pump();
      expect(find.textContaining('Der Kauf hat nicht geklappt'), findsOneWidget);
      await tester.tap(find.text('Käufe wiederherstellen'));
      await tester.pumpAndSettle();
      expect(find.text('Zu diesem Store-Konto gibt es kein laufendes Abo.'), findsOneWidget);
    });
  });

  group('Stand des Abos', () {
    testWidgets('bleibt ohne Antwort des Stores und endet erst mit dessen Nein', (tester) async {
      final container = await start(tester);
      final preferences = container.read(preferencesProvider);
      await tester.runAsync(() => preferences.setBool('abo.aktiv', true));
      store.active = null;
      final service = SubscriptionService(store: store, preferences: preferences);
      addTearDown(service.dispose);
      await tester.pump();
      expect(service.plan, AppPlan.plus);
      store.active = false;
      await service.refresh();
      expect(service.plan, AppPlan.free);
      expect(preferences.getBool('abo.aktiv'), isFalse);
    });

    test('Dauer der Testphase bei Google', () {
      expect(DeviceAppStore.daysOf('P7D'), 7);
      expect(DeviceAppStore.daysOf('P1W'), 7);
      expect(DeviceAppStore.daysOf('P1M'), 30);
    });
  });

  group('Gym ohne Abo', () {
    testWidgets('gesperrte Übung mit Schloss, Antippen öffnet den Kaufbildschirm', (tester) async {
      final container = await start(tester);
      await push(tester, ExerciseLibraryScreen(gym: container.read(gymControllerProvider)));
      await tester.enterText(find.byType(TextField), 'Pendlay');
      await tester.pumpAndSettle();
      expect(find.text('Im Abo enthalten'), findsWidgets);
      await tester.tap(find.text(ExerciseLibrary.byID['pendlay_rudern']!.name));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallScreen), findsOneWidget);
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await tester.pumpAndSettle();
      expect(find.byType(ExerciseDetailScreen), findsOneWidget, reason: 'nach dem Kauf geht es dort weiter');
    });

    testWidgets('im laufenden Training eine freie Übung statt Werbung', (tester) async {
      await start(tester);
      late Future<List<ExerciseInfo>> picked;
      picked = ExercisePickerScreen.pickMany(tester.element(find.byType(LiquidTabBar)), inWorkout: true);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Pendlay');
      await tester.pumpAndSettle();
      await tester.tap(find.text(ExerciseLibrary.byID['pendlay_rudern']!.name));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallScreen), findsNothing);
      await tester.tap(find.text('${ExerciseLibrary.byID['rudern_langhantel']!.name} nehmen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 Übung hinzufügen'));
      await tester.pumpAndSettle();
      expect((await picked).single.id, 'rudern_langhantel');
    });

    testWidgets('Steigerung nur für die erste Übung, die übrigen wie beim letzten Mal', (tester) async {
      final container = await start(tester);
      final gym = container.read(gymControllerProvider);
      final last = _session(DateTime.now().subtract(const Duration(days: 3)));
      GymSession repeat() {
        gym.update(sessions: [last], activities: const [], days: const [], gym: GymSettings());
        return gym.draftRepeat(last);
      }

      final free = repeat();
      expect(free.exercises.first.sets.first.weightKg, greaterThan(60));
      expect(free.exercises.last.sets.first.weightKg, 60);
      expect(free.exercises.last.sets.first.reps, last.exercises.last.sets.first.reps);
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await tester.pumpAndSettle();
      expect(repeat().exercises.map((item) => item.sets.first.weightKg), everyElement(greaterThan(60)));
    });

    testWidgets('Verlauf der letzten drei Monate, Älteres nur gezählt', (tester) async {
      final container = await start(tester);
      final now = DateTime.now();
      final repository = container.read(gymRepositoryProvider);
      unawaited(repository.save(_session(now.subtract(const Duration(days: 5)))));
      unawaited(repository.save(_session(now.subtract(const Duration(days: 200)))));
      unawaited(repository.save(_session(now.subtract(const Duration(days: 210)))));
      await push(tester, const GymHistoryScreen());
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      expect(find.text('Ganzkörper'), findsOneWidget);
      expect(find.text('2 ältere Einheiten'), findsOneWidget);
      await push(tester, const GymAnalysisScreen());
      expect(find.text('Muskelkarte, Erholung und Sätze je Muskel'), findsOneWidget);
    });

    testWidgets('vierter eigener Trainingsplan führt zum Kaufbildschirm', (tester) async {
      final container = await start(tester);
      final settings = container.read(coachSettingsProvider);
      settings.gym = settings.gym
        ..routines = [
          for (final name in ['A', 'B', 'C']) Routine(name: name, items: []),
        ];
      await push(tester, RoutinesScreen(gym: container.read(gymControllerProvider), start: (_) {}, preview: (_) {}));
      await tester.tap(find.text('Neuen Trainingsplan anlegen'));
      await tester.pumpAndSettle();
      expect(find.byType(PaywallScreen), findsOneWidget);
      expect(find.byType(RoutineEditor), findsNothing);
    });
  });

  group('Außerhalb des Gyms ohne Abo', () {
    testWidgets('AIronQuads zeigt, was es kann, und öffnet nach dem Kauf', (tester) async {
      await start(tester);
      await push(tester, const IndoorScreen());
      expect(find.text('Im Abo enthalten, noch in der Beta.'), findsOneWidget);
      expect(find.text('Echte Strecken nachfahren'), findsOneWidget);
      expect(find.byTooltip('Geräte'), findsNothing);
      await tester.tap(find.text('Abo ansehen'));
      await tester.pumpAndSettle();
      expect(find.text('AIronQuads freischalten (Beta)'), findsOneWidget);
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await steps(tester);
      expect(find.byTooltip('Geräte'), findsOneWidget);
      store.active = false;
      final container = ProviderScope.containerOf(tester.element(find.byType(IndoorScreen)));
      await container.read(subscriptionProvider).refresh();
      await steps(tester);
      expect(container.read(appAccessProvider).hasIndoor, isFalse);
      expect(find.byTooltip('Geräte'), findsOneWidget, reason: 'eine offene Seite schließt sich nicht');
    });

    Finder startLabels(Type type) => find.descendant(
      of: find.descendant(
        of: find.byType(TodayStartButton),
        matching: find.byWidgetPredicate(
          (widget) => type == FilledButton ? widget is FilledButton : widget is TextButton,
        ),
      ),
      matching: find.byType(Text),
    );
    String? label(WidgetTester tester, Type type) => tester.widget<Text>(startLabels(type)).data;
    Finder lock() => find.descendant(of: find.byType(TodayStartButton), matching: find.byType(PlusLock));

    Future<ProviderContainer> rideToday(WidgetTester tester, {AppEdition edition = AppEdition.store}) async {
      final container = await start(tester, edition: edition);
      final profile = UserProfile(mode: ProfileMode.personal, onboardingDone: true, sports: [TrainingSport.bike]);
      profile.schedule = profile.schedule.withSlots(const [
        SessionSlot(TrainingSport.bike),
      ], Weekday.of(CalendarDay.today()));
      container.read(coachSettingsProvider).profile = profile;
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('Heute: Ausfahrt ist der große Knopf, AIronQuads der kleine mit Schloss, nach dem Kauf wie bisher', (
      tester,
    ) async {
      final container = await rideToday(tester);
      final settings = container.read(coachSettingsProvider);
      for (final place in ['indoor', 'outdoor']) {
        settings.lastBikePlace = place;
        await tester.pumpAndSettle();
        expect(label(tester, FilledButton), 'Ausfahrt aufzeichnen');
        expect(label(tester, TextButton), 'AIronQuads öffnen');
        expect(lock(), findsOneWidget);
      }
      settings.lastBikePlace = 'indoor';
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await tester.pumpAndSettle();
      expect(label(tester, FilledButton), 'AIronQuads öffnen');
      expect(label(tester, TextButton), 'Ausfahrt aufzeichnen');
      expect(lock(), findsNothing);
    });

    testWidgets('Heute: der kleine Knopf mit Schloss zeigt, was AIronQuads kann', (tester) async {
      final container = await rideToday(tester);
      container.read(coachSettingsProvider).lastBikePlace = 'outdoor';
      await tester.pumpAndSettle();
      await tester.ensureVisible(startLabels(TextButton));
      await tester.pumpAndSettle();
      await tester.tap(startLabels(TextButton));
      await tester.pumpAndSettle();
      expect(find.text('Im Abo enthalten, noch in der Beta.'), findsOneWidget);
      expect(container.read(coachSettingsProvider).lastBikePlace, 'outdoor');
    });

    testWidgets('Heute in der privaten App: AIronQuads bleibt der große Knopf, ohne Schloss', (tester) async {
      await rideToday(tester, edition: AppEdition.private);
      expect(label(tester, FilledButton), 'AIronQuads öffnen');
      expect(lock(), findsNothing);
    });

    testWidgets('Ausdauerplan: erstellen erst mit Abo', (tester) async {
      await start(tester);
      await push(tester, const EnduranceScreen());
      expect(find.byType(PlusLock), findsOneWidget);
      await tester.tap(find.text('Plan erstellen'));
      await tester.pumpAndSettle();
      expect(find.text('Ein Plan, der sich dir anpasst'), findsOneWidget);
      expect(find.byType(EndurancePlanSetupScreen), findsNothing);
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await tester.pumpAndSettle();
      expect(find.byType(EndurancePlanSetupScreen), findsOneWidget);
    });

    testWidgets('Tagesziel zählt Training erst mit Abo mit', (tester) async {
      final container = await start(tester);
      final settings = container.read(coachSettingsProvider);
      final day = CalendarDay.today();
      final ride = GarminActivity(1)
        ..typeKey = 'cycling'
        ..startLocal = '${day.iso} 08:00:00'
        ..durationSeconds = 7200
        ..calories = 1500;
      NutritionTargets targets(List<GarminActivity> activities) =>
          DayTargets.forDay(day, activities: activities, settings: settings, profile: null, hasGarminData: true);
      var changes = 0;
      settings.addListener(() => changes++);
      final rest = targets(const []);
      expect(targets([ride]).values[Nutrient.kcal], rest.values[Nutrient.kcal]);
      expect(rest.exerciseKilocalories, 0);
      expect(DayTargets.dayLabel(rest, settings: settings), isNull);
      store
        ..active = true
        ..controller.add(StoreEvent.purchased);
      await tester.pumpAndSettle();
      expect(changes, 1, reason: 'Ansichten rechnen nach dem Kauf neu');
      expect(targets([ride]).values[Nutrient.kcal], greaterThan(rest.values[Nutrient.kcal]! + 500));
      expect(DayTargets.dayLabel(targets([ride]), settings: settings), isNotNull);
    });

    testWidgets('KI: Coach fragen führt zum Kaufbildschirm', (tester) async {
      final container = await start(tester);
      expect(container.read(aiClientProvider).access().canAsk('coach_chat'), isFalse);
      await tester.tap(find.byTooltip('Coach fragen'));
      await tester.pumpAndSettle();
      expect(find.text('Mehr aus der KI holen'), findsOneWidget);
      expect(find.byType(ChatScreen), findsNothing);
    });
  });

  testWidgets('nach der Einrichtung einmal, danach nicht mehr von selbst', (tester) async {
    final container = await start(tester, onboarded: false);
    await tester.runAsync(() async {
      container.read(coachSettingsProvider)
        ..grant(ConsentKind.health)
        ..grant(ConsentKind.terms);
      await container.read(settingsStoreProvider).setBool(SettingsKeys.introducesPlus, true);
    });
    container.read(coachSettingsProvider).profile = UserProfile(mode: ProfileMode.personal, onboardingDone: true);
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(PaywallScreen), findsOneWidget);
    expect(container.read(settingsStoreProvider).boolValue(SettingsKeys.introducesPlus), isFalse);
  });

  testWidgets('Ich: Abo ansehen, mit Abo verwalten', (tester) async {
    await start(tester);
    await push(tester, const SettingsScreen(isTab: true));
    await tester.tap(find.text('Abo ansehen'));
    await tester.pumpAndSettle();
    expect(find.text('Alles freischalten'), findsOneWidget);
    expect(find.textContaining('brauchst du ein Konto'), findsNothing);
    store
      ..active = true
      ..controller.add(StoreEvent.purchased);
    await tester.pumpAndSettle();
    expect(find.text('Für die KI im Abo brauchst du ein Konto. Alles andere geht auch ohne.'), findsOneWidget);
    await tester.tap(find.text('Abo verwalten oder kündigen'));
    await tester.pumpAndSettle();
    expect(store.managed, 1);
  });

  testWidgets('private App: kein Abo, kein Schloss, Store unberührt', (tester) async {
    final container = await start(tester, edition: AppEdition.private);
    expect(container.read(appAccessProvider).hasEverything, isTrue);
    await push(tester, const SettingsScreen(isTab: true));
    expect(find.text('Abo ansehen'), findsNothing);
    await push(tester, ExerciseLibraryScreen(gym: container.read(gymControllerProvider)));
    await tester.enterText(find.byType(TextField), 'Pendlay');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.lock_outline), findsNothing);
    expect(find.byType(PlusNotice), findsNothing);
    await pushLoading(tester, const IndoorScreen());
    expect(find.byTooltip('Geräte'), findsOneWidget);
    expect(container.read(aiClientProvider).access().canAsk('coach_chat'), isTrue);
    expect(opened, 0);
  });
}
