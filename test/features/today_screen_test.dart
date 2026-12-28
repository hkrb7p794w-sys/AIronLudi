// Reiter „Heute“: Jetzt dran, Regel-Notiz, Wochenübersicht mit eigenen Zielen, Auslassen für diese Woche.
import 'package:aironludi/app/day_change.dart';
import 'package:aironludi/app/edition.dart';
import 'package:aironludi/app/router.dart';
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/ai_screen.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/today/today_dashboard_editor.dart';
import 'package:aironludi/features/today/today_screen.dart';
import 'package:aironludi/features/today/week_overview.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:aironludi/ui/balance_card.dart';
import 'package:aironludi/ui/kpi_ring.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/strain_card.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart' show QueryExecutor, QueryInterceptor, ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;
import '../support/fake_store.dart';

/// Datenbank, deren Tageswerte sich nicht lesen lassen, solange [fail] gesetzt ist.
final class _FailingMetrics extends QueryInterceptor {
  bool fail = true;

  @override
  Future<List<Map<String, Object?>>> runSelect(QueryExecutor executor, String statement, List<Object?> args) {
    if (fail && statement.contains('daily_metrics_records')) throw StateError('Datenbank gesperrt');
    return super.runSelect(executor, statement, args);
  }
}

final class _FixedDay extends CurrentDay {
  _FixedDay(this.day);

  final CalendarDay day;

  @override
  CalendarDay build() => day;

  @override
  void check() {}
}

