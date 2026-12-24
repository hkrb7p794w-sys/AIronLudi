import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

const _third = TrackLap(
  number: 3,
  meters: 1000,
  seconds: 332,
  totalMeters: 3000,
  totalSeconds: 1000,
  averageHeartRate: 148,
);

void main() {
  group('Ansage je Runde', () {
    test('Laufen: Kilometer, Pace und Gesamtzeit; Puls und Durchschnitt nach Wahl', () {
      const event = TrackLapEvent(_third, _third);
      expect(
        TrackCues.lap(event, sport: TrackSport.run, fields: TrackSettings.defaultFields).speech,
        'Kilometer 3. Pace 5 Minuten 32 Sekunden. Gesamtzeit 16 Minuten 40 Sekunden.',
      );
      final all = TrackCues.lap(event, sport: TrackSport.run, fields: TrackCueField.values.toSet()).speech!;
      expect(all, contains('Durchschnitt Pace 5 Minuten 33 Sekunden'));
      expect(all, endsWith('Puls 148.'));
      expect(TrackCues.lap(event, sport: TrackSport.run, fields: const {}).speech, 'Kilometer 3.');
    });

    test('Rad: Strecke und Tempo', () {
      const lap = TrackLap(number: 2, meters: 5000, seconds: 657, totalMeters: 10000, totalSeconds: 1300);
      final speech = TrackCues.lap(
        const TrackLapEvent(lap, lap),
        sport: TrackSport.bike,
        fields: const {TrackCueField.lapPace},
      ).speech;
      expect(speech, 'Kilometer 10. Tempo 27,4 Kilometer pro Stunde.');
    });

    test('Runde von Hand: Nummer, Strecke und Rundenzeit', () {
      const lap = TrackLap(number: 4, meters: 400, seconds: 95, totalMeters: 3400, totalSeconds: 1095, manual: true);
      expect(
        TrackCues.lap(const TrackLapEvent(lap, lap), sport: TrackSport.run, fields: const {}).speech,
        'Runde 4: 400 Meter. Rundenzeit 1 Minute 35 Sekunden.',
      );
    });
  });

  test('Ansagen nach Zeit und zum Ziel kommen genau einmal', () {
    final tracker = TrackCueTracker(minutes: 10, goal: const TrackGoal.distance(5000));
    List<String?> at(int seconds, double meters) => [
      for (final cue in tracker.update(
        seconds: seconds,
        meters: meters,
        time: (seconds) => TrackCues.time(seconds: seconds, meters: meters, sport: TrackSport.run, fields: const {}),
      ))
        cue.speech,
    ];
    expect(at(599, 1800), isEmpty);
    expect(at(600, 1800), ['10 Minuten. 1,8 Kilometer.']);
    expect(at(601, 1803), isEmpty);
    expect(at(840, 2500), ['Die Hälfte ist geschafft.']);
    expect(at(841, 2503), isEmpty);
    expect(at(1700, 5001), ['20 Minuten. 5 Kilometer.', 'Ziel erreicht. Stark!']);
    expect(at(1701, 5003), isEmpty);
  });

  test('Anzeige: Pace, Tempo, Kilometer und Zeit', () {
    expect(TrackFormat.paceText(TrackSport.run, 1000 / 332), '5:32 /km');
    expect(TrackFormat.pace(TrackSport.run, 0), '–');
    expect(TrackFormat.pace(TrackSport.run, null), '–');
    expect(TrackFormat.paceText(TrackSport.bike, 7.6), '27,4 km/h');
    // Abgerundet: Ein Kilometer steht erst da, wenn er voll ist.
    expect(TrackFormat.kilometers(999.9), '0,99');
    expect(TrackFormat.kilometers(1000), '1,00');
    expect(TrackFormat.clock(3909), '1:05:09');
    expect(TrackFormat.clock(309), '5:09');
    expect(TrackFormat.lapLength(0), 'Aus');
    expect(TrackFormat.lapLength(500), '500 m');
    expect(TrackFormat.lapLength(5000), '5 km');
  });

  group('Einstellungen', () {
    test('Vorgaben: Laufen je Kilometer, Rad je fünf Kilometer', () {
      const settings = TrackSettings();
      expect(settings.lapMeters(TrackSport.run), 1000);
      expect(settings.lapMeters(TrackSport.bike), 5000);
      expect(settings.withLap(TrackSport.run, 0).lapMeters(TrackSport.run), isNull);
    });

    test('Überstehen das Speichern', () {
      final settings = const TrackSettings()
          .withLap(TrackSport.bike, 10000)
          .withLap(TrackSport.run, 0)
          .copyWith(
            sport: TrackSport.bike,
            voice: false,
            cueMinutes: () => 15,
            fields: {TrackCueField.heartRate},
            autoPause: false,
            keepScreenOn: true,
            liveActivity: false,
          );
      final decoded = TrackSettings.fromJson(settings.toJson());
      expect(decoded.toJson(), settings.toJson());
      expect(decoded.lapMeters(TrackSport.bike), 10000);
      expect(decoded.lapMeters(TrackSport.run), isNull);
      expect(settings.copyWith(cueMinutes: () => null).cueMinutes, isNull);
    });

    test('Unbekanntes fällt auf die Vorgabe zurück', () {
      final decoded = TrackSettings.fromJson({
        'sport': 'schwimmen',
        'laps': {'run': 123, 'bike': 'x'},
        'cueMinutes': 7,
        'voice': 'ja',
      });
      expect(decoded.toJson(), const TrackSettings().toJson());
      expect(TrackSettings.fromJson(null).toJson(), const TrackSettings().toJson());
    });
  });

  test('Sperrbildschirm: Strecke, Pace, Ziel und Pause', () {
    final start = DateTime.utc(2026, 12, 23, 7);
    TrackFix fix(int second) => TrackFix(
      time: start.add(Duration(seconds: second)),
      latitude: 48 + second * 2.5 / 111195,
      longitude: 11,
      accuracy: 5,
      speed: 2.5,
    );
    final recorder = TrackRecorder(sport: TrackSport.run, lapMeters: 1000);
    expect(TrackLive.state(recorder, now: start), isNull);
    recorder.start(start, from: fix(0));
    for (var second = 1; second <= 500; second++) {
      final now = start.add(Duration(seconds: second));
      recorder
        ..addFix(fix(second), now: now)
        ..tick(now);
    }
    final now = start.add(const Duration(seconds: 500));
    final live = TrackLive.state(recorder, now: now, goalProgress: 0.25, navigation: 'In 200 m: Links abbiegen')!;
    expect(live.headline, matches(RegExp(r'^1,2\d km$')));
    expect(live.detail, startsWith('Runde 2 · 0,2'));
    expect(live.next, 'In 200 m: Links abbiegen');
    expect(live.badge, 'Lauf');
    expect(live.symbol, 'figure.run');
    expect(live.startedAt, start);
    expect(live.metrics.map((metric) => metric.caption), ['Jetzt /km', 'Schnitt /km', 'Runde /km']);
    expect(live.metrics[1].value, '6:40');
    expect(live.toChannel()['metrics'], hasLength(3));
    // Eine neue Entfernung zum Abbiegen allein ist keine Änderung, die sofort raus muss; eine Pause schon.
    final nearer = TrackLive.state(recorder, now: now, goalProgress: 0.25, navigation: 'In 190 m: Links abbiegen')!;
    expect(nearer.differsMarkedly(live), isFalse);
    recorder.pause(now);
    final paused = TrackLive.state(recorder, now: now, goalProgress: 0.25)!;
    expect(paused.paused, isTrue);
    expect(paused.startedAt, isNull);
    expect(paused.elapsed, 500);
    expect(paused.differsMarkedly(live), isTrue);
  });
}
