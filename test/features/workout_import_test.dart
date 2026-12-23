// Zwift-Workouts (.zwo) importieren (Auftrag vom 14.12.2026, Punkt 2): über „Workout-Datei importieren“ unter
// „Eigene Workouts“ oder als Datei von außen („Öffnen in“, „Teilen › AIronLudi“).
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/indoor/custom_workout_screens.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/features/indoor/indoor_route_detail_screen.dart';
import 'package:aironludi/features/indoor/workout_import.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/files/incoming_files.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../app_test.dart' show app;
import '../support/fake_heart_rate_transport.dart';
import '../support/fake_trainer_transport.dart';
import '../support/memory_indoor_route_store.dart';

/// Selbst geschriebenes Beispiel: Aufwärmen, 4 × 4 min, Ausklang, dazu ein freies Stück.
const _zwo = '''<workout_file>
  <name>Vier mal vier</name>
  <sportType>bike</sportType>
  <workout>
    <Warmup Duration="600" PowerLow="0.5" PowerHigh="0.75"/>
    <IntervalsT Repeat="4" OnDuration="240" OffDuration="180" OnPower="1.1" OffPower="0.5"/>
    <FreeRide Duration="300"/>
    <Cooldown Duration="300" PowerLow="0.6" PowerHigh="0.4"/>
  </workout>
</workout_file>''';

