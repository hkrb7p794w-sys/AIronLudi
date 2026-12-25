import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const free = AppAccess(edition: AppEdition.store, plan: AppPlan.free);
  const plus = AppAccess(edition: AppEdition.store, plan: AppPlan.plus);
  const private = AppAccess(edition: AppEdition.private, plan: AppPlan.free);
  const today = CalendarDay(2026, 12, 25);

  test('private App und Abo haben alles', () {
    for (final access in [plus, private]) {
      expect(ExerciseLibrary.all.every(access.canUseExercise), isTrue);
      expect(ExerciseLibrary.all.every((item) => access.canShowMotion(item.id)), isTrue);
      expect(access.canAddRoutines(50), isTrue);
      expect(access.canAddCustomExercise(50), isTrue);
      expect(access.hasMuscleMap, isTrue);
      expect(access.historyStart(today), isNull);
      expect(access.progressionExercises(['a', 'b', 'c']), {'a', 'b', 'c'});
    }
  });

  test('private App ohne Grenze bei KI-Plänen, Abo zwei je Kalendermonat', () {
    final december = List.filled(9, const CalendarDay(2026, 12, 1));
    expect(private.canCreateGymPlan(december, today: today), isTrue);
    expect(plus.canCreateGymPlan(december.take(1), today: today), isTrue);
    expect(plus.canCreateGymPlan(december.take(2), today: today), isFalse);
    expect(plus.canCreateGymPlan(december, today: const CalendarDay(2027, 1, 1)), isTrue);
    expect(free.canCreateGymPlan(const [], today: today), isTrue);
    expect(free.canCreateGymPlan([const CalendarDay(2025, 1, 1)], today: today), isFalse);
  });

  group('kostenlos', () {
    test('drei Pläne und drei eigene Übungen', () {
      expect(free.canAddRoutines(2), isTrue);
      expect(free.canAddRoutines(3), isFalse);
      expect(free.canAddRoutines(2, adding: 2), isFalse);
      expect(free.canAddCustomExercise(2), isTrue);
      expect(free.canAddCustomExercise(3), isFalse);
      expect(free.hasMuscleMap, isFalse);
    });

    test('Verlauf reicht drei Monate zurück, auch am Monatsende', () {
      expect(free.historyStart(today), const CalendarDay(2026, 9, 25));
      expect(free.historyStart(const CalendarDay(2026, 5, 31)), const CalendarDay(2026, 2, 28));
      expect(free.historyStart(const CalendarDay(2027, 1, 15)), const CalendarDay(2026, 10, 15));
      expect(free.showsHistory(const CalendarDay(2026, 9, 25), today: today), isTrue);
      expect(free.showsHistory(const CalendarDay(2026, 9, 24), today: today), isFalse);
    });

    test('ein Steigerungsvorschlag je Einheit', () {
      expect(free.progressionExercises(['kniebeuge', 'bankdruecken']), {'kniebeuge'});
      expect(free.progressionExercises(const []), isEmpty);
    });

    test('Listen enthalten nur echte Übungen, Animationen nur zu freien', () {
      expect(ExerciseLibrary.byID.keys, containsAll(AppAccess.freeExercises));
      expect(AppAccess.freeExercises, containsAll(AppAccess.freeMotions));
      expect(AppAccess.freeExercises.length, inInclusiveRange(110, 140));
      expect(AppAccess.freeMotions, hasLength(20));
    });

    test('jeder Muskel ist an jedem üblichen Gerät trainierbar', () {
      const usual = [Equipment.barbell, Equipment.dumbbell, Equipment.machine, Equipment.cable];
      final missing = <String>[];
      for (final group in MuscleGroup.values) {
        for (final equipment in usual) {
          bool fits(ExerciseInfo item) => item.group == group && item.equipment.contains(equipment);
          if (ExerciseLibrary.all.any(fits) && !ExerciseLibrary.all.any((i) => fits(i) && free.canUseExercise(i))) {
            missing.add('${group.name}/${equipment.name}');
          }
        }
      }
      expect(missing, isEmpty);
    });

    test('alle Übungen der fertigen Trainingspläne sind frei', () {
      final used = {for (final template in RoutineTemplates.slots.values) ...template.slots.expand((slot) => slot)};
      expect(used.difference(AppAccess.freeExercises), isEmpty);
    });

    test('eigene Übungen bleiben immer nutzbar', () {
      final own = ExerciseLibrary.byID['muscle_up']!;
      expect(free.canUseExercise(own), isFalse);
      expect(free.canUseExercise(own.copy()..isCustom = true), isTrue);
    });

    test('zu jeder gesperrten Übung gibt es eine freie für denselben Muskel', () {
      for (final item in ExerciseLibrary.all.where((item) => !free.canUseExercise(item))) {
        final other = free.freeAlternative(item);
        expect(other, isNotNull, reason: item.id);
        expect(other!.group, item.group);
        expect(free.canUseExercise(other), isTrue);
      }
      expect(free.freeAlternative(ExerciseLibrary.byID['pendlay_rudern']!)?.id, 'rudern_langhantel');
    });

    test('der fertige Startplan geht ganz, danach zählt die normale Grenze', () {
      const plan = ['Push', 'Pull', 'Beine', 'Oberkörper'];
      expect(free.canAdoptTemplates(existing: const [], templates: plan, adding: 4), isTrue);
      expect(free.canAdoptTemplates(existing: const ['Push', 'Pull', 'Beine'], templates: plan), isTrue);
      expect(free.canAdoptTemplates(existing: const ['Eigener', 'Pull', 'Beine'], templates: plan), isFalse);
      expect(free.canAdoptTemplates(existing: const ['Eigener', 'Pull'], templates: plan), isTrue);
      expect(
        AppAccess.everything.canAdoptTemplates(existing: List.filled(9, 'Eigener'), templates: plan, adding: 4),
        isTrue,
      );
    });

    test('KI ohne Abo nur zum Erfassen und für den einen Trainingsplan', () {
      for (final task in ['meal_analyze', 'meal_leftovers', 'nutrition_label', 'meal_amend', 'gym_plan', 'ping']) {
        expect(free.canAsk(task), isTrue, reason: task);
      }
      for (final task in ['coach_chat', 'ai_insights', 'daily_note', 'meal_now', 'weekly_recipes', 'neu']) {
        expect(free.canAsk(task), isFalse, reason: task);
        expect(AppAccess.everything.canAsk(task), isTrue, reason: task);
      }
    });

    test('Ausdauerplan, Ziele nach Training und Indoor-Rad nur im Abo', () {
      const plus = AppAccess(edition: AppEdition.store, plan: AppPlan.plus);
      for (final access in [plus, AppAccess.everything]) {
        expect([access.hasEndurancePlan, access.hasTrainingTargets, access.hasIndoor], everyElement(isTrue));
      }
      expect([free.hasEndurancePlan, free.hasTrainingTargets, free.hasIndoor], everyElement(isFalse));
    });
  });
}
