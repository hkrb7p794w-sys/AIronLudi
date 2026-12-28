import 'dart:async';
import 'dart:io';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/app/user_session.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/users/user_storage.dart';
import 'package:aironludi/features/activities/activity_parts.dart';
import 'package:aironludi/features/gym/exercise_picker.dart';
import 'package:aironludi/features/record/record_providers.dart';
import 'package:aironludi/features/record/record_ready_view.dart';
import 'package:aironludi/features/record/record_screen.dart';
import 'package:aironludi/features/settings/users_screen.dart';
import 'package:aironludi/services/routing/location_source.dart';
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