Future<void> _openOn(WidgetTester tester, CalendarDay day) async {
  tester.view.physicalSize = const Size(1170, 9000);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    await tester.runAsync(() => _start([currentDayProvider.overrideWith(() => _FixedDay(day))])) as Widget,
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

Future<Widget> _start([List<Override> overrides = const []]) =>
    app(onboarded: true, overrides: [appStoreProvider.overrideWith((ref) => FakeStore()), ...overrides]);

void main() {
  testWidgets('Store: Platzhalter ohne Ringe, Balken öffnen dasselbe wie die Ringe', (tester) async {
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      await tester.runAsync(() => _start([editionProvider.overrideWithValue(AppEdition.store)])) as Widget,
    );
    await tester.pump();
    final placeholder = find.bySemanticsLabel('Heute wird geladen');
    expect(placeholder, findsOneWidget);
    expect(find.byType(BalanceCard), findsOneWidget);
    expect(find.byType(ProgressRing), findsNothing);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(placeholder, findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp(r'^Belastung: ')));
    await tester.pumpAndSettle();
    expect(find.byType(DailyStrainDetails), findsOneWidget);
    Navigator.of(tester.element(find.byType(DailyStrainDetails))).pop();
    await tester.pumpAndSettle();
    for (final title in ['Schlaf', 'Erholung']) {
      await tester.tap(find.bySemanticsLabel(RegExp('^$title: ')));
      await tester.pumpAndSettle();
      expect(find.byType(HealthScreen), findsOneWidget);
      Navigator.of(tester.element(find.byType(HealthScreen))).pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Laden und Fehler: Platzhalter, dann Karte mit „Erneut versuchen“; der neue Versuch lädt', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final failing = _FailingMetrics();
    final db = CoachDatabase(NativeDatabase.memory().interceptWith(failing));
    await tester.pumpWidget(
      await tester.runAsync(() => _start([metricsRepositoryProvider.overrideWithValue(MetricsRepository(db))]))
          as Widget,
    );
    await tester.pump();
    // Bis die Daten gelesen sind: Ringe ohne Wert statt leerer Seite.
    expect(find.bySemanticsLabel('Heute wird geladen'), findsOneWidget);

    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Heute wird geladen'), findsNothing);
    expect(find.text('Deine Daten konnten nicht geladen werden'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final entry = container.read(errorLogProvider).entries.first;
    expect(entry.context, 'Heute laden');
    expect(entry.message, 'Bad state: Datenbank gesperrt');

    failing.fail = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.text('Deine Daten konnten nicht geladen werden'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^Belastung: ')), findsOneWidget);
    await tester.runAsync(db.close);
  });

  testWidgets('Belastung läuft über den Tag mit: neue Aktivität ohne Garmin-Abruf zählt sofort', (tester) async {
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(_start) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Belastung: ${AppTerms.strain(0)},')), findsOneWidget);
    expect(container.read(appModelProvider).lastSync, isNull);

    // Wie ein Health- oder WHOOP-Import am Nachmittag: nur die Datenbank ändert sich, kein Garmin-Abruf.
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    final run = GarminActivity(7001)
      ..typeKey = 'running'
      ..name = 'Nachmittagslauf'
      ..startLocal = '${now.year}-${two(now.month)}-${two(now.day)} 00:05:00'
      ..durationSeconds = 3600
      ..distanceMeters = 11000
      ..trainingLoad = 120;
    await tester.runAsync(() => container.read(activityRepositoryProvider).upsert(run));
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(container.read(appModelProvider).lastSync, isNull);
    expect(find.bySemanticsLabel(RegExp('^Belastung: ${AppTerms.strain(0)},')), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^Belastung: [1-9]')), findsOneWidget);
  });

  testWidgets('persönliches Profil: Jetzt dran, Notiz ohne KI, Woche, auslassen', (tester) async {
    // Höher als ein iPhone: vor 12 Uhr steht der Morning Report über „Jetzt dran“.
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(_start) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final settings = container.read(coachSettingsProvider);
    final profile = UserProfile(
      mode: ProfileMode.personal,
      onboardingDone: true,
      sports: const [TrainingSport.run],
      targets: const ImprovementTargets(restingHeartRate: 48),
    );
    final weekday = Weekday.of(CalendarDay.today());
    profile.schedule = profile.schedule.withSlots(const [SessionSlot(TrainingSport.run)], weekday);
    settings.profile = profile;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();

    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.textContaining('JETZT DRAN'), findsOneWidget);
    // Oben drei Ringe: Schlaf, Erholung, Belastung (0–21); die Detailkarte zur Belastung ist standardmäßig aus.
    expect(find.text('Schlaf'), findsOneWidget);
    expect(find.text('Erholung'), findsOneWidget);
    expect(find.text('Belastung'), findsOneWidget);
    expect(find.text('MEINE BELASTUNG HEUTE'), findsNothing);
    expect(find.textContaining('damit die App deine Erholung einordnen kann.'), findsOneWidget);
    expect(find.text('Quelle verbinden'), findsOneWidget);
    // „Warum?“ steht in den KI-Empfehlungen; auf „Heute“ nur der erste Punkt als Vorschau.
    expect(find.text('WARUM?'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('KI-Empfehlungen'),
      200,
      scrollable: find.descendant(of: find.byType(TodayScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('KI-Empfehlungen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.byType(AIScreen), findsOneWidget);
    expect(find.text('WARUM?'), findsOneWidget);
    expect(find.text('Regeln (ohne KI)'), findsOneWidget);
    Navigator.of(tester.element(find.byType(AIScreen))).pop();
    await tester.pumpAndSettle();
    final menu = find.byTooltip('Einheit ändern');
    await tester.scrollUntilVisible(menu, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    expect(find.text('Diese Woche auslassen'), findsNothing);
    expect(find.text('Verschieben'), findsNothing);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Rückgängig'), findsNothing);
    final today = CalendarDay.today();
    final options = PlanMoveAdvisor.options(
      weekday,
      schedule: settings.schedule(today),
      profile: settings.profile,
      today: today,
    );
    expect(find.text('Verschieben'), options.isEmpty ? findsNothing : findsOneWidget);

    await tester.tap(find.text('Diese Woche auslassen'));
    await tester.pumpAndSettle();
    expect(settings.planAdjustments.note(weekday, inWeekOf: today), isNotNull);

    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    expect(find.text('Verschieben'), findsNothing);
    expect(find.text('Diese Woche auslassen'), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(settings.planAdjustments.note(weekday, inWeekOf: today), isNull);

    if (options.isNotEmpty) {
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verschieben'));
      await tester.pumpAndSettle();
      final target = options.first;
      expect(find.text(target.long), findsOneWidget);
      await tester.tap(find.text(target.long));
      await tester.pumpAndSettle();
      expect(settings.schedule(today).slots(target), isNotEmpty);
      expect(settings.schedule(today).slots(weekday), isEmpty);
    }

    final week = find.text('Diese Woche, Ziele und Verlauf');
    await tester.scrollUntilVisible(week, 300);
    await tester.ensureVisible(week);
    await tester.pumpAndSettle();
    await tester.tap(week);
    await tester.pumpAndSettle();
    expect(find.byType(WeekOverviewScreen), findsOneWidget);
    expect(find.text('DEINE ZIELE'), findsOneWidget);
    expect(find.text('Ruhepuls'), findsOneWidget);
  });

  testWidgets('Heute anpassen: KI-Empfehlungen ganz ausblenden, Motivation zuschalten', (tester) async {
    tester.view.physicalSize = const Size(1170, 3600);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(_start) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final settings = container.read(coachSettingsProvider);
    await tester.scrollUntilVisible(find.text('KI-Empfehlungen'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('KI-Empfehlungen'), findsOneWidget);

    await tester.tap(find.byTooltip('Heute anpassen'));
    await tester.pumpAndSettle();
    expect(find.byType(TodayDashboardEditor), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'KI-Empfehlungen'));
    await tester.pumpAndSettle();
    expect(settings.todayDashboard.shows(TodayModule.ai), isFalse);
    await tester.tap(find.widgetWithText(SwitchListTile, 'Motivation und Begleiter'));
    await tester.pumpAndSettle();
    expect(settings.todayDashboard.shows(TodayModule.motivation), isTrue);
    Navigator.of(tester.element(find.byType(TodayDashboardEditor))).pop();
    await tester.pumpAndSettle();
    expect(find.text('KI-Empfehlungen'), findsNothing);
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('Ernährung heute: übrige Kalorien und „Mahlzeit erfassen“ führt zum Erfassen', (tester) async {
    tester.view.physicalSize = const Size(1170, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(await tester.runAsync(_start) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    container.read(coachSettingsProvider).nutrition = NutritionSettings()
      ..weightKilograms = 74
      ..heightCentimeters = 180
      ..age = 34
      ..isFemale = false;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.textContaining('ERNÄHRUNG HEUTE'), findsOneWidget);
    expect(find.textContaining('kcal übrig'), findsOneWidget);
    expect(find.textContaining('noch nichts erfasst'), findsOneWidget);
    await tester.tap(find.text('Mahlzeit erfassen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).routerDelegate.currentConfiguration.uri.path, '/ernaehrung');
  });

  testWidgets('Abruffehler: Quelle, „Erneut versuchen“ ruft ab, danach verschwindet der Fehler', (tester) async {
    await tester.pumpWidget(await tester.runAsync(_start) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final model = container.read(appModelProvider);
    expect(find.text('Abruf hat nicht geklappt'), findsNothing);

    model.syncErrors[DataProvider.whoop] = 'WHOOP nicht erreichbar: Keine Verbindung zum Server.';
    // „Heute“ neu aufbauen (geänderte Einstellungen tun das ebenso wie ein Abruf).
    final settings = container.read(coachSettingsProvider);
    settings.todayDashboard = settings.todayDashboard;
    await tester.pumpAndSettle();
    expect(find.text('Abruf hat nicht geklappt'), findsOneWidget);
    expect(find.text('WHOOP nicht erreichbar: Keine Verbindung zum Server.'), findsOneWidget);

    // WHOOP ist hier nicht (mehr) verbunden: Der neue Abruf räumt den alten Fehler ab.
    await tester.tap(find.text('Erneut versuchen'));
    // Während des Abrufs dreht sich die Anzeige: schrittweise warten statt `pumpAndSettle`.
    for (var step = 0; step < 50 && (step == 0 || model.isSyncing); step++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(model.isSyncing, isFalse);
    await tester.pumpAndSettle();
    expect(model.syncErrors, isEmpty);
    expect(find.text('Abruf hat nicht geklappt'), findsNothing);
    expect(find.text('Erneut versuchen'), findsNothing);
  });
  testWidgets('Sonntags ersetzt der Wochenrückblick die Karte „Woche“, das Ziel bleibt erreichbar', (tester) async {
    await _openOn(tester, const CalendarDay(2026, 12, 27));
    expect(find.text('WOCHENRÜCKBLICK'), findsOneWidget);
    expect(find.text('WOCHE'), findsNothing);
    await tester.tap(find.text('Diese Woche, Ziele und Verlauf'));
    await tester.pumpAndSettle();
    expect(find.byType(WeekOverviewScreen), findsOneWidget);
  });

  testWidgets('An anderen Tagen bleibt die Karte „Woche“', (tester) async {
    await _openOn(tester, const CalendarDay(2026, 12, 28));
    expect(find.text('WOCHENRÜCKBLICK'), findsNothing);
    expect(find.text('WOCHE'), findsOneWidget);
  });
}
