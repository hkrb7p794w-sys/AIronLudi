import 'dart:async';
import 'dart:io';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/app/user_session.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/users/user_storage.dart';
import 'package:aironludi/features/activities/activity_parts.dart';
import 'package:aironludi/features/gym/exercise_picker.dart';
import 'package:aironludi/features/health/morning_report_views.dart';
import 'package:aironludi/features/plan/my_week_screen.dart';
import 'package:aironludi/features/record/record_providers.dart';
import 'package:aironludi/features/record/record_ready_view.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/features/routes/route_draw_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/features/settings/users_screen.dart';
import 'package:aironludi/features/training/training_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/location_source.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;
import '../support/fake_track_location.dart';
import '../support/inter_font.dart';
import 'route_planner_screen_test.dart' show FakeDirections, FakePois, FakeRouting, FakeSurface, tapMap;

List<String> _brokenWords(WidgetTester tester, Finder within) {
  final broken = <String>[];
  final texts = find.descendant(of: within, matching: find.byType(RichText));
  for (final paragraph in tester.renderObjectList<RenderParagraph>(texts)) {
    for (final word in RegExp(r'[A-Za-zÄÖÜäöüß]+').allMatches(paragraph.text.toPlainText())) {
      final boxes = paragraph.getBoxesForSelection(TextSelection(baseOffset: word.start, extentOffset: word.end));
      if (boxes.map((box) => box.top.round()).toSet().length > 1) broken.add(word.group(0)!);
    }
  }
  return broken;
}

