import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(() => AppTerms.edition = AppEdition.private);

  const day = CalendarDay(2026, 12, 24);

  Kpi strain({required double measured, double planned = 0}) => TodayKpis.strain(
    DailyStrain(
      done: 0,
      planned: planned,
      typical: 60,
      fatigue: 40,
      level: StrainLevel.moderate,
      recovery: null,
      headline: '',
      advice: '',
      week: const [],
      measured: measured,
      source: StrainSource.workouts,
    ),
  );

  test('private App: Begriffe und Skala wie bisher', () {
    expect(AppTerms.bodyBattery, 'Body Battery');
    expect(AppTerms.strain(11.3), '11,3');
    expect(AppTerms.strainMaximum, 21);
    expect(AppTerms.loadUnit, 'TSS');
    expect(GearHardness.label(GearHardness.standard), 'Wie Zwift');
    expect(strain(measured: 10.5).value, '10,5');
    expect(strain(measured: 10.5, planned: 20).caption, matches(r'^\+\d+,\d geplant$'));
  });

  test('Store: eigener Name statt des privaten in jedem Text, in beiden Sprachen', () {
    const text = 'Komm zu AIronLudi! Mit diesem Link legst du dein Konto an (14 Tage gültig, einmalig): {0}';
    expect(tr(text, ['x']), startsWith('Komm zu AIronLudi!'));
    expect(AppBackup.fileName, 'IronLudi-Sicherung.json');
    AppTerms.edition = AppEdition.store;
    addTearDown(() => L10n.language = AppLanguage.german);
    for (final language in AppLanguage.values) {
      L10n.language = language;
      expect(tr(text, ['x']), contains(AppTerms.appName));
      expect([
        for (final german in englishCatalog.keys)
          if (RegExp('IronLudi|IronQuads').hasMatch(tr(german))) german,
      ], isEmpty);
    }
    expect(AppRoute.indoor.title, 'Indoor Ride');
    expect(AppBackup.fileName, 'Fitness-Coach-Sicherung.json');
    // Was jemand selbst geschrieben hat, bleibt.
    expect(tr('{0} km', ['AIronLudi']), 'AIronLudi km');
  });

  test('Store: Belastung 0–100, der Ring bleibt gleich voll', () {
    final before = strain(measured: 10.5, planned: 20);
    AppTerms.edition = AppEdition.store;
    final after = strain(measured: 10.5, planned: 20);
    expect(after.value, '50');
    expect(after.caption, matches(r'^\+\d+ geplant$'));
    expect(after.fraction, before.fraction);
    expect(after.secondaryFraction, before.secondaryFraction);
    expect(AppTerms.strain(0), '0');
    expect(AppTerms.strain(21), '100');
    expect(AppTerms.strainMaximum, 100);
  });

  test('Store: eigene Namen auch dort, wo der Text fest in einem Enum steht', () {
    AppTerms.edition = AppEdition.store;
    final report = MorningReport.bodyBattery(20, norm: null).note;
    final texts = [
      for (final route in AppRoute.values) ...[route.title, ?route.subtitle],
      for (final widget in HealthWidget.values) widget.title,
      for (final metric in MorningMetric.values) metric.title,
      for (final metric in HealthMetric.values) metric.title,
      for (final category in ExportCategory.values) category.detail,
      for (final kind in CompanionKind.values) ...[kind.label, CompanionSettings(kind: kind).displayName],
      ...(DailyMetrics(day)
            ..bodyBatteryHigh = 80
            ..dayStrain = 12)
          .presentFields,
      ...CoachExport.metrics([DailyMetrics(day)]),
      GearHardness.label(GearHardness.standard),
      report,
    ];
    expect(texts, contains('Energiereserve'));
    expect(texts, contains('Belastung (0–100)'));
    expect(texts, contains('Energiereserve ist niedrig.'));
    expect(texts.where(RegExp('Body.Battery|WHOOP|Zwift|TSS|Daisy|0–21').hasMatch), isEmpty);
  });
}
