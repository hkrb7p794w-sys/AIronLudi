// Route folgen mit Sprachnavigation: Hinweis oben mit Entfernung, Ansagen in Stufen, abschaltbar.
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/features/routes/follow_route_screen.dart';
import 'package:aironludi/features/routes/route_parts.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/routing/routing_providers.dart';
import 'package:aironludi/services/trainer/ride_voice.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'route_planner_screen_test.dart' show FakeDirections, FakeLocation, FakePois;

const start = GeoPoint(52.52, 13.405);

/// 1 km nach Norden, Punkte alle 50 m.
final route = PlannedRoute(
  id: 'r',
  username: 'anna',
  name: 'Runde',
  request: const RouteRequest(
    discipline: RouteDiscipline.roadBike,
    shape: RouteShape.toDestination,
    start: start,
    distanceMeters: 1000,
  ),
  variant: RouteVariant.balanced,
  points: [for (var index = 0; index <= 20; index++) Geo.destination(start, 0, index * 50.0)],
  engine: 'Test',
  createdAt: DateTime.utc(2026, 12, 22),
);

void main() {
  testWidgets('Hinweis mit Entfernung, Ansagen in Stufen, Ansagen abschaltbar', (tester) async {
    OsmTiles.cacheDisabled = true;
    final location = FakeLocation();
    final voice = FakeRideVoice();
    final db = CoachDatabase(NativeDatabase.memory());
    addTearDown(() => tester.runAsync(db.close));
    final settings = CoachSettings((await tester.runAsync(() => SettingsStore.open(db)))!);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coachSettingsProvider.overrideWith((ref) => settings),
          locationSourceProvider.overrideWithValue(location),
          routeDirectionsSourceProvider.overrideWithValue(FakeDirections()),
          routePoiSourceProvider.overrideWithValue(FakePois()),
          rideVoiceProvider.overrideWithValue(voice),
          screenAwakeProvider.overrideWithValue((_) async {}),
        ],
        child: MaterialApp(home: FollowRouteScreen(route: route)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    Finder inBanner(String text) => find.descendant(of: find.byType(ManeuverBanner), matching: find.text(text));

    Future<void> moveTo(double meters) async {
      location.positions.add(Geo.destination(start, 0, meters));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    await moveTo(0);
    expect(voice.played.map((cue) => cue.speech), [
      'Navigation gestartet.',
      'In 200 Metern links abbiegen auf Waldweg.',
    ]);
    expect(find.byType(ManeuverBanner), findsOneWidget);
    expect(inBanner('200 m'), findsOneWidget);
    expect(inBanner('Links abbiegen auf Waldweg'), findsOneWidget);
    expect(find.byIcon(Icons.turn_left), findsOneWidget);

    await moveTo(100);
    expect(voice.played.last.speech, 'In 100 Metern links abbiegen auf Waldweg.');
    expect(inBanner('100 m'), findsOneWidget);

    // Ansagen aus: der Hinweis bleibt, gesprochen wird nichts mehr.
    await tester.tap(find.byTooltip('Ansagen aus'));
    await tester.pump();
    final spoken = voice.played.length;
    await moveTo(190);
    expect(voice.played.length, spoken);
    expect(inBanner('10 m'), findsOneWidget);

    // Nach dem Abbiegen: geradeaus bis zum Ziel.
    await moveTo(400);
    expect(inBanner('Geradeaus bis zum Ziel'), findsOneWidget);
  });

  for (final reminders in [true, false]) {
    testWidgets('Ohne Position wieder geschlossen, Mitteilungen ${reminders ? 'an' : 'aus'}: kein Fehler', (
      tester,
    ) async {
      OsmTiles.cacheDisabled = true;
      final location = FakeLocation();
      final db = CoachDatabase(NativeDatabase.memory());
      addTearDown(() => tester.runAsync(db.close));
      final settings = CoachSettings((await tester.runAsync(() => SettingsStore.open(db)))!);
      settings.reminders = ReminderSettings()
        ..offRoute = reminders
        ..routeArrival = reminders;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coachSettingsProvider.overrideWith((ref) => settings),
            locationSourceProvider.overrideWithValue(location),
            routeDirectionsSourceProvider.overrideWithValue(FakeDirections()),
            routePoiSourceProvider.overrideWithValue(FakePois()),
            rideVoiceProvider.overrideWithValue(FakeRideVoice()),
            screenAwakeProvider.overrideWithValue((_) async {}),
          ],
          child: MaterialApp(home: FollowRouteScreen(route: route)),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
      expect(location.positions.hasListener, isFalse);
    });
  }
}