void main() {
  late FakeIncomingFiles files;
  late MemoryIndoorRouteStore store;
  late Directory temp;

  setUp(() {
    OsmTiles.cacheDisabled = true;
    files = FakeIncomingFiles();
    temp = Directory.systemTemp.createTempSync('aironludi-zwo-');
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<ProviderContainer> open(WidgetTester tester) async {
    store = MemoryIndoorRouteStore();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final root = await tester.runAsync(
      () => app(
        onboarded: true,
        overrides: [
          trainerTransportProvider.overrideWithValue(FakeTrainerTransport()..services['T1'] = {Ftms.service}),
          heartRateTransportProvider.overrideWithValue(FakeHeartRateTransport()),
          indoorRouteStoreProvider.overrideWithValue(store),
          incomingFilesProvider.overrideWithValue(files),
        ],
      ),
    ) as UncontrolledProviderScope;
    final container = root.container;
    container
        .read(settingsStoreProvider)
        .setJson(SettingsKeys.trainerDevice, const PairedTrainerDevice(id: 'T1', name: 'D100').toJson())
        .ignore();
    await tester.pumpWidget(root);
    await settle(tester);
    return container;
  }

  Future<void> openWorkouts(WidgetTester tester, Future<PickedWorkoutFile?> Function() pick) async {
    Navigator.of(tester.element(find.byType(LiquidTabBar)))
        .push(MaterialPageRoute<void>(builder: (_) => CustomWorkoutsScreen(pickFile: pick)));
    await tester.pumpAndSettle();
  }

  testWidgets('Importieren: Workout gespeichert, Hinweise zu Unterschieden, öffnet zum Ansehen', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await openWorkouts(tester, () async => (name: 'vier.zwo', bytes: utf8.encode(_zwo)));
    expect(find.byKey(const ValueKey('quads:workout-import')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.tap(find.byKey(const ValueKey('quads:workout-import')));
    await tester.pumpAndSettle();
    final workout = container.read(customWorkoutsProvider).single;
    expect(workout.title, 'Vier mal vier');
    expect(workout.blocks[1].repeat, 4);
    expect(workout.totalSeconds, 600 + 4 * 420 + 300 + 300);
    expect(
      find.text('„Vier mal vier“ unter „Eigene Workouts“ gespeichert. Freies Fahren wird zu 50 % FTP.'),
      findsOneWidget,
    );
    expect(find.byType(CustomWorkoutEditorScreen), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Importieren: kaputte Datei oder Lauf-Workout – Hinweis, nichts gespeichert', (tester) async {
    final container = await open(tester);
    await openWorkouts(tester, () async => (name: 'route.gpx', bytes: utf8.encode('<gpx></gpx>')));
    await tester.tap(find.byKey(const ValueKey('quads:workout-import')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Workout nicht importiert. Keine Zwift-Workout-Datei. Wähle ein Rad-Workout als .zwo, .erg, .mrc oder .fit.',
      ),
      findsOneWidget,
    );
    expect(container.read(customWorkoutsProvider), isEmpty);
    expect(find.byType(CustomWorkoutEditorScreen), findsNothing);
  });

  testWidgets('Datei von außen: .zwo unter „Eigene Workouts“, keine Strecke, Kopie gelöscht', (tester) async {
    final container = await open(tester);
    final folder = Directory(p.join(temp.path, 'incoming', 'f1'))..createSync(recursive: true);
    final file = File(p.join(folder.path, 'vier.zwo'))..writeAsStringSync(_zwo);
    files.arrive((path: file.path, name: 'vier.zwo'));
    await settle(tester);

    expect(container.read(customWorkoutsProvider).single.title, 'Vier mal vier');
    expect(store.routes, isEmpty);
    expect(find.textContaining('„Vier mal vier“ unter „Eigene Workouts“ gespeichert'), findsOneWidget);
    expect(find.byType(IndoorRouteDetailScreen), findsNothing);
    expect(folder.existsSync(), isFalse);
  });

  testWidgets('Datei von außen: .mrc unter „Eigene Workouts“', (tester) async {
    final container = await open(tester);
    final folder = Directory(p.join(temp.path, 'incoming', 'f2'))..createSync(recursive: true);
    final file = File(p.join(folder.path, 'block.mrc'))
      ..writeAsStringSync(
        '[COURSE HEADER]\nDESCRIPTION = Zwei mal zehn\nMINUTES PERCENT\n[END COURSE HEADER]\n'
        '[COURSE DATA]\n0 50\n5 50\n5 90\n15 90\n[END COURSE DATA]\n',
      );
    files.arrive((path: file.path, name: 'block.mrc'));
    await settle(tester);
    expect(container.read(customWorkoutsProvider).single.title, 'Zwei mal zehn');
    expect(store.routes, isEmpty);
    expect(folder.existsSync(), isFalse);
  });

  testWidgets('Als Text schreiben: Beispiel, Vorschau, Fehler mit Zeile, weiter zum Sichern', (tester) async {
    final semantics = tester.ensureSemantics();
    final container = await open(tester);
    await openWorkouts(tester, () async => null);
    await tester.tap(find.byKey(const ValueKey('quads:workout-text')));
    await tester.pumpAndSettle();
    TextButton next() => tester.widget<TextButton>(find.byKey(const ValueKey('quads:text-weiter')));
    expect(next().onPressed, isNull);
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.enterText(find.byKey(const ValueKey('quads:text-eingabe')), '10 min 60 %\n5 min');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quads:text-summe')), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:text-fehler:2')), findsOneWidget);
    expect(next().onPressed, isNull);
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.enterText(find.byKey(const ValueKey('quads:text-eingabe')), '');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:text-beispiel')));
    await tester.pumpAndSettle();
    expect(next().onPressed, isNotNull);
    // Zurück fragt nach, damit der Text nicht verloren geht.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Text verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quads:text-weiter')));
    await tester.pumpAndSettle();
    expect(find.byType(CustomWorkoutEditorScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quads:workout-sichern')));
    await tester.pumpAndSettle();
    final workout = container.read(customWorkoutsProvider).single;
    expect(workout.title, 'Schwelle 3 × 8');
    expect(workout.blocks[1].repeat, 3);
    expect(tester.takeException(), isNull);

    // Verwerfen verlässt die Seite.
    await tester.tap(find.byKey(const ValueKey('quads:workout-text')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quads:text-eingabe')), 'x');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomWorkoutsScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('quads:text-eingabe')), findsNothing);
    semantics.dispose();
  });
}
