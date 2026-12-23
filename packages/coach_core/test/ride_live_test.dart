import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const _workout = TrainerWorkout(
  title: 'Schwelle',
  segments: [
    TrainerSegment(seconds: 300, startWatts: 100, endWatts: 180, kind: WorkoutStepKind.warmup),
    TrainerSegment(seconds: 240, startWatts: 250, kind: WorkoutStepKind.interval, label: 'Schwelle (95 %)'),
    TrainerSegment(seconds: 600, startWatts: 130, kind: WorkoutStepKind.recovery, heartRate: (low: 120, high: 135)),
  ],
);

void main() {
  final now = DateTime.utc(2026, 12, 14, 18, 0, 0);

  group('Fahrt auf dem Sperrbildschirm (RideLive)', () {
    test('Workout: Abschnitt mit Ziel, was danach kommt, Uhren und Fortschritt', () {
      final state = RideLive.state(
        now: now,
        elapsed: 400,
        paused: false,
        position: _workout.at(400),
        segments: _workout.segments.length,
        target: 250,
        watts: 247,
        cadence: 91,
        heartRate: 152,
        heartRateZone: 4,
      );
      expect(state.headline, 'Schwelle (95 %) · 250 W');
      expect(state.detail, 'Abschnitt 2 von 3');
      expect(state.next, 'Danach: Erholung · Puls 120–135');
      expect(state.startedAt, now.subtract(const Duration(seconds: 400)));
      // 100 von 240 Sekunden im Abschnitt: Ende in 140 s.
      expect(state.segmentEndsAt, now.add(const Duration(seconds: 140)));
      expect(state.progress, closeTo(400 / 1140, 1e-9));
      expect(state.toChannel(), {
        'headline': 'Schwelle (95 %) · 250 W',
        'detail': 'Abschnitt 2 von 3',
        'next': 'Danach: Erholung · Puls 120–135',
        'elapsed': 400,
        'paused': false,
        'watts': 247,
        'target': 250,
        'cadence': 91,
        'heartRate': 152,
        'heartRateZone': 4,
        'startedAt': now.millisecondsSinceEpoch / 1000 - 400,
        'segmentEndsAt': now.millisecondsSinceEpoch / 1000 + 140,
        'progress': 400 / 1140,
        'fuel': null,
        'symbol': null,
        'badge': null,
        'metrics': isEmpty,
      });

      // Rampe mit Verschiebung durch die Tasten; im letzten Abschnitt kein „Danach“.
      final warmup = RideLive.state(now: now, elapsed: 10, paused: false, position: _workout.at(10), offset: 10);
      expect(warmup.headline, 'Aufwärmen · 110→190 W');
      expect(warmup.next, 'Danach: Schwelle (95 %) · 260 W');
      final last = RideLive.state(now: now, elapsed: 1100, paused: false, position: _workout.at(1100));
      expect(last.next, isNull);
    });

    test('Pause: keine laufenden Uhren, Fahrzeit bleibt stehen', () {
      final state = RideLive.state(now: now, elapsed: 400, paused: true, position: _workout.at(400));
      expect(state.paused, isTrue);
      expect(state.startedAt, isNull);
      expect(state.segmentEndsAt, isNull);
      expect(state.elapsed, 400);
    });

    test('Strecke ohne Workout: Steigung und Kilometer; freie Fahrt und FTP-Test', () {
      final route = RideLive.state(
        now: now,
        elapsed: 1800,
        paused: false,
        meters: 12_437,
        totalMeters: 42_000,
        grade: 5.24,
      );
      expect(route.headline, '5,2 % Steigung');
      expect(route.detail, '12,4 von 42,0 km');
      expect(route.segmentEndsAt, isNull);
      expect(route.progress, closeTo(12_437 / 42_000, 1e-9));
      expect(RideLive.state(now: now, elapsed: 1, paused: false, grade: -3).headline, '3 % Gefälle');
      expect(RideLive.state(now: now, elapsed: 1, paused: false, grade: 0.3).headline, 'Flach');

      // Workout auf einer Strecke: Abschnitt oben, Kilometer darunter.
      final both = RideLive.state(
        now: now,
        elapsed: 400,
        paused: false,
        position: _workout.at(400),
        meters: 5000,
        totalMeters: 20_000,
        grade: 2,
      );
      expect(both.headline, 'Schwelle (95 %) · 250 W');
      expect(both.detail, '5,0 von 20,0 km');
      expect(both.progress, 0.25);

      final free = RideLive.state(now: now, elapsed: 3725, paused: false, meters: 30_000, totalSeconds: 5400);
      expect(free.headline, 'Freie Fahrt');
      expect(free.detail, '30,0 km');
      expect(free.progress, closeTo(3725 / 5400, 1e-9));
      expect(RideLive.state(now: now, elapsed: 3725, paused: false, meters: 30_000).detail, '30,0 km');
      expect(
        RideLive.state(now: now, elapsed: 60, paused: false, label: 'FTP-Test · 150 W').headline,
        'FTP-Test · 150 W',
      );
      expect(RideLive.clock(3725), '1:02:05');
      expect(RideLive.clock(65), '1:05');
    });

    test('Drosselung: Abschnitt, Pause und Verpflegung sofort, Watt höchstens alle 5 s', () {
      final throttle = RideLiveThrottle();
      RideLiveState at(int elapsed, {int watts = 250, bool paused = false, String? fuel, int extraMs = 0}) =>
          RideLive.state(
            now: now.add(Duration(seconds: elapsed, milliseconds: extraMs)),
            elapsed: elapsed,
            paused: paused,
            position: _workout.at(elapsed),
            watts: watts,
            fuel: fuel,
          );
      DateTime time(int second) => now.add(Duration(seconds: second));

      expect(throttle.next(at(400), now: time(400)), isNotNull);
      // Eine Sekunde später, andere Watt, Uhren nur um Bruchteile verschoben: warten.
      expect(throttle.next(at(401, watts: 262, extraMs: 300), now: time(401)), isNull);
      expect(throttle.next(at(404, watts: 262), now: time(404)), isNull);
      // Nach 5 s geht der neue Stand.
      expect(throttle.next(at(405, watts: 262), now: time(405))?.watts, 262);
      // Neuer Abschnitt sofort.
      expect(throttle.next(at(540), now: time(406))?.headline, 'Erholung · Puls 120–135');
      // Verpflegung fällig: sofort.
      expect(throttle.next(at(541, fuel: '1 × Gel'), now: time(407))?.fuel, '1 × Gel');
      // Pause sofort.
      expect(throttle.next(at(541, paused: true, fuel: '1 × Gel'), now: time(408))?.paused, isTrue);
      // Gleicher Stand: nichts.
      expect(throttle.next(at(541, paused: true, fuel: '1 × Gel'), now: time(420)), isNull);
      throttle.reset();
      expect(throttle.sent, isNull);
      expect(throttle.next(at(541), now: time(421)), isNotNull);
    });
  });
}
