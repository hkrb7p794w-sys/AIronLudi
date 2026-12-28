import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/day_change.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../endurance/endurance_controller.dart';
import '../gym/gym_providers.dart';
import '../gym/gym_screen.dart';
import '../indoor/indoor_providers.dart';
import 'start_unit.dart';

final class TodayStart {
  const TodayStart(this.primary, {this.secondary});

  final UnitStart primary;
  final UnitStart? secondary;

  bool get resumesGym => identical(primary, _resumeGym);

  static TodayStart? ofFocus(TodayFocusItem item, WidgetRef ref, {required bool ranToday}) {
    final season = ref.watch(coachSettingsProvider).profile.mode == ProfileMode.season;
    return _resolve(item, ref, ranToday: ranToday, season: season);
  }

  static TodayStart? ofSeason(TodayPlanItem item, WidgetRef ref, {required bool ranToday}) =>
      _resolve(TodayFocus.seasonItem(item), ref, ranToday: ranToday, season: true);

  static TodayStart? _resolve(TodayFocusItem item, WidgetRef ref, {required bool ranToday, required bool season}) {
    final isStrength = item.sport == TrainingSport.strength || item.workoutName != null;
    if (isStrength && ref.watch(gymControllerProvider.select((gym) => gym.active != null))) {
      return TodayStart(_resumeGym);
    }
    if ((item.status?.counts ?? false) || item.decisionOpen) return null;
    if (isStrength) return TodayStart(_gym(item, ref, season: season));
    return switch (item.sport) {
      TrainingSport.run => ranToday ? null : TodayStart(_run(item, ref, season: season)),
      TrainingSport.bike => _bike(item, ref, season: season),
      _ => null,
    };
  }

  /// Je Sprache genau ein Objekt: [resumesGym] und die Hervorhebung vergleichen mit `identical`.
  static final _resumeGyms = <AppLanguage, UnitStart>{};

  static UnitStart get _resumeGym => _resumeGyms.putIfAbsent(
    L10n.language,
    () =>
        UnitStart(label: tr('Gym fortsetzen'), icon: Icons.play_arrow, open: () => const GymScreen(startWorkout: true)),
  );

  static UnitStart _gym(TodayFocusItem item, WidgetRef ref, {required bool season}) {
    if (!season) return UnitStart.gym(() => const GymScreen(openNextRoutine: true));
    final workout = ref
        .watch(gymControllerProvider.select((gym) => gym.plan.workouts))
        .where((workout) => workout.name == item.workoutName)
        .firstOrNull;
    return UnitStart.gym(() => GymScreen(openWorkout: workout));
  }

  static UnitStart _run(TodayFocusItem item, WidgetRef ref, {required bool season}) {
    if (_isEndurance(item)) return UnitStart.record(TrackSport.run, workout: _enduranceSteps(item, ref));
    final unit = season ? _seasonUnit(item, ref) : null;
    return UnitStart.record(TrackSport.run, workout: unit == null ? null : UnitStart.workoutOf(unit));
  }

  static TodayStart _bike(TodayFocusItem item, WidgetRef ref, {required bool season}) {
    final hasIndoor = ref.watch(appAccessProvider.select((access) => access.hasIndoor));
    final indoor = UnitStart.indoor(
      option: _indoorOption(item, ref, season: season),
      locked: !hasIndoor,
    );
    final outdoor = UnitStart.record(TrackSport.bike, workout: _isEndurance(item) ? _enduranceSteps(item, ref) : null);
    if (!hasIndoor) return TodayStart(outdoor, secondary: indoor);
    return switch (BikePlace.named(ref.watch(coachSettingsProvider).lastBikePlace)) {
      BikePlace.indoor => TodayStart(indoor, secondary: outdoor),
      BikePlace.outdoor => TodayStart(outdoor, secondary: indoor),
    };
  }

  static IndoorPlanOption? _indoorOption(TodayFocusItem item, WidgetRef ref, {required bool season}) {
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    if (_isEndurance(item)) {
      final slot = _slot(item, ref);
      return slot == null ? null : IndoorPlan.forSlot(slot, today: ref.watch(currentDayProvider), ftp: ftp);
    }
    final unit = season ? _seasonUnit(item, ref) : null;
    return unit == null ? null : IndoorPlan.forUnit(unit, ftp: ftp, when: tr('Heute'));
  }

  static bool _isEndurance(TodayFocusItem item) => item.id.startsWith(TodayFocus.enduranceItemPrefix);

  static PlanSlot? _slot(TodayFocusItem item, WidgetRef ref) =>
      ref.watch(enduranceControllerProvider).plan?.slot(item.id.substring(TodayFocus.enduranceItemPrefix.length));

  static TrackWorkout? _enduranceSteps(TodayFocusItem item, WidgetRef ref) {
    final slot = _slot(item, ref);
    return slot == null ? null : TrackWorkout.ofEndurance(slot.current);
  }

  static PlannedUnit? _seasonUnit(TodayFocusItem item, WidgetRef ref) {
    if (item.unitKind == null) return null;
    final schedule = ref.watch(seasonScheduleProvider);
    final week = schedule?.week(ref.watch(currentDayProvider));
    if (schedule == null || week == null) return null;
    final settings = ref.watch(coachSettingsProvider);
    return schedule
        .units(week, config: settings.season, decisions: settings.competitionDecisions)
        .where((unit) => unit.kind == item.unitKind)
        .firstOrNull;
  }
}
