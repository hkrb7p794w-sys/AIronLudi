// Ich › Wettkämpfe: anlegen, bearbeiten, löschen; Import aus Claude (Entscheidung vom 21.12.2026).
import 'dart:async';

import 'package:aironludi/features/ai/coach_exchange.dart';
import 'package:aironludi/features/settings/races_screen.dart';
import 'package:aironludi/features/settings/settings_sections.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> _open(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('Wettkampf anlegen, bearbeiten und löschen', (tester) async {
    final container = await _open(tester, const RacesScreen());
    expect(find.text('Noch keine weiteren Wettkämpfe'), findsOneWidget);
    await tester.tap(find.byTooltip('Wettkampf hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Neuer Wettkampf'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Stadtlauf');
    await tester.enterText(find.widgetWithText(TextField, 'Zielzeit'), '0:48');
    await tester.pump();
    await tester.tap(find.text('C'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    final race = container.read(coachSettingsProvider).profile.races.single;
    expect(
      (race.name, race.event, race.priority, race.targetMinutes),
      ('Stadtlauf', EnduranceEvent.run10k, RacePriority.c, 48),
    );
    expect(find.text('KOMMENDE'), findsOneWidget);
    expect(find.textContaining('Ziel 48 min'), findsOneWidget);

    // Ungültige Zielzeit sperrt „Sichern“.
    await tester.tap(find.text('Stadtlauf'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Zielzeit'), 'schnell');
    await tester.pump();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Sichern')).onPressed, isNull);
    await _tap(tester, find.text('Wettkampf löschen'));
    expect(container.read(coachSettingsProvider).profile.races, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Import: Wettkämpfe aus Claude landen in der Liste', (tester) async {
    final container = await _open(tester, const CoachImportScreen());
    final year = DateTime.now().year + 1;
    await tester.enterText(
      find.byType(TextField),
      '```ironludi\n{"wettkaempfe": [{"name": "Ironman 70.3 Kraichgau", "datum": "$year-05-30", "art": "70.3", '
      '"prioritaet": "B", "zielzeit": "5:30"}]}\n```',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    expect(find.text('WETTKÄMPFE'), findsOneWidget);
    await _tap(tester, find.text('Auswahl übernehmen'));
    final race = container.read(coachSettingsProvider).profile.races.single;
    expect((race.name, race.event, race.targetMinutes), ('Ironman 70.3 Kraichgau', EnduranceEvent.triMiddle, 330));
    expect(find.text('Wettkämpfe ansehen'), findsOneWidget);
  });

  testWidgets('Art aus dem Namen, Hinweis auf schon hinterlegte Rennen', (tester) async {
    final container = await _open(tester, const RacesScreen());
    final settings = container.read(coachSettingsProvider);
    final date = CalendarDay.today().adding(200);
    settings.profile = settings.profile.copy()
      ..event = EventGoal(name: 'Challenge Almere', date: date, kind: EventKind.triathlon);
    await tester.pumpAndSettle();
    expect(find.text('HAUPTRENNEN'), findsOneWidget);
    expect(find.text('Challenge Almere'), findsOneWidget);
    await tester.tap(find.byTooltip('Wettkampf hinzufügen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Challenge Almere');
    await tester.pumpAndSettle();
    expect(find.text(EnduranceEvent.triMiddle.label), findsOneWidget);
    expect(find.textContaining('ist schon hinterlegt'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Ironman Hamburg');
    await tester.pumpAndSettle();
    expect(find.text(EnduranceEvent.triFull.label), findsOneWidget);
    expect(find.textContaining('ist schon hinterlegt'), findsNothing);
  });

  testWidgets('Saisonplan: Hauptrennen und Marathon oben in der Liste und im Zähler unter Ich', (tester) async {
    final container = await _open(tester, const RacesScreen());
    final settings = container.read(coachSettingsProvider);
    final today = CalendarDay.today();
    settings.season = settings.season.copy()
      ..mainRaceDate = today.adding(200)
      ..marathonDate = today.adding(100);
    settings.profile = UserProfile(
      mode: ProfileMode.season,
      onboardingDone: true,
      races: [RaceEntry(id: 'r1', name: 'Stadtlauf', day: today.adding(30), event: EnduranceEvent.run10k)],
    );
    await tester.pumpAndSettle();
    expect(find.text('HAUPTRENNEN'), findsOneWidget);
    expect(find.text(settings.season.mainRaceName), findsOneWidget);
    expect(find.text('Marathon'), findsOneWidget);
    expect(find.text('100 Tage'), findsOneWidget);
    expect(
      EnduranceGoals.known(settings.profile, settings.season, today: today.adding(-1)).length,
      3,
      reason: 'Zähler „3 geplant“ unter Ich › Profil',
    );
    await tester.tap(find.text('Marathon'));
    await tester.pumpAndSettle();
    expect(find.byType(SeasonSettingsScreen), findsOneWidget);
  });
}
