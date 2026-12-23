// Saisonplan: Zeitrahmen fürs Schwimmen, Zwift-Bibliothek, KI-Anpassungen (Export/Import) und automatische
// Übertragung an Uhr und Zwift (Entscheidung vom 08.12.2026, docs/decisions.md).
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

SeasonSchedule loadSchedule() => SeasonSchedule.load(File('assets/season-plan.json').readAsStringSync())!;

GarminActivity activity(int id, String typeKey, CalendarDay on, {double km = 2}) => GarminActivity(id)
  ..typeKey = typeKey
  ..startLocal = '${on.iso} 07:00:00'
  ..distanceMeters = km * 1000
  ..durationSeconds = 2400;

void main() {
  final schedule = loadSchedule();
  final config = SeasonConfig.standard;
  PlanWeek week(String monday) => schedule.weeks.firstWhere((week) => week.w == monday);

  group('Zeitrahmen Schwimmen', () {
    test('Rahmen je Phase, Entlastungswochen 80 %', () {
      expect(SwimBudget.minutes(week('2026-10-19')), 50); // Grundlage
      expect(SwimBudget.minutes(week('2027-01-11')), 45); // Marathon-Aufbau
      expect(SwimBudget.minutes(week('2027-02-22')), 35); // Entlastungswoche (45 × 0,8 = 36 → 35)
      expect(SwimBudget.minutes(week('2027-05-31')), 60); // Almere-Aufbau
    });

    test('Dauer aus der CSS: Zone 2 fürs Ein- und Ausschwimmen, Ziel in der Mitte des Bands', () {
      const steps = [
        SwimStep(t: 'warmup', m: 200),
        SwimStep(
          t: 'rep',
          n: 10,
          steps: [
            SwimStep(t: 'int', m: 100, lo: 0, hi: 2),
            SwimStep(t: 'rest', s: 15),
          ],
        ),
      ];
      final warmup = 2 * 130 / ((0.86 + 0.92) / 2);
      expect(SwimEstimate.seconds(steps, css: 130), closeTo(warmup + 10 * (131 + 15), 1));
      expect(SwimEstimate.meters(steps), 1200);
    });

    test('Lange Einheiten werden stufenweise gekürzt, Tests und kurze bleiben', () {
      // CSS 400er (57 min): 4×400 → 3×300 m statt 2×400 m, passt in 45 min.
      final long = week('2027-03-15');
      final fit = SwimBudget.fit(long.ss!, css: 130, budgetMinutes: SwimBudget.minutes(long));
      expect(fit.minutesBefore, greaterThan(55));
      expect(fit.minutesAfter, lessThanOrEqualTo(45));
      expect(fit.changes, ['4×400 m → 3×300 m']);
      // Warm-up, Technik und Ausschwimmen unverändert.
      expect(fit.steps.first, same(long.ss!.first));
      expect(fit.steps.last, same(long.ss!.last));
      // CSS-Test bleibt, auch wenn er länger wäre.
      final cssTest = week('2027-03-22');
      expect(SwimBudget.fit(cssTest.ss!, css: 200, budgetMinutes: 20).changed, isFalse);
      // Passt schon: unverändert.
      final short = week('2027-02-15');
      expect(SwimBudget.fit(short.ss!, css: 130, budgetMinutes: 45).changed, isFalse);
    });

    test('Ohne Ziel-Tempo zählt der ganze Hauptteil, Technik bleibt am längsten', () {
      final deload = week('2027-02-22');
      final fit = SwimBudget.fit(deload.ss!, css: 130, budgetMinutes: 35);
      expect(fit.minutesAfter, lessThanOrEqualTo(35));
      expect(fit.changes, contains('400 m → 200 m (3×)'));
      expect(fit.changes, contains('8×50 m → 6×50 m'));
    });

    test('Wirksamer Plan: gekürzt mit Hinweis, abschaltbar', () {
      final effective = SeasonPlanRules.apply(schedule, config: config, settings: SeasonPlanSettings());
      final changed = effective.weeks.firstWhere((week) => week.w == '2027-03-15');
      expect(changed.s, startsWith('CSS 400er: '));
      expect(changed.s, contains('3×300 m @ §S+3§–§S+4§ /100 m'));
      expect(changed.sm, 1600);
      final unit = effective.units(changed, config: config).firstWhere((unit) => unit.kind == PlannedUnitKind.swim);
      expect(unit.adjustment, startsWith('Gekürzt auf den Zeitrahmen der Phase (45 min, vorher ≈ 57 min)'));
      expect(unit.swimSteps, changed.ss);
      final off = SeasonPlanRules.apply(schedule, config: config, settings: SeasonPlanSettings(limitSwim: false));
      expect(identical(off, schedule), isTrue);
      // Kein Schwimmen im ganzen Plan über dem Rahmen (Tests ausgenommen).
      for (final week in effective.weeks) {
        final steps = week.ss;
        if (steps == null || SwimBudget.isTest(steps)) continue;
        expect(
          SwimEstimate.minutes(steps, css: config.cssSecondsPer100m),
          lessThanOrEqualTo(SwimBudget.minutes(week)),
          reason: week.w,
        );
      }
    });
  });

  group('Zwift-Bibliothek', () {
    test('Dauer wie im Plantext', () {
      const expected = {
        'Z01': 55,
        'Z02': 60,
        'Z03': 65,
        'Z04': 60,
        'Z05': 75,
        'Z06': 65,
        'Z07': 60,
        'Z08': 50,
        'Z09': 60,
        'Z10': 85,
        'Z11': 85,
        'Z12': 90,
        'Z13': 90,
        'Z14': 35,
        'Z15': 125,
      };
      for (final workout in schedule.zw) {
        if (workout.c == ZwiftLibrary.ramp) {
          expect(ZwiftLibrary.blocks(workout.c), isNull);
          continue;
        }
        expect(BikeWorkouts.minutes(ZwiftLibrary.blocks(workout.c)!), expected[workout.c], reason: workout.c);
      }
    });

    test('Leistung wie im Plantext', () {
      expect(BikeWorkouts.maxPower(ZwiftLibrary.blocks('Z07')!), 1.0);
      expect(BikeWorkouts.maxPower(ZwiftLibrary.blocks('Z09')!), 1.15);
      expect(BikeWorkouts.minutesAbove(ZwiftLibrary.blocks('Z01')!, 0.88), 30);
      expect(BikeWorkouts.minutesAbove(ZwiftLibrary.blocks('Z13')!, 0.88), 0);
    });

    test('Zwift-Datei mit FTP: genaue Anteile, Trittfrequenz, Ausrollen fallend', () {
      final workout = BikeWorkouts.workout(ZwiftLibrary.blocks('Z04')!, title: 'Z04 Z2 und Kadenz', ftp: 178);
      final xml = ZwiftWorkoutFile.xml(workout, ftpWatts: 178);
      expect(xml, contains('<Warmup Duration="600" PowerLow="0.50" PowerHigh="0.75"/>'));
      expect(
        xml,
        contains(
          '<IntervalsT Repeat="4" OnDuration="540" OffDuration="60" OnPower="0.68" OffPower="0.68" CadenceResting="105"/>',
        ),
      );
      expect(xml, contains('<Cooldown Duration="300" PowerLow="0.65" PowerHigh="0.45"/>'));
      expect(workout.minutes, 60);
    });

    test('Eigene Abschnitte aus der KI-Antwort', () {
      final blocks = listStrict(
        jsonDecode(
          '[{"art": "warmup", "min": 10, "ftp": 0.5, "ftp_bis": 0.75}, {"n": 4, "schritte": '
          '[{"min": 8, "ftp": 88, "ftp_bis": 92}, {"art": "erholung", "min": 4, "ftp": 0.55}]}, '
          '{"art": "ausklang", "min": 5, "ftp": 0.65, "ftp_bis": 0.45}]',
        ),
        BikeBlock.fromJson,
      )!;
      expect(BikeWorkouts.minutes(blocks), 63);
      expect(BikeWorkouts.minutesAbove(blocks, 0.88), 32);
      final cooldown = blocks.last as BikeStep;
      expect((cooldown.low, cooldown.high), (0.45, 0.65));
      expect(BikeText.summary(blocks), contains('4×(8 min @ §W88§–§W92§ W, 4 min locker)'));
    });
  });

  group('KI-Anpassungen', () {
    final today = CalendarDay(2027, 1, 5);
    SeasonExchange exchange([SeasonPlanSettings? settings]) =>
        SeasonExchange(base: schedule, config: config, settings: settings ?? SeasonPlanSettings(), today: today);
    final season = UserProfile(mode: ProfileMode.season);

    ImportPreview preview(String changes, {SeasonExchange? with_, UserProfile? profile}) => CoachImport.preview(
      '```ironludi\n{"modell": "Claude", "saisonplan": {"aenderungen": [$changes]}}\n```',
      profile: profile ?? season,
      equipment: Equipment.gym,
      custom: [],
      season: with_ ?? exchange(),
      now: DateTime(2027, 1, 5, 12),
    );

    test('Schwimmen: neue Schritte, im Rahmen', () {
      final result = preview(
        '{"woche": "2027-01-11", "einheit": "schwimmen", "titel": "CSS 10×100", "begruendung": "Kürzer, '
        'dafür öfter", "schritte": [{"t": "warmup", "m": 200}, {"t": "rep", "n": 10, "steps": [{"t": "int", '
        '"m": 100, "lo": 0, "hi": 0}, {"t": "rest", "s": 15}]}, {"t": "cool", "m": 200}]}',
      );
      expect(result.corrections, isEmpty);
      final proposal = result.seasonChanges.single;
      expect(proposal.change.kind, PlannedUnitKind.swim);
      expect(proposal.change.title, 'CSS 10×100');
      expect(proposal.change.model, 'Claude');
      expect(proposal.after, contains('10×100 m @ 2:10 /100 m'));
      expect(proposal.after, contains('(1400 m, ≈ 34 min)'));
      expect(proposal.before, startsWith('CSS 200er'));
      expect(proposal.notes, isEmpty);
      expect(proposal.label, '11.01.2027 · ${PlannedUnitKind.swim.label}');
    });

    test('Schwimmen: zu lang wird auf den Rahmen gekürzt', () {
      final result = preview(
        '{"woche": "18.01.2027", "einheit": "swim", "schritte": [{"t": "warmup", "m": 200}, {"t": "rep", "n": 24, '
        '"steps": [{"t": "int", "m": 100, "lo": 0, "hi": 0}, {"t": "rest", "s": 15}]}, {"t": "cool", "m": 200}]}',
      );
      final proposal = result.seasonChanges.single;
      expect(proposal.change.week, '2027-01-18');
      expect(proposal.notes.single, startsWith('Auf den Zeitrahmen der Phase gekürzt (45 min)'));
      expect(SwimEstimate.minutes(proposal.change.swim!, css: 130), lessThanOrEqualTo(45));
    });

    test('Rad: Zwift-Kürzel oder eigene Schritte mit Grenzen', () {
      final result = preview(
        '{"woche": "2027-01-11", "einheit": "rad", "zwift": "z07", "begruendung": "Schwelle statt Sweet Spot"}, '
        '{"woche": "2027-01-18", "einheit": "zwift", "zwift": "Z99"}, '
        '{"woche": "2027-01-25", "einheit": "rad", "titel": "Zu hart", "schritte": [{"art": "warmup", "min": 10, '
        '"ftp": 0.5, "ftp_bis": 0.7}, {"n": 4, "schritte": [{"min": 12, "ftp": 1.0}, {"art": "erholung", "min": 4, '
        '"ftp": 0.5}]}]}',
      );
      final proposal = result.seasonChanges.single;
      expect(proposal.change.zwiftCode, 'Z07');
      expect(proposal.change.title, 'Z07 Schwelle 3×10');
      expect(proposal.after, contains('174 W'));
      expect(result.corrections, hasLength(2));
      expect(result.corrections.first, contains('Z99 unbekannt'));
      expect(result.corrections.last, contains('Höchstens 40 min an oder über der Schwelle'));
    });

    test('Laufen: Platzhalter, Tempo-Grenze, Umfang höchstens +25 %, Longrun höchstens +10 %', () {
      final result = preview(
        '{"woche": "2027-01-18", "einheit": "qualitaet", "titel": "Schwelle 3×3 km", "text": "3×3 km @ §T§ /km, 2 min Trab"}, '
        '{"woche": "2027-01-18", "einheit": "qualitaet", "text": "4×2,5 km @ §T§ /km"}, '
        '{"woche": "2027-01-18", "einheit": "qualitaet", "text": "3×2 km @ 4:10 /km"}, '
        '{"woche": "2027-02-01", "einheit": "lauf_locker", "text": "45 min locker @ §X§"}, '
        '{"woche": "2027-01-18", "einheit": "longrun", "km": 23, "text": "23 km locker"}, '
        '{"woche": "2027-01-18", "einheit": "longrun", "km": 21, "text": "21 km locker (§E§)"}',
      );
      expect(result.seasonChanges.map((proposal) => proposal.id), ['2027-01-18|quality', '2027-01-18|longRun']);
      expect(result.seasonChanges.first.after, 'Schwelle 3×3 km: 3×3 km @ 4:55 /km, 2 min Trab');
      expect(result.seasonChanges.last.change.longRunKm, 21);
      expect(result.corrections, [
        contains('mehr als 25 % mehr Umfang'),
        contains('Tempo 4:10 /km ist schneller als die Intervall-Pace (höchstens 4:25 /km)'),
        contains('Platzhalter §X§'),
        contains('23 km – erlaubt sind 5 km bis 22 km'),
      ]);
    });

    test('Nur kommende Wochen, keine Rennwochen, keine 🏁-Einheiten, keine neuen Einheiten', () {
      final result = preview(
        '{"woche": "2026-12-28", "einheit": "schwimmen", "schritte": [{"t": "int", "m": 1000}]}, '
        '{"woche": "2027-04-26", "einheit": "rad", "zwift": "Z13"}, '
        '{"woche": "2027-01-11", "einheit": "qualitaet", "text": "4×1 km @ §I§"}, '
        '{"woche": "2030-01-07", "einheit": "rad", "zwift": "Z13"}, '
        '{"woche": "2027-01-11", "einheit": "tanzen", "text": "?"}, '
        '{"woche": "2027-01-11", "einheit": "rad", "zwift": "Z06"}',
      );
      expect(result.seasonChanges, isEmpty);
      expect(result.corrections, [
        contains('Die Woche ist vorbei'),
        contains('Rennwoche'),
        contains('Wettkampf-Einheit 🏁'),
        contains('Diese Woche gibt es im Saisonplan nicht'),
        contains('Einheit nicht erkannt'),
        contains('entspricht schon dem Plan'),
      ]);
    });

    test('Antworten der KI großzügig lesen: Namen aus dem Export, andere Schlüssel, Zahlen als Text', () {
      final result = preview(
        '{"woche": "2027-01-18", "einheit": "Rad (Zwift)", "zwift": "Z07 Schwelle 3×10"}, '
        '{"woche": "2027-01-18", "einheit": "Laufintervalle", "text": "5×1 km @ §I§ /km, 2 min Trab"}, '
        '{"woche": "2027-01-18", "einheit": "lockerer Lauf", "text": "40 min Zone 2 (§E§ /km)"}, '
        '{"woche": "2027-01-18", "einheit": "Long Run", "km": "21", "text": "21 km locker (§E§ /km)"}, '
        '{"woche": "2027-01-18", "einheit": "Schwimmen", "schritte": [{"type": "Einschwimmen", "meter": 300}, '
        '{"type": "Hauptserie", "sets": 6, "schritte": [{"type": "swim", "distance": "100 m", "lo": 1, "hi": 3}, '
        '{"type": "Pause", "sekunden": "20 s"}]}, {"type": "Ausschwimmen", "meter": 200}]}, '
        '{"week": "2027-01-11", "unit": "bike", "steps": [{"type": "warmup", "minutes": 10, "power": "50%", '
        '"power_high": "75%"}, {"repeat": 4, "steps": [{"minutes": 8, "power": 0.9}, {"type": "recovery", '
        '"minutes": 4, "power": 0.55}]}, {"type": "cooldown", "minutes": 5, "power": 0.5}]}',
      );
      expect(result.corrections, isEmpty);
      final changes = {
        for (final proposal in result.seasonChanges) '${proposal.change.week} ${proposal.change.kind.name}': proposal,
      };
      expect(changes['2027-01-18 bike']!.change.zwiftCode, 'Z07');
      expect(changes['2027-01-18 bike']!.change.title, 'Z07 Schwelle 3×10');
      // Ohne Titel folgt er dem neuen Inhalt statt „Schwelle 3×2,5 km“.
      expect(changes['2027-01-18 quality']!.change.title, 'Intervall 5×1 km');
      expect(changes['2027-01-18 easyRun']!.change.text, '40 min Zone 2 (§E§ /km)');
      expect(changes['2027-01-18 longRun']!.change.longRunKm, 21);
      final swim = changes['2027-01-18 swim']!.change;
      expect(swim.swim, const [
        SwimStep(t: 'warmup', m: 300),
        SwimStep(
          t: 'rep',
          n: 6,
          steps: [
            SwimStep(t: 'int', m: 100, lo: 1, hi: 3),
            SwimStep(t: 'rest', s: 20),
          ],
        ),
        SwimStep(t: 'cool', m: 200),
      ]);
      expect(swim.title, 'CSS 6×100');
      expect(changes['2027-01-11 bike']!.change.bike, const [
        BikeStep(BikeStepKind.warmup, 600, 0.5, 0.75),
        BikeRepeat(4, [BikeStep(BikeStepKind.interval, 480, 0.9), BikeStep(BikeStepKind.recovery, 240, 0.55)]),
        BikeStep(BikeStepKind.cooldown, 300, 0.5),
      ]);
    });

    test('Das Beispiel im Antwortformat besteht die Regeln', () {
      final block = SeasonPlanExport.example.join('\n').replaceFirst(RegExp(r',\s*$'), '');
      final result = CoachImport.preview(
        '```ironludi\n{"modell": "Claude",\n$block\n}\n```',
        profile: season,
        equipment: Equipment.gym,
        custom: [],
        season: exchange(),
        now: DateTime(2027, 1, 5, 12),
      );
      expect(result.seasonChanges, hasLength(6));
      // Zurücksetzen nur, wenn es eine Anpassung gibt.
      expect(result.corrections, ['Saisonplan 2027-02-01 · Schwimmen: keine Anpassung der KI zum Zurücksetzen.']);
    });

    test('Art der Einheit auch aus den Namen im Export', () {
      expect(SeasonPlanImport.kind('Rad (Zwift)'), PlannedUnitKind.bike);
      expect(SeasonPlanImport.kind('Qualitätslauf'), PlannedUnitKind.quality);
      expect(SeasonPlanImport.kind('Lauf locker'), PlannedUnitKind.easyRun);
      expect(SeasonPlanImport.kind('Zone 2'), PlannedUnitKind.easyRun);
      expect(SeasonPlanImport.kind('Langer Lauf'), PlannedUnitKind.longRun);
      expect(SeasonPlanImport.kind('swim'), PlannedUnitKind.swim);
      expect(SeasonPlanImport.kind('tanzen'), isNull);
    });

    test('Tests und schon Erledigtes bleiben', () {
      final result = preview(
        '{"woche": "2027-01-25", "einheit": "schwimmen", "schritte": [{"t": "warmup", "m": 400}, '
        '{"t": "cool", "m": 200}]}, '
        '{"woche": "2027-02-01", "einheit": "rad", "zwift": "Z04"}, '
        '{"woche": "2027-06-07", "einheit": "qualitaet", "text": "5×1 km @ §I§ /km"}, '
        '{"woche": "2027-01-04", "einheit": "schwimmen", "schritte": [{"t": "warmup", "m": 400}, '
        '{"t": "cool", "m": 200}]}',
        with_: SeasonExchange(
          base: schedule,
          config: config,
          settings: SeasonPlanSettings(),
          today: today,
          done: {'2027-01-04|swim'},
        ),
      );
      expect(result.seasonChanges, isEmpty);
      expect(result.corrections, [
        contains('Test-Einheit'),
        contains('Test-Einheit'),
        contains('Test-Einheit'),
        contains('schon erledigt'),
      ]);
    });

    test('Nur im Modus Saisonplan', () {
      final result = preview('{"woche": "2027-01-11", "einheit": "rad", "zwift": "Z07"}', profile: UserProfile());
      expect(result.seasonChanges, isEmpty);
      expect(result.corrections, ['Saisonplan-Änderungen ignoriert: Es gibt sie nur im Modus Saisonplan.']);
    });

    test('Übernehmen, ersetzen, zurücksetzen – und der wirksame Plan zeigt die Herkunft', () {
      final first = preview('{"woche": "2027-01-11", "einheit": "rad", "zwift": "Z07", "begruendung": "Schwelle"}');
      final selection = ImportSelection.defaults(first, existing: const []);
      expect(selection.seasonChanges, {'2027-01-11|bike'});
      expect(CoachImport.hasChanges(first, selection: selection), isTrue);
      var settings = SeasonPlanImport.apply(
        SeasonPlanSettings(),
        first.seasonChanges,
        selected: selection.seasonChanges,
      );
      expect(settings.changes.single.zwiftCode, 'Z07');
      // Speichern und laden
      settings = SeasonPlanSettings.fromJson(jsonDecode(jsonEncode(settings.toJson())))!;
      final effective = exchange(settings).effective;
      final changed = effective.weeks.firstWhere((week) => week.w == '2027-01-11');
      final bike = effective.units(changed, config: config).firstWhere((unit) => unit.kind == PlannedUnitKind.bike);
      expect(bike.zwiftCode, 'Z07');
      expect(bike.title, 'Z07 Schwelle 3×10');
      expect(BikeWorkouts.minutes(bike.bikeBlocks!), 60);
      expect(bike.adjustment, 'Angepasst von Claude am 05.01.2027: Schwelle');
      // Eigene Schritte
      final custom = preview(
        '{"woche": "2027-01-11", "einheit": "rad", "titel": "Sweet Spot 4×8", "schritte": [{"art": "warmup", '
        '"min": 10, "ftp": 0.5, "ftp_bis": 0.75}, {"n": 4, "schritte": [{"min": 8, "ftp": 0.88, "ftp_bis": 0.92}, '
        '{"art": "erholung", "min": 4, "ftp": 0.55}]}, {"art": "ausklang", "min": 5, "ftp": 0.45, "ftp_bis": 0.65}]}',
        with_: exchange(settings),
      );
      expect(custom.seasonChanges.single.before, startsWith('Z07 Schwelle 3×10'));
      settings = SeasonPlanImport.apply(settings, custom.seasonChanges, selected: {'2027-01-11|bike'});
      final ownSchedule = exchange(settings).effective;
      final own = ownSchedule.units(ownSchedule.weeks.firstWhere((week) => week.w == '2027-01-11'), config: config);
      final ownBike = own.firstWhere((unit) => unit.kind == PlannedUnitKind.bike);
      expect(ownBike.zwiftCode, isNull);
      expect(BikeWorkouts.minutes(ownBike.bikeBlocks!), 63);
      // Zurücksetzen
      final reset = preview(
        '{"woche": "2027-01-11", "einheit": "rad", "zuruecksetzen": true}',
        with_: exchange(settings),
      );
      expect(reset.seasonChanges.single.reset, isTrue);
      expect(reset.seasonChanges.single.after, startsWith('wie im ursprünglichen Plan: Z06 Sweet Spot 2×20+'));
      settings = SeasonPlanImport.apply(settings, reset.seasonChanges, selected: {'2027-01-11|bike'});
      expect(settings.changes, isEmpty);
      // Nicht ausgewählt: bleibt.
      expect(SeasonPlanImport.apply(settings, first.seasonChanges, selected: {}).changes, isEmpty);
    });
  });

  group('Export für die KI', () {
    CoachExportInput input(ProfileMode mode) => CoachExportInput(
      profile: UserProfile(mode: mode),
      schedule: WeekSchedule(),
      routines: [],
      custom: [],
      equipment: Equipment.gym,
      metrics: [],
      activities: [
        activity(1, 'lap_swimming', CalendarDay(2027, 1, 5)),
        activity(2, 'lap_swimming', CalendarDay(2027, 1, 12)),
      ],
      gym: [],
      meals: [],
      weights: [],
      season: SeasonExchange(
        base: schedule,
        config: config,
        settings: SeasonPlanSettings(),
        today: CalendarDay(2027, 1, 12),
      ),
    );

    test('Saisonplan mit Werten, Schritten, Zeitrahmen, Planerfüllung und Antwortformat', () {
      final text = CoachExport.markdown(
        input(ProfileMode.season),
        from: CalendarDay(2026, 12, 1),
        to: CalendarDay(2027, 1, 12),
      );
      expect(text, contains('## Saisonplan Ausdauer (bitte prüfen und bei Bedarf anpassen)'));
      expect(text, contains('FTP 178 W, CSS 2:10 /100 m'));
      expect(text, contains('### Woche ab 2027-01-11 – Marathon-Aufbau (laufende Woche)'));
      expect(text, contains('- Musterwoche: Mo Push'));
      expect(text, contains('- 2027-01-04 (Marathon-Aufbau): Rad (Zwift) ✗, Schwimmen ✓'));
      expect(text, contains('Rahmen 45 min'));
      expect(text, contains('  - schritte: `[{"t":"warmup"'));
      expect(text, contains('- Rad (Zwift Z06): Z06 Sweet Spot 2×20+'));
      expect(text, contains('🏁 Wettkampf-Einheit (nicht ändern)'));
      expect(text, contains('Rahmen 45 min) – ✓ erledigt (nicht ändern)'));
      expect(text, contains('- Rad (Zwift RAMP): RAMP FTP Ramp Test Lite'));
      expect(RegExp(r'Schwimmen: CSS-Test .* – Test \(nicht ändern\)').hasMatch(text), isTrue);
      expect(text, contains('  - vorlage: `Schwelle 3×2,5 km: 3×2,5 km @ §T§ /km'));
      expect(text, contains('keine Tests und nichts Erledigtes'));
      expect(text, contains('### Zwift-Workouts der App'));
      expect(text, contains('- Z07 Schwelle 3×10: 3×10 min @ 174 W'));
      expect(text, contains('"saisonplan": {'));
      expect(text, contains('`saisonplan.aenderungen`'));
      expect(text, isNot(contains('schlage dafür keine Wochenplan-Änderungen vor')));
      // Antwortformat ist lesbar.
      final example = '{\n${SeasonPlanExport.example.join('\n').replaceFirst(RegExp(r',\s*$'), '')}\n}';
      expect(jsonDecode(example), isA<Map<String, Object?>>());
    });

    test('Ohne Saisonplan kein Abschnitt', () {
      final text = CoachExport.markdown(
        input(ProfileMode.personal),
        from: CalendarDay(2026, 12, 1),
        to: CalendarDay(2027, 1, 12),
      );
      expect(text, isNot(contains('Saisonplan Ausdauer')));
      expect(text, isNot(contains('"saisonplan"')));
    });
  });

  group('Übertragung an Uhr und Zwift', () {
    final today = CalendarDay(2027, 1, 5); // Dienstag
    SeasonTransferPlan plan({
      SeasonPlanSettings? settings,
      CalendarDay? on,
      List<GarminActivity> activities = const [],
    }) {
      final options = settings ?? SeasonPlanSettings();
      return SeasonTransfer.plan(
        schedule: SeasonPlanRules.apply(schedule, config: config, settings: options),
        config: config,
        settings: options,
        today: on ?? today,
        activities: activities,
        gymDays: const {},
      );
    }

    test('Schwimmen dienstags an die Uhr, vier Wochen; Zwift samstags über intervals.icu, 14 Tage', () {
      final result = plan();
      expect(
        [for (final item in result.items) '${item.id} ${item.target.name} ${item.day.iso}'],
        [
          '2027-01-04|bike intervals 2027-01-09',
          '2027-01-04|swim garmin 2027-01-05',
          '2027-01-11|bike intervals 2027-01-16',
          '2027-01-11|swim garmin 2027-01-12',
          '2027-01-18|swim garmin 2027-01-19',
          '2027-01-25|swim garmin 2027-01-26',
        ],
      );
      final swim = result.items[1];
      expect(swim.watch!.sport, WorkoutSport.swim);
      expect(swim.watch!.name, 'Schwimmen: CSS 100er');
      // Gekürzt (14×100 → 10×100) und mit Pace als Notiz.
      final main = swim.watch!.steps.whereType<RepeatStep>().firstWhere((step) => step.count == 10);
      expect((main.steps.first as ExecutableStep).note, startsWith('2:10 /100 m'));
      final bike = result.items.first;
      expect(bike.name, 'Z05 Sweet Spot 3×15');
      expect(SeasonTransfer.zwo(bike, ftp: 178), contains('<name>Z05 Sweet Spot 3×15</name>'));
    });

    test('Verpasst: rückt auf den nächsten Tag; erledigt: bleibt stehen', () {
      final thursday = plan(on: CalendarDay(2027, 1, 6));
      expect(thursday.items.firstWhere((item) => item.id == '2027-01-04|swim').day, CalendarDay(2027, 1, 7));
      final done = plan(activities: [activity(1, 'lap_swimming', today)]);
      expect(done.items.any((item) => item.id == '2027-01-04|swim'), isFalse);
      expect(done.done, contains('2027-01-04|swim'));
      final weekend = plan(on: CalendarDay(2027, 1, 10));
      expect(weekend.items.firstWhere((item) => item.id == '2027-01-04|bike').day, CalendarDay(2027, 1, 10));
    });

    test('Uhr: Verpasstes bleibt bis Sonntag abrufbar, neue Woche beginnt mit neuer Einheit', () {
      CalendarDay? swim(CalendarDay on) =>
          plan(on: on).items.where((item) => item.id == '2027-01-04|swim').firstOrNull?.day;
      expect(swim(CalendarDay(2027, 1, 4)), CalendarDay(2027, 1, 5));
      for (var day = 7; day <= 10; day += 1) {
        expect(swim(CalendarDay(2027, 1, day)), CalendarDay(2027, 1, day));
      }
      expect(swim(CalendarDay(2027, 1, 11)), isNull);
    });

    test('Uhr: Zeitraum endet immer am Sonntag der vierten Woche', () {
      expect(SeasonTransfer.garminLast(CalendarDay(2027, 1, 4)), CalendarDay(2027, 1, 31));
      expect(SeasonTransfer.garminLast(CalendarDay(2027, 1, 10)), CalendarDay(2027, 1, 31));
      expect(SeasonTransfer.garminLast(CalendarDay(2027, 1, 11)), CalendarDay(2027, 2, 7));
    });

    test('Uhr: nichts rückt auf den Wettkampftag', () {
      final monday = CalendarDay(2027, 4, 26);
      CalendarDay? day(int on) =>
          SeasonTransfer.garminDay(monday, const [2, 3, 4], today: monday.adding(on), races: [CalendarDay(2027, 5, 2)]);
      expect(day(0), monday.adding(2));
      expect(day(5), monday.adding(5));
      expect(day(6), isNull);
    });

    test('Einstellungen: ohne Schwimmen, mit Qualitätsläufen (🏁 nur entschieden)', () {
      final result = plan(settings: SeasonPlanSettings(syncSwim: false, syncRuns: true, syncZwift: false));
      expect(
        [for (final item in result.items) '${item.id} ${item.day.iso}'],
        ['2027-01-04|quality 2027-01-06', '2027-01-18|quality 2027-01-20', '2027-01-25|quality 2027-01-27'],
      );
      expect(result.items.first.watch!.sport, WorkoutSport.run);
    });

    test('Abgleich: anlegen, nichts tun, ersetzen, entfernen; erledigt bleibt', () async {
      final synced = <String, SyncedWorkout>{};
      final created = <String>[];
      final deleted = <int>[];
      var next = 100;
      Future<TransferSyncResult> run(SeasonTransferPlan plan, CalendarDay on) => syncTransfers(
        wanted: plan.of(TransferTarget.garmin),
        done: plan.done,
        synced: synced,
        today: on,
        create: (item) async {
          created.add('${item.id} ${item.day.iso}');
          return next++;
        },
        delete: (id) async => deleted.add(id),
      );

      var result = await run(plan(), today);
      expect(result.summary('Uhr'), 'Uhr: 4 neu.');
      expect(created, [
        '2027-01-04|swim 2027-01-05',
        '2027-01-11|swim 2027-01-12',
        '2027-01-18|swim 2027-01-19',
        '2027-01-25|swim 2027-01-26',
      ]);
      result = await run(plan(), today);
      expect(result.summary('Uhr'), 'Uhr: aktuell.');
      // Mittwoch, nicht geschwommen: Donnerstag statt Dienstag.
      result = await run(plan(on: CalendarDay(2027, 1, 6)), CalendarDay(2027, 1, 6));
      expect(result.summary('Uhr'), 'Uhr: 1 aktualisiert.');
      expect(deleted, [100]);
      expect(synced['2027-01-04|swim']!.day, CalendarDay(2027, 1, 7));
      // Am Donnerstag geschwommen: bleibt stehen.
      final swum = [activity(2, 'lap_swimming', CalendarDay(2027, 1, 7))];
      result = await run(plan(on: CalendarDay(2027, 1, 7), activities: swum), CalendarDay(2027, 1, 7));
      expect(result.changed, isFalse);
      expect(synced.containsKey('2027-01-04|swim'), isTrue);
      // Schwimmen ausgeschaltet: kommende werden entfernt.
      result = await run(
        plan(settings: SeasonPlanSettings(syncSwim: false), on: CalendarDay(2027, 1, 8)),
        CalendarDay(2027, 1, 8),
      );
      expect(result.summary('Uhr'), 'Uhr: 3 entfernt.');
      expect(synced.keys, ['2027-01-04|swim']);
    });

    test('Was sich nicht löschen lässt, bleibt gemerkt und wird nicht doppelt angelegt', () async {
      final synced = <String, SyncedWorkout>{};
      final wanted = plan().of(TransferTarget.garmin);
      var next = 1;
      var offline = false;
      final server = <int>{};
      Future<TransferSyncResult> run(List<SeasonTransferItem> items) => syncTransfers(
        wanted: items,
        done: const {},
        synced: synced,
        today: today,
        create: (_) async {
          server.add(next);
          return next++;
        },
        delete: (id) async => offline ? throw StateError('offline') : server.remove(id),
      );
      await run(wanted);
      final count = server.length;
      synced.updateAll((_, old) => SyncedWorkout(workoutID: old.workoutID, fingerprint: 'alt', day: old.day));
      offline = true;
      expect((await run(wanted)).message, startsWith('hat nicht geklappt'));
      expect((await run(const [])).message, startsWith('hat nicht geklappt'));
      expect(synced, hasLength(count));
      expect(server, hasLength(count));
      offline = false;
      expect((await run(wanted)).replaced, count);
      expect(server, hasLength(count));
      expect((await run(const [])).removed, count);
      expect(server, isEmpty);
    });

    test('Scheitert der erste Versuch, bricht der Abgleich ab', () async {
      final result = await syncTransfers(
        wanted: plan().of(TransferTarget.intervals),
        done: const {},
        synced: {},
        today: today,
        create: (_) async => throw StateError('401'),
        delete: (_) async {},
        describe: (error) => 'API-Key falsch',
      );
      expect(result.summary('Zwift'), 'Zwift: hat nicht geklappt: API-Key falsch');
    });
  });

  test('Einstellungen nachsichtig lesen', () {
    final settings = SeasonPlanSettings.fromJson({
      'limitSwim': false,
      'changes': [
        {'week': '2027-01-11', 'kind': 'bike', 'title': 'Schwelle 3×10', 'text': '…', 'zwift': 'Z07'},
        {'kaputt': true},
      ],
      'intervals': {
        'x': {'workoutID': 5, 'fingerprint': 'a', 'day': '2027-01-09'},
        'y': 'kaputt',
      },
    })!;
    expect(settings.limitSwim, isFalse);
    expect(settings.syncSwim, isTrue);
    expect(settings.changes.single.id, '2027-01-11|bike');
    expect(settings.intervals.keys, ['x']);
    expect(SeasonPlanSettings.fromJson('kaputt'), isNull);
  });
}
