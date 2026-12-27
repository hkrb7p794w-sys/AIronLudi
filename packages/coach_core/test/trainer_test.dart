import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  group('FTMS', () {
    test('Indoor Bike Data: Tempo, Trittfrequenz und Leistung', () {
      // Flags 0x0044: Tempo (Bit 0 = 0), Trittfrequenz (Bit 2), Leistung (Bit 6).
      final data = IndoorBikeData.parse([0x44, 0x00, 0xc4, 0x09, 0xb4, 0x00, 0xc8, 0x00])!;
      expect(data.speedKmh, 25.0);
      expect(data.cadence, 90.0);
      expect(data.power, 200);
      expect(data.heartRate, isNull);
    });

    test('Indoor Bike Data: Puls und Strecke, ohne Tempo', () {
      // Flags 0x0251: More Data (kein Tempo), Strecke (Bit 4), Leistung (Bit 6), Puls (Bit 9).
      final data = IndoorBikeData.parse([0x51, 0x02, 0x10, 0x27, 0x00, 0xfa, 0x00, 0x8c])!;
      expect(data.speedKmh, isNull);
      expect(data.distanceMeters, 10000);
      expect(data.power, 250);
      expect(data.heartRate, 140);
    });

    test('Indoor Bike Data: abgeschnittene Meldung liefert nur Vollständiges', () {
      final data = IndoorBikeData.parse([0x44, 0x00, 0xc4, 0x09, 0xb4])!;
      expect(data.speedKmh, 25.0);
      expect(data.cadence, isNull);
      expect(IndoorBikeData.parse([0x44]), isNull);
    });

    test('Kennungen vergleichbar machen', () {
      expect(fullBleUuid('1826'), '00001826-0000-1000-8000-00805f9b34fb');
      expect(fullBleUuid('0xFC82'), '0000fc82-0000-1000-8000-00805f9b34fb');
      expect(fullBleUuid(ZwiftProtocol.service), ZwiftProtocol.service);
    });

    test('Zwift-Dienst: Controller zuerst FC82 (Click v2, Ride), Trainer zuerst den langen Dienst', () {
      bool Function(String) has(Set<String> services) =>
          (service) => services.map(fullBleUuid).contains(fullBleUuid(service));
      final both = has({ZwiftProtocol.service, '0000FC82-0000-1000-8000-00805F9B34FB'});
      expect(ZwiftProtocol.serviceOf(both, controller: true), ZwiftProtocol.rideService);
      expect(ZwiftProtocol.serviceOf(both, controller: false), ZwiftProtocol.service);
      expect(ZwiftProtocol.serviceOf(has({'fc82'}), controller: false), ZwiftProtocol.rideService);
      expect(ZwiftProtocol.serviceOf(has({ZwiftProtocol.service}), controller: true), ZwiftProtocol.service);
      expect(ZwiftProtocol.serviceOf(has({'1826'}), controller: true), isNull);
    });

    test('Befehle', () {
      expect(Ftms.requestControl(), [0x00]);
      expect(Ftms.targetPower(250), [0x05, 0xfa, 0x00]);
      expect(Ftms.targetPower(-5), [0x05, 0x00, 0x00]);
      expect(Ftms.simulation(gradePercent: 4.5, crr: 0.004, cw: 0.51), [0x11, 0x00, 0x00, 0xc2, 0x01, 40, 51]);
      // Bergab: Steigung als Zweierkomplement.
      expect(Ftms.simulation(gradePercent: -2).sublist(3, 5), [0x38, 0xff]);
    });

    test('Fähigkeiten und Antworten', () {
      final features = FtmsFeatures.parse([0x02, 0x40, 0x00, 0x00, 0x08, 0x20, 0x00, 0x00]);
      expect(features.cadence, isTrue);
      expect(features.power, isTrue);
      expect(features.targetPower, isTrue);
      expect(features.simulation, isTrue);
      expect(features.resistance, isFalse);
      expect(FtmsResponse.parse([0x80, 0x05, 0x01])!.result, FtmsResult.success);
      expect(FtmsResponse.parse([0x80, 0x11, 0x02])!.result, FtmsResult.notSupported);
      expect(FtmsResponse.parse([0x12]), isNull);
      expect(FtmsResponse.parse([0x80, 0x05, 0x05])!.result, FtmsResult.controlNotPermitted);
    });

    test('Status: nach Reset oder verlorener Steuerung neu anfordern (14.12.2026)', () {
      expect(FtmsStatus.needsControl([0xff]), isTrue);
      expect(FtmsStatus.needsControl([0x01]), isTrue);
      expect(FtmsStatus.needsControl([0x04]), isFalse, reason: 'Start durch den Fahrer');
      expect(FtmsStatus.needsControl([0x12, 0x5a, 0x00]), isFalse, reason: 'neue Steigung');
      expect(FtmsStatus.needsControl(const []), isFalse);
    });
  });

  group('Zwift', () {
    test('Geräteart aus den Herstellerdaten', () {
      expect(ZwiftProtocol.kindOf(companyId: 0x094a, payload: [0x0a, 0x01]), ZwiftDeviceKind.clickV2Right);
      expect(ZwiftProtocol.kindOf(companyId: 0x094a, payload: [0x0b]), ZwiftDeviceKind.clickV2Left);
      expect(ZwiftProtocol.kindOf(companyId: 0x094a, payload: [0x09]), ZwiftDeviceKind.click);
      expect(ZwiftProtocol.kindOf(companyId: 0x004c, payload: [0x0a]), isNull);
      expect(ZwiftDeviceKind.clickV2Left.isLeftHalf, isTrue);
      expect(ZwiftDeviceKind.clickV2Right.isLeftHalf, isFalse);
    });

    test('Gruß: lang für Click v2, kurz für den Click v1, Trainer mit 02 01', () {
      expect(ZwiftProtocol.pairController(ZwiftDeviceKind.clickV2Right), [...ascii.encode('RideOn'), 0x02, 0x03]);
      expect(ZwiftProtocol.pairController(ZwiftDeviceKind.click), ascii.encode('RideOn'));
      expect(ZwiftProtocol.pairTrainer(), [...ascii.encode('RideOn'), 0x02, 0x01]);
      expect(ZwiftProtocol.isPairConfirmation(ascii.encode('RideOn')), isTrue);
      expect(ZwiftProtocol.isPairConfirmation([0x52, 0x69]), isFalse);
    });

    test('Tasten des Click v2: 0 = gedrückt', () {
      // Bitfeld 0xffffefff: nur „+“ rechts (0x1000) gedrückt. Feld 1, Varint.
      final message = ZwiftProtocol.parse([0x23, 0x08, 0xff, 0xdf, 0xff, 0xff, 0x0f])! as ZwiftButtons;
      expect(message.pressed, {ZwiftButton.shiftUpRight});
      final none = ZwiftProtocol.parse([0x23, 0x08, 0xff, 0xff, 0xff, 0xff, 0x0f])! as ZwiftButtons;
      expect(none.pressed, isEmpty);
      // Ohne Tastenfeld kein Zustand (sonst gälten alle Tasten als gedrückt).
      expect(ZwiftProtocol.parse([0x23]), isNull);
    });

    test('Tasten des Click v1', () {
      final plus = ZwiftProtocol.parse([0x37, 0x08, 0x00, 0x10, 0x01])! as ZwiftButtons;
      expect(plus.pressed, {ZwiftButton.plus});
      final minus = ZwiftProtocol.parse([0x37, 0x08, 0x01, 0x10, 0x00])! as ZwiftButtons;
      expect(minus.pressed, {ZwiftButton.minus});
    });

    test('Fahrdaten und Lebenszeichen', () {
      final data = ZwiftProtocol.parse([0x03, 0x08, 0xc8, 0x01, 0x10, 0x5a, 0x18, 0xc4, 0x13])! as ZwiftRidingData;
      expect(data.power, 200);
      expect(data.cadence, 90);
      expect(data.speedKmh, 25.0);
      expect(ZwiftProtocol.parse([0x19, 0x08, 0x00]), isA<ZwiftPing>());
      expect(ZwiftProtocol.parse([0x77]), isNull);
    });

    test('Linke Hälfte ohne Freischaltung (15.12.2026): Status „gesperrt“ und Neustart', () {
      // ff 05 00 ea 05, ein Byte, dann Protobuf: Feld 1 = 3, Feld 2 (Art) = 1.
      final locked = ZwiftProtocol.parse([0xff, 0x05, 0x00, 0xea, 0x05, 0x04, 0x08, 0x03, 0x10, 0x01])! as ZwiftStatus;
      expect(locked.locked, isTrue);
      final other = ZwiftProtocol.parse([0xff, 0x05, 0x00, 0xfa, 0x05, 0x02, 0x10, 0x02])! as ZwiftStatus;
      expect(other.locked, isFalse, reason: 'andere Art: kein Neustart');
      expect((ZwiftProtocol.parse([0xff, 0x05, 0x00, 0xea, 0x05, 0x00])! as ZwiftStatus).locked, isFalse);
      expect(ZwiftProtocol.parse([0xff, 0x04, 0x00]), isNull, reason: 'andere Meldung');
      expect(ZwiftProtocol.parse([0xff, 0x05, 0x00, 0xea]), isNull, reason: 'abgeschnitten');
      expect(ZwiftProtocol.restart(), [0x18]);
    });

    test('Seiten: Tasten der anderen Hälfte fallen weg', () {
      expect(ZwiftDeviceKind.clickV2Left.side, ZwiftSide.left);
      expect(ZwiftDeviceKind.rideRight.side, ZwiftSide.right);
      expect(ZwiftDeviceKind.click.side, isNull);
      expect(ZwiftButton.values.where((button) => button.side == null), [ZwiftButton.plus, ZwiftButton.minus]);
      expect(ZwiftButton.values.where((button) => button.side == ZwiftSide.left), hasLength(8));
      // Die linke Hälfte reicht „+“ und „B“ der rechten weiter; „−“ links bleibt.
      const pressed = {ZwiftButton.shiftUpRight, ZwiftButton.b, ZwiftButton.shiftDownLeft};
      expect(ZwiftDeviceKind.clickV2Left.withoutOtherHalf(pressed), {ZwiftButton.shiftDownLeft});
      expect(ZwiftDeviceKind.clickV2Right.withoutOtherHalf(pressed), {ZwiftButton.shiftUpRight, ZwiftButton.b});
      expect(ZwiftDeviceKind.click.withoutOtherHalf({ZwiftButton.plus}), {ZwiftButton.plus});
    });

    test('Befehle an die Gangschaltung im Trainer', () {
      expect(ZwiftProtocol.hubStart(), [0x41, 0x08, 0x05]);
      // Übersetzung 2,4 → 24000 = 0xc0 0xbb 0x01 in Feld 2 der Nachricht in Feld 5.
      expect(ZwiftProtocol.gearRatio(2.4), [0x04, 0x2a, 0x04, 0x10, 0xc0, 0xbb, 0x01]);
      // Steigung −2 % → −200 (ZigZag 399 = 0x8f 0x03), Steigung 0 → 1.
      final downhill = ZwiftProtocol.simulation(gradePercent: -2);
      expect(downhill.sublist(0, 2), [0x04, 0x22]);
      expect(downhill.sublist(5, 8), [0x10, 0x8f, 0x03]);
      expect(ZwiftProtocol.simulation(gradePercent: 0).sublist(5, 7), [0x10, 0x02]);
      expect(ZwiftProtocol.weights(riderKg: 80), [0x04, 0x2a, 0x06, 0x20, 0xe8, 0x07, 0x28, 0xc0, 0x3e]);
    });

    test('Schalten beim Drücken: „+“ schwerer, „B“ und „−“ leichter', () {
      final keys = ControllerKeys();
      final at = DateTime.utc(2026, 12, 14);
      expect(keys.update({ZwiftButton.shiftUpRight}, at).actions, [ControllerAction.shiftUp]);
      // Gehalten: kein zweiter Befehl.
      expect(keys.update({ZwiftButton.shiftUpRight}, at).actions, isEmpty);
      expect(keys.update({}, at).actions, isEmpty);
      expect(keys.update({ZwiftButton.b}, at).actions, [ControllerAction.shiftDown]);
      expect(keys.update({ZwiftButton.b, ZwiftButton.shiftUpLeft}, at).actions, [ControllerAction.shiftDown]);
      final other = keys.update({ZwiftButton.y}, at);
      expect(other.actions, isEmpty);
      expect(other.pressed, [ZwiftButton.y], reason: 'gedrückt, auch ohne Belegung');
    });
  });

  group('Fahrphysik und Gänge', () {
    const setup = RideSetup(riderKg: 75, bikeKg: 9);

    test('Leistung und Tempo passen zueinander', () {
      final watts = CyclingPhysics.power(10, 0, setup);
      // Ebene, 36 km/h: etwa 250 W.
      expect(watts, closeTo(250, 20));
      expect(CyclingPhysics.steadySpeed(watts, 0, setup), closeTo(10, 0.01));
      // Bergauf langsamer, bergab schneller.
      expect(CyclingPhysics.steadySpeed(250, 0.06, setup), lessThan(5));
      expect(CyclingPhysics.steadySpeed(0, -0.05, setup), greaterThan(10));
      expect(CyclingPhysics.power(5, -0.08, setup), 0);
    });

    test('Trägheit: beschleunigt zum Gleichgewicht und rollt ohne Treten aus', () {
      var speed = 0.0;
      for (var second = 0; second < 120; second++) {
        speed = CyclingPhysics.advance(speed: speed, watts: 200, grade: 0, seconds: 1, setup: setup);
      }
      expect(speed, closeTo(CyclingPhysics.steadySpeed(200, 0, setup), 0.1));
      final coasting = CyclingPhysics.advance(speed: speed, watts: 0, grade: 0, seconds: 1, setup: setup);
      expect(coasting, lessThan(speed));
    });

    test('Gänge', () {
      expect(VirtualGears.count, 24);
      expect(VirtualGears.clamp(0), 1);
      expect(VirtualGears.clamp(30), 24);
      // 90 U/min im Startgang (Übersetzung 2,4): etwa 27 km/h.
      expect(VirtualGears.speed(90, VirtualGears.startGear) * 3.6, closeTo(27.3, 0.1));
    });

    test('Berechnet: höherer Gang bei gleicher Trittfrequenz braucht mehr Leistung', () {
      TrainerCommand at(int gear, double grade) => VirtualShifting.command(
        mode: ShiftingMode.simulated,
        gear: gear,
        gradePercent: grade,
        cadence: 90,
        setup: setup,
      );
      final low = at(8, 0) as SetTargetPower;
      final high = at(16, 0) as SetTargetPower;
      expect(high.watts, greaterThan(low.watts));
      expect((at(12, 5) as SetTargetPower).watts, greaterThan((at(12, 0) as SetTargetPower).watts));
    });

    test('Ohne Trittfrequenz zählen die Gänge als Steigung', () {
      final command = VirtualShifting.command(
        mode: ShiftingMode.simulated,
        gear: 14,
        gradePercent: 2,
        cadence: null,
        setup: setup,
      );
      expect(command, const SetSimulation(3.0));
      expect(
        VirtualShifting.command(mode: ShiftingMode.grade, gear: 1, gradePercent: -8, cadence: 90, setup: setup),
        const SetSimulation(-10.0),
      );
    });

    test('Im Trainer: Übersetzung und Steigung gehen an den Trainer', () {
      expect(
        VirtualShifting.command(mode: ShiftingMode.trainer, gear: 12, gradePercent: 3, cadence: 85, setup: setup),
        const SetTrainerGear(ratio: 2.40, gradePercent: 3),
      );
    });

    test('Schwerste Gänge (16.12.2026): obere Gänge gestreckt, untere unverändert', () {
      // Bis zum Startgang bleibt alles; Gang 24 bekommt die volle Härte.
      expect(GearHardness.factor(1, 160), 1);
      expect(GearHardness.factor(VirtualGears.startGear, 160), 1);
      expect(GearHardness.factor(18, 160), closeTo(1.3, 1e-9)); // halber Weg
      expect(GearHardness.factor(24, 160), closeTo(1.6, 1e-9));
      expect(GearHardness.factor(24, 999), closeTo(1.6, 1e-9), reason: 'begrenzt');
      expect(VirtualGears.ratio(24), 5.49);
      expect(VirtualGears.ratio(24, hardness: 140), closeTo(5.49 * 1.4, 1e-9));
      expect(VirtualGears.ratio(6, hardness: 140), VirtualGears.ratio(6));
      expect(GearHardness.label(100), 'Wie Zwift');
      expect(GearHardness.label(140), '140 %');

      // Im Trainer: höhere Übersetzung an die Zwift-Schaltung.
      final trainer = VirtualShifting.command(
        mode: ShiftingMode.trainer,
        gear: 24,
        gradePercent: 0,
        cadence: 80,
        setup: setup,
        gearHardness: 140,
      );
      expect((trainer as SetTrainerGear).ratio, closeTo(5.49 * 1.4, 1e-9));

      // Berechnet: mehr Watt bei gleicher Trittfrequenz.
      int watts(int hardness) => (VirtualShifting.command(
        mode: ShiftingMode.simulated,
        gear: 24,
        gradePercent: 0,
        cadence: 70,
        setup: setup,
        gearHardness: hardness,
      ) as SetTargetPower).watts;
      expect(watts(140), greaterThan(watts(100)));

      // Über die Steigung: oben je Gang mehr Steigung.
      SetSimulation byGrade(int hardness) => VirtualShifting.command(
        mode: ShiftingMode.grade,
        gear: 24,
        gradePercent: 0,
        cadence: null,
        setup: setup,
        gearHardness: hardness,
      ) as SetSimulation;
      expect(byGrade(100).gradePercent, 6.0);
      expect(byGrade(160).gradePercent, 9.6);
    });

    test('Steigungsgrenze des Trainers: darüber rechnet die App die Leistung (ERG)', () {
      TrainerCommand at(ShiftingMode mode, double grade, {double? cadence = 80, bool gearsInTrainer = true}) =>
          VirtualShifting.command(
            mode: mode,
            gear: 12,
            gradePercent: grade,
            cadence: cadence,
            setup: setup,
            maxGrade: 6,
            trainerSpeed: 5,
            gearsInTrainer: gearsInTrainer,
          );
      // Bis zur Grenze SIM, darüber berechnete Watt mit dem Tempo des Trainers.
      expect(at(ShiftingMode.grade, 6), const SetSimulation(6.0));
      final steep = at(ShiftingMode.grade, 10) as SetTargetPower;
      expect(steep.watts, CyclingPhysics.power(5, 0.10, setup).round());
      expect((at(ShiftingMode.grade, 12) as SetTargetPower).watts, greaterThan(steep.watts));
      // An der Grenze schließt die Leistung an die Steigung an: 6,1 % braucht kaum mehr als 6 %.
      final edge = at(ShiftingMode.grade, 6.1) as SetTargetPower;
      expect(edge.watts, closeTo(CyclingPhysics.power(5, 0.06, setup), 10));
      // Ohne Trittfrequenz bleibt es bei der Steigung (der Trainer begrenzt dann selbst).
      expect(at(ShiftingMode.grade, 10, cadence: 20), const SetSimulation(10.0));
      // Die Gänge zählen mit: im Modus „Über die Steigung“ liegt Gang 16 2 % höher.
      expect(
        VirtualShifting.command(
          mode: ShiftingMode.grade,
          gear: 16,
          gradePercent: 5,
          cadence: 80,
          setup: setup,
          maxGrade: 6,
          trainerSpeed: 5,
        ),
        SetTargetPower(CyclingPhysics.power(5, 0.07, setup).round()),
      );
      // Eingebaute Zwift-Schaltung rechnet selbst; ohne sie geht die Steigung per FTMS und wird ebenso begrenzt.
      expect(at(ShiftingMode.trainer, 10), const SetTrainerGear(ratio: 2.40, gradePercent: 10));
      expect(at(ShiftingMode.trainer, 10, gearsInTrainer: false), isA<SetTargetPower>());
      // Ohne Grenze wie bisher.
      expect(
        VirtualShifting.command(mode: ShiftingMode.grade, gear: 12, gradePercent: 10, cadence: 80, setup: setup),
        const SetSimulation(10.0),
      );
    });

    test('Steigungsgrenze: Vorschlag je Trainer', () {
      expect(TrainerGradeLimit.suggested('Van Rysel D100'), 6);
      expect(TrainerGradeLimit.suggested('MAGENE T110 1234'), 6);
      expect(TrainerGradeLimit.suggested('KICKR CORE'), isNull);
      expect(TrainerGradeLimit.suggested(null), isNull);
      expect(TrainerGradeLimit.label(null), 'Keine Grenze');
      expect(TrainerGradeLimit.label(8), '8 %');
      expect(TrainerGradeLimit.choices, contains(6));
    });

    test('Glätten', () {
      expect(VirtualShifting.smooth(previous: null, target: 200), 200);
      expect(VirtualShifting.smooth(previous: 200, target: 260), 230);
      expect(VirtualShifting.smooth(previous: 200, target: 202), isNull);
    });
  });

  group('Einheiten in AIronQuads', () {
    const thresholds = AthleteThresholds(ftpWatts: 250);

    test('Plan-Einheit wird zu Abschnitten mit Watt aus der FTP', () {
      final plan = EnduranceWorkouts.build(
        sport: EnduranceSport.bike,
        type: EnduranceWorkoutType.threshold,
        minutes: 60,
        thresholds: thresholds,
      );
      final workout = TrainerWorkout.fromEndurance(plan, ftp: 250)!;
      expect(workout.title, plan.title);
      expect(workout.totalSeconds, greaterThan(50 * 60));
      final warmup = workout.segments.first;
      expect(warmup.kind, WorkoutStepKind.warmup);
      expect(warmup.isRamp, isTrue);
      expect(warmup.startWatts, (250 * 0.45).round());
      final interval = workout.segments.firstWhere((segment) => segment.kind == WorkoutStepKind.interval);
      expect(interval.startWatts, inInclusiveRange(237, 263));
      expect(workout.segments.last.kind, WorkoutStepKind.cooldown);
    });

    test('Laufen und Ruhetage gibt es nicht in AIronQuads', () {
      final run = EnduranceWorkouts.build(
        sport: EnduranceSport.run,
        type: EnduranceWorkoutType.endurance,
        minutes: 45,
        thresholds: thresholds,
      );
      expect(TrainerWorkout.fromEndurance(run, ftp: 250), isNull);
    });

    test('Stand in der Einheit', () {
      const workout = TrainerWorkout(
        title: 'Test',
        segments: [
          TrainerSegment(seconds: 60, startWatts: 100, endWatts: 160, kind: WorkoutStepKind.warmup),
          TrainerSegment(seconds: 30, startWatts: 300, kind: WorkoutStepKind.interval),
        ],
      );
      expect(workout.totalSeconds, 90);
      expect(workout.at(0)!.targetWatts, 100);
      expect(workout.at(59)!.targetWatts, 160);
      final interval = workout.at(70)!;
      expect(interval.index, 1);
      expect(interval.targetWatts, 300);
      expect(interval.remainingInSegment, 20);
      expect(interval.next, isNull);
      expect(workout.at(0)!.next!.startWatts, 300);
      expect(workout.at(90), isNull);
    });
  });

  group('Einheiten aus dem Plan', () {
    final monday = CalendarDay(2026, 11, 16);
    final plan = TrainingPlanEngine.generate(
      TrainingPlanRequest(
        username: 'anna',
        mode: PlanningMode.period,
        sports: const [EnduranceSport.run, EnduranceSport.bike],
        start: monday,
        weeklyMinutes: 300,
        days: const [Weekday.tuesday, Weekday.thursday, Weekday.saturday, Weekday.sunday],
        longDay: Weekday.sunday,
        weeks: 4,
        thresholds: const AthleteThresholds(ftpWatts: 250),
      ),
      now: DateTime.utc(2026, 11, 16, 6),
      id: 'P1',
    );

    test('Ausdauerplan: offene Rad-Einheiten der nächsten 7 Tage', () {
      final options = IndoorPlan.options(seasonMode: false, today: monday, ftp: 250, plan: plan);
      final bikeSlots = [
        for (final slot in plan.slots)
          if (slot.current.sport == EnduranceSport.bike && !slot.current.isRest && slot.day <= monday.adding(6)) slot,
      ];
      expect(bikeSlots, isNotEmpty);
      expect(options.map((option) => option.title), [for (final slot in bikeSlots) slot.current.title]);
      expect(options.every((option) => option.workout != null && !option.rampTest), isTrue);
      expect(options.first.caption, matches(RegExp(r'^(Heute|Morgen|[A-Z][a-z]+tag|Mittwoch) · \d+ min$')));
    });

    test('Erledigte zählen nicht, ohne Plan nichts', () {
      final before = IndoorPlan.options(seasonMode: false, today: monday, ftp: 250, plan: plan).length;
      final done = plan.slots.firstWhere((slot) => slot.current.sport == EnduranceSport.bike && !slot.current.isRest);
      done.status = SlotStatus.completed;
      expect(IndoorPlan.options(seasonMode: false, today: monday, ftp: 250, plan: plan), hasLength(before - 1));
      done.status = SlotStatus.planned;
      expect(IndoorPlan.options(seasonMode: false, today: monday, ftp: 250), isEmpty);
      expect(IndoorPlan.options(seasonMode: true, today: monday, ftp: 250, plan: plan), isEmpty);
    });
  });

  group('Einheit der Woche in AIronQuads (23.12.2026)', () {
    PlannedUnit unit(PlannedUnitKind kind, String detail, {String? code}) =>
        PlannedUnit(kind: kind, title: 'Rad', detail: detail)
          ..zwiftCode = code
          ..bikeBlocks = code == null ? null : ZwiftLibrary.blocks(code);

    test('Workout der Bibliothek, FTP-Test und Kürzel im Text der zweiten Einheit', () {
      final long = IndoorPlan.forUnit(unit(PlannedUnitKind.bike, '90 min Zone 2', code: 'Z13'), ftp: 180)!;
      expect(long.workout!.totalSeconds, 90 * 60);
      expect(long.caption, 'Diese Woche · 90 min');
      final ramp = IndoorPlan.forUnit(unit(PlannedUnitKind.bike, 'Test', code: 'RAMP'), ftp: 180)!;
      expect((ramp.rampTest, ramp.workout), (true, null));
      final optional = IndoorPlan.forUnit(unit(PlannedUnitKind.bikeOptional, 'optional: Z04 locker'), ftp: 180)!;
      expect(optional.workout!.totalSeconds, 60 * 60);
    });

    test('Ausfahrt ohne Workout und andere Sportarten: nichts zu fahren', () {
      expect(IndoorPlan.forUnit(unit(PlannedUnitKind.bikeOptional, 'Sa: 1:45 h Z2 locker'), ftp: 180), isNull);
      expect(IndoorPlan.forUnit(unit(PlannedUnitKind.quality, 'Z04'), ftp: 180), isNull);
    });
  });

  group('Automatische Pause (14.12.2026)', () {
    test('Treten erkennt Leistung oder Trittfrequenz, nicht das Auslaufen des Schwungrads', () {
      expect(AutoPause.pedaling(power: 120, cadence: null), isTrue);
      expect(AutoPause.pedaling(power: null, cadence: 45), isTrue);
      expect(AutoPause.pedaling(power: 4, cadence: 2), isFalse);
      expect(AutoPause.pedaling(), isFalse, reason: 'ohne Messwerte (Trainer weg)');
    });

    test('Auf Strecken erst im Stand, in einer Einheit sofort', () {
      expect(AutoPause.idle(power: 0, cadence: 0, speed: 9, workoutClock: false), isFalse, reason: 'rollt noch');
      expect(AutoPause.idle(power: 0, cadence: 0, speed: 0.5, workoutClock: false), isTrue);
      expect(AutoPause.idle(power: 0, cadence: 0, speed: 9, workoutClock: true), isTrue);
      expect(AutoPause.idle(power: 180, cadence: 85, speed: 0, workoutClock: true), isFalse);
    });
  });

  group('FTP-Test 20 Minuten (21.12.2026)', () {
    test('Ablauf: Einfahren, Öffner, locker, 20 Minuten an der FTP, Ausfahren', () {
      final workout = TwentyMinuteTest.workout(ftp: 250);
      expect(workout.segments.map((segment) => segment.seconds), [600, 180, 300, 1200, 300]);
      expect(workout.totalSeconds, 2580);
      expect(workout.segments[3].startWatts, 250);
      expect(workout.segments[1].startWatts, 250);
      expect(workout.segments.first.startWatts, 125);
      expect(TwentyMinuteTest.workout().segments[3].startWatts, 200, reason: 'ohne FTP 200 W');
    });

    test('FTP = 95 % des besten 20-Minuten-Schnitts', () {
      final watts = [
        for (var second = 0; second < 900; second++) 150,
        for (var second = 0; second < 1200; second++) 280,
        for (var second = 0; second < 300; second++) 100,
      ];
      expect(TwentyMinuteTest.ftp(watts), 266);
      expect(TwentyMinuteTest.ftp([for (var second = 0; second < 1199; second++) 300]), isNull);
    });
  });

  group('FTP-Rampentest', () {
    test('Stufen ab halber FTP', () {
      expect(RampTest.startWatts(null), 100);
      expect(RampTest.startWatts(250), 130);
      final workout = RampTest.workout(ftp: 250);
      expect(workout.segments.first.seconds, RampTest.warmupSeconds);
      expect(workout.segments[1].startWatts, 130);
      expect(workout.segments[2].startWatts, 150);
    });

    test('FTP = 75 % der besten Minute', () {
      final watts = [for (var second = 0; second < 600; second++) 100 + second ~/ 60 * 20];
      // Beste Minute: 280 W → FTP 210 W.
      expect(RampTest.ftp(watts), 210);
      expect(RampTest.ftp(List.filled(30, 300)), isNull);
    });

    test('Start und Schritt je nach FTP', () {
      const cases = <int?, (int, int)>{
        180: (90, 20),
        250: (130, 20),
        null: (100, 20),
        150: (80, 20),
        140: (70, 10),
        80: (50, 10),
      };
      for (final MapEntry(key: ftp, value: (start, step)) in cases.entries) {
        expect((RampTest.startWatts(ftp), RampTest.stepWattsFor(ftp)), (start, step), reason: 'FTP $ftp');
        final segments = RampTest.workout(ftp: ftp).segments;
        expect((segments[1].startWatts, segments[2].startWatts), (start, start + step), reason: 'FTP $ftp');
      }
    });

    List<RideSample> seconds(int count, {int? power = 200, double? cadence = 90}) =>
        List.filled(count, RideSample(power: power, cadence: cadence));

    bool exhausted(List<RideSample> recent, {int elapsed = 900}) =>
        RampTest.exhausted(elapsed: elapsed, recent: recent, targetWatts: 200);

    test('Gehaltene Zielleistung beendet den Test nie, egal welche Trittfrequenz', () {
      for (final cadence in <double?>[null, 0, 40]) {
        expect(exhausted(seconds(20, cadence: cadence)), isFalse, reason: 'Trittfrequenz $cadence');
        expect(exhausted(seconds(20, power: 100, cadence: cadence)), isFalse, reason: 'halbe Zielleistung $cadence');
      }
    });

    test('Zehn Sekunden unter der halben Zielleistung ohne verwertbare Trittfrequenz beenden den Test', () {
      for (final cadence in <double?>[null, 0, 40]) {
        final weak = seconds(10, power: 99, cadence: cadence);
        expect(exhausted([...seconds(5), ...weak]), isTrue, reason: 'Trittfrequenz $cadence');
        expect(exhausted([...seconds(5), ...weak.skip(1)]), isFalse, reason: 'neun Sekunden, $cadence');
        expect(exhausted([...weak.skip(1), ...seconds(1)]), isFalse, reason: 'letzte Sekunde getreten, $cadence');
      }
      expect(exhausted(seconds(10, power: 99, cadence: 50)), isFalse);
    });

    test('Ohne Leistung am Rad zählt jede Sekunde, auch mit stehengebliebener Trittfrequenz', () {
      expect(exhausted(seconds(10, power: 0, cadence: 80)), isTrue);
      expect(exhausted(seconds(10, power: AutoPause.minWatts - 1, cadence: 80)), isTrue);
      expect(exhausted(seconds(9, power: 0, cadence: 80)), isFalse);
    });

    test('Fehlende Leistung beendet den Test nicht', () {
      expect(exhausted(seconds(20, power: null, cadence: 0)), isFalse);
      expect(exhausted([...seconds(9, power: 0), ...seconds(1, power: null, cadence: null)]), isFalse);
    });

    test('Frühestens nach Einfahren und einer Stufe', () {
      final stopped = seconds(10, power: 0, cadence: 0);
      expect(exhausted(stopped, elapsed: 359), isFalse);
      expect(exhausted(stopped, elapsed: 360), isTrue);
    });

    test('Eine FTP erst ab drei vollen Stufen mit Leistung', () {
      final warmup = List.filled(RampTest.warmupSeconds, 100);
      expect(RampTest.ftpOfRide([...warmup, ...List.filled(179, 200), ...List.filled(30, 0)]), isNull);
      expect(RampTest.ftpOfRide([...warmup, ...List.filled(180, 200)]), 150);
      expect(RampTest.ftpOfRide([...List.filled(300, 400), ...List.filled(180, 200)]), 150);
    });
  });

  group('Auswertung', () {
    test('Schnitte, Höchstwerte und normalisierte Leistung', () {
      final samples = [
        for (var second = 0; second < 120; second++)
          RideSample(
            power: second < 60 ? 100 : 300,
            cadence: 90,
            heartRate: second < 60 ? 120 : 160,
            distance: second * 10.0,
          ),
      ];
      final summary = RideSummary.of(samples);
      expect(summary.seconds, 120);
      expect(summary.averagePower, 200);
      expect(summary.maxPower, 300);
      expect(summary.bestMinutePower, 300);
      expect(summary.normalizedPower, greaterThan(summary.averagePower!));
      expect(summary.averageHeartRate, 140);
      expect(summary.maxHeartRate, 160);
      expect(summary.averageCadence, 90);
      expect(summary.kilojoules, 24);
      expect(summary.distanceMeters, 1190);
    });

    test('Leere Fahrt', () {
      final summary = RideSummary.of(const []);
      expect(summary.seconds, 0);
      expect(summary.averagePower, isNull);
      expect(summary.normalizedPower, isNull);
    });

    test('Gekoppeltes Gerät', () {
      const device = PairedTrainerDevice(id: 'AA:BB', name: 'D100');
      expect(PairedTrainerDevice.fromJson(device.toJson()), device);
      const click = PairedTrainerDevice(id: 'CC:DD', name: 'Zwift Click', zwiftKind: ZwiftDeviceKind.clickV2Right);
      expect(PairedTrainerDevice.fromJson(click.toJson()), click);
      expect(PairedTrainerDevice.fromJson({'id': ''}), isNull);
    });
  });

  group('Einheit während der Fahrt ändern', () {
    const workout = TrainerWorkout(
      title: 'Test',
      segments: [
        TrainerSegment(seconds: 101, startWatts: 100, endWatts: 200, kind: WorkoutStepKind.warmup),
        TrainerSegment(seconds: 60, startWatts: 250, kind: WorkoutStepKind.interval, target: '100 % FTP'),
        TrainerSegment(seconds: 60, startWatts: 120, kind: WorkoutStepKind.recovery),
      ],
    );

    test('Abschnitt überspringen: der nächste beginnt sofort, Gefahrenes bleibt', () {
      final skipped = workout.skipping(51);
      expect(skipped.totalSeconds, 51 + 120);
      expect(skipped.at(50)!.targetWatts, 150);
      expect(skipped.at(51)!.index, 1);
      expect(skipped.at(51)!.secondsIn, 0);
      // Genau am Anfang eines Abschnitts fällt er ganz weg.
      expect(workout.skipping(101).segments, hasLength(2));
      expect(workout.skipping(101).at(101)!.targetWatts, 120);
      expect(identical(workout.skipping(170), workout), isTrue, reason: 'letzter Abschnitt');
    });

    test('Watt ab dem laufenden Abschnitt, mehrfach ohne Rundungsfehler', () {
      final more = workout.withIntensity(110, base: workout, from: 1);
      expect(more.segments[0].endWatts, 200);
      expect(more.segments[1].startWatts, 275);
      expect(more.segments[1].target, isEmpty);
      expect(more.segments[2].startWatts, 132);
      final back = more.withIntensity(100, base: workout, from: 1);
      expect(back.segments[1].startWatts, 250);
      expect(back.segments[1].target, '100 % FTP');
    });
  });
}