Future<void> _show(
  WidgetTester tester,
  Widget screen, {
  required double scale,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(720, 1280);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as Widget);
  await tester.pumpAndSettle();
  unawaited(
    Navigator.of(
      tester.element(find.byType(LiquidTabBar)),
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de_DE');
    await loadInter();
  });

  testWidgets('Standortmeldung beim Aufzeichnen: kein Wortbruch auf kleinem Android bei Schrift 1,3', (tester) async {
    final location = FakeTrackLocation();
    await _show(
      tester,
      const RecordScreen(),
      scale: 1.3,
      overrides: [trackLocationProvider.overrideWithValue(location), recordTicksProvider.overrideWithValue(false)],
    );
    location.fail(const LocationProblem('Der Standort lässt sich gerade nicht bestimmen.'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final notice = find.byType(RecordSignalNotice);
    expect(find.descendant(of: notice, matching: find.textContaining('bestimmen')), findsOneWidget);
    expect(_brokenWords(tester, notice), isEmpty);
  });

  testWidgets('Standortmeldung: Der Knopf steht bei Schrift 1,0 neben dem Text', (tester) async {
    final location = FakeTrackLocation();
    await _show(
      tester,
      const RecordScreen(),
      scale: 1,
      overrides: [trackLocationProvider.overrideWithValue(location), recordTicksProvider.overrideWithValue(false)],
    );
    location.fail(const LocationProblem('Der Standort lässt sich gerade nicht bestimmen.'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final notice = find.byType(RecordSignalNotice);
    final text = tester.getRect(find.descendant(of: notice, matching: find.textContaining('bestimmen')));
    final button = tester.getRect(find.descendant(of: notice, matching: find.byType(TextButton)));
    expect(button.left, greaterThanOrEqualTo(text.right));
    expect(_brokenWords(tester, notice), isEmpty);
  });

  for (final scale in [1.0, 1.3]) {
    testWidgets('„Frei planen“: „Sichern“ bleibt bei Schrift $scale ganz', (tester) async {
      await _show(tester, const RouteDrawScreen(), scale: scale);
      final label = find.descendant(of: find.widgetWithText(FilledButton, 'Sichern'), matching: find.byType(RichText));
      final paragraph = tester.renderObject<RenderParagraph>(label.last);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('„Training nachtragen“: Titel und „Sichern“ bei Schrift $scale ungekürzt', (tester) async {
      await _show(tester, const ManualActivityScreen(), scale: scale);
      for (final text in ['Training nachtragen', 'Sichern', 'Abbrechen']) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.text(text), matching: find.byType(RichText)),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: text);
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5),
          reason: text,
        );
      }
    });
  }

  for (final language in AppLanguage.values) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('„Frei planen“: Sportartwahl ohne Wortbruch, ${language.name}, Schrift $scale', (tester) async {
        OsmTiles.cacheDisabled = true;
        await _show(tester, const RouteDrawScreen(), scale: scale);
        L10n.language = language;
        addTearDown(() => L10n.language = AppLanguage.german);
        await tester.tap(find.byTooltip('Sportart und Umgebung'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final choice = find.byType(SegmentedButton<RouteDiscipline>);
        expect(find.descendant(of: choice, matching: find.text(tr('Gehen'))), findsOneWidget);
        expect(_brokenWords(tester, find.byType(BottomSheet)), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final scale in [1.3, 2.0]) {
    testWidgets('„Frei planen“: Die Werte bleiben bei Schrift $scale ganz', (tester) async {
      OsmTiles.cacheDisabled = true;
      await _show(
        tester,
        const RouteDrawScreen(),
        scale: scale,
        overrides: [
          routingBackendProvider.overrideWithValue(FakeRouting()),
          routeSurfaceSourceProvider.overrideWithValue(FakeSurface()),
          routeDirectionsSourceProvider.overrideWithValue(FakeDirections()),
          routePoiSourceProvider.overrideWithValue(FakePois()),
        ],
      );
      await tester.pumpAndSettle();
      await tapMap(tester, offset: const Offset(-60, 0));
      await tapMap(tester, offset: const Offset(60, 20));
      for (final label in ['Distanz', 'Anstieg', 'geschätzt']) {
        final column = find.ancestor(of: find.text(label), matching: find.byType(Column)).first;
        for (final element in find.descendant(of: column, matching: find.byType(RichText)).evaluate()) {
          final paragraph = element.renderObject! as RenderParagraph;
          final text = paragraph.text.toPlainText();
          expect(paragraph.didExceedMaxLines, isFalse, reason: text);
          expect(
            paragraph.size.width,
            greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5),
            reason: text,
          );
        }
      }
      expect(find.text('0 m'), findsNothing);
    });
  }

  testWidgets('Übungsliste bei Schrift 2,0: Das Suchfeld bleibt unter der Kopfzeile', (tester) async {
    await _show(tester, const ExercisePickerScreen(multiple: true), scale: 2);
    final field = tester.getRect(find.byType(TextField));
    final title = tester.getRect(find.byType(NavigationToolbar).last);
    final bar = tester.getRect(find.byType(AppBar).last);
    expect(field.top, greaterThanOrEqualTo(title.bottom - 0.5));
    expect(field.bottom, lessThanOrEqualTo(bar.bottom + 0.5));
  });

  testWidgets('„Training nachtragen“: kein Wortbruch bei Schrift 2,0', (tester) async {
    await _show(tester, const ManualActivityScreen(), scale: 2);
    expect(_brokenWords(tester, find.byType(ManualActivityScreen)), isEmpty);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('Auswertungen: kein Wortbruch in den Kacheln bei Schrift $scale', (tester) async {
      await _show(tester, const TrainingScreen(section: TrainingSection.history), scale: scale);
      final page = find.byType(TrainingScreen).last;
      final settings = ProviderScope.containerOf(tester.element(page)).read(coachSettingsProvider);
      settings.profile = settings.profile.copy()..sports = [TrainingSport.bike];
      await tester.pump();
      final list = find.descendant(of: page, matching: find.byType(Scrollable)).first;
      for (final title in ['Herzfrequenz', 'Leistungskurve', 'Wochenbericht', 'Gewohnheiten']) {
        await tester.scrollUntilVisible(
          find.descendant(of: page, matching: find.text(title)),
          200,
          scrollable: list,
        );
        expect(_brokenWords(tester, page), isEmpty, reason: title);
      }
      final title = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text('Gewohnheiten'), matching: find.byType(RichText)),
      );
      expect(title.textScaler.scale(17), greaterThanOrEqualTo(12));
    });
  }

  testWidgets('Morgenbericht: „Einschätzung“ bleibt bei Schrift 2,0 ganz', (tester) async {
    final report = MorningReport.make(days: const [], today: CalendarDay(2026, 11, 29), sleep: SleepSettings());
    await _show(
      tester,
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(32),
          child: MorningReportHeader(report: report),
        ),
      ),
      scale: 2,
    );
    expect(find.textContaining('Einschätzung'), findsOneWidget);
    expect(_brokenWords(tester, find.byType(MorningReportHeader)), isEmpty);
  });

  testWidgets('Verlauf: Zahl und „bpm“ bleiben zusammen', (tester) async {
    final entry = ActivityFeed.entries(
      activities: [
        GarminActivity(1)
          ..typeKey = 'running'
          ..startLocal = '2026-11-22 09:00:00'
          ..averageHeartRate = 141,
      ],
      gym: const [],
    ).single;
    await _show(tester, Scaffold(body: FeedRow(entry: entry)), scale: 1);
    expect(find.textContaining('141\u00a0bpm'), findsOneWidget);
  });

  testWidgets('Verlauf: kein Wortbruch im Titel „Sonntagsrunde“ bei Schrift 1,3', (tester) async {
    final entry = ActivityFeed.entries(
      activities: [
        GarminActivity(1)
          ..typeKey = 'running'
          ..name = 'Sonntagsrunde'
          ..startLocal = '2026-11-22 09:00:00'
          ..durationSeconds = 3600
          ..distanceMeters = 10000,
      ],
      gym: const [],
    ).single;
    await _show(
      tester,
      Scaffold(
        body: ListView(
          children: [
            FormSection(
              children: [FeedRow(entry: entry, onTap: () {})],
            ),
          ],
        ),
      ),
      scale: 1.3,
    );
    expect(find.text('Sonntagsrunde'), findsOneWidget);
    expect(_brokenWords(tester, find.byType(FeedRow)), isEmpty);
  });

  testWidgets('Übungsliste: kein Wortbruch in „Bankdrücken“ bei Schrift 2,0', (tester) async {
    await _show(tester, const ExercisePickerScreen(multiple: true), scale: 2);
    final row = find.widgetWithText(ExerciseLabel, 'Bankdrücken');
    final list = find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(row, 200, scrollable: list, maxScrolls: 200);
    expect(_brokenWords(tester, row.first), isEmpty);
  });

  testWidgets('„Neuer Benutzer“ zeigt den Fehlertext vollständig', (tester) async {
    final root = Directory.systemTemp.createTempSync('users-error');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = UserDirectoryStore(root.path);
    final session = (await tester.runAsync(
      () async => UserSession(
        directory: await store.load(),
        store: store,
        folders: (documents: root.path, support: root.path, cache: null),
        secrets: (_) => InMemorySecretStore(),
        waitForFrame: () async {},
        open: (_, _) async => ProviderContainer(),
      ),
    ))!;
    await _show(tester, const UsersScreen(), scale: 2, overrides: [userSessionProvider.overrideWithValue(session)]);
    await tester.scrollUntilVisible(find.text('Benutzer hinzufügen'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Benutzer hinzufügen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('username')), '!');
    await tester.pumpAndSettle();
    final problem = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.textContaining('am Anfang ein Buchstabe'), matching: find.byType(RichText)),
    );
    expect(problem.didExceedMaxLines, isFalse);
  });
}
