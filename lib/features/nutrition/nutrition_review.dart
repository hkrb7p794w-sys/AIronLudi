part of 'nutrition_controller.dart';

extension NutritionReview on NutritionController {
  Future<void> review({
    required List<StoredMeal> meals,
    required List<GarminActivity> activities,
    required String recovery,
  }) async {
    final targets = this.targets;
    if (targets == null) return;
    if (!_ai.isConfigured) {
      errorMessage = AIClientError.notConfigured.message;
      _changed();
      return;
    }
    final reviewedDay = day;
    await _work(() async {
      final todays = meals.where((meal) => meal.day == day).toList();
      final input = L10n.inGerman(() {
        // Saisonplan: Wochentag, Phase und Fixpunkte aus dem Plan; sonst Ziel und eigene Einheiten des Tages.
        final String weekdayName;
        final String phaseName;
        final List<String> plannedTexts;
        if (_settings.profile.mode == ProfileMode.season) {
          final week = WeeklyVolume.from(activities, weekContaining: day);
          final plan = SeasonPlan.state(today: day, config: _settings.season, week: week);
          weekdayName = plan.weekday;
          phaseName = plan.phase.rawValue;
          plannedTexts = [for (final item in plan.todayFixed) item.text];
        } else {
          final weekday = Weekday.of(day);
          weekdayName = weekday.long;
          phaseName = _settings.coachingProfile.goal.label;
          plannedTexts = [for (final slot in _settings.schedule(day).slots(weekday)) slot.title];
        }
        final training = [
          for (final activity in activities.where((activity) => activity.day == day))
            '${activity.name ?? activity.typeKey ?? 'Aktivität'} ${((activity.durationSeconds ?? 0) / 60).round()} min'
                '${activity.trainingLoad == null ? '' : ', Belastung ${activity.trainingLoad!.round()}'}',
        ];
        return {
          'weekday': weekdayName,
          'time': DateFormat.Hm('de_DE').format(_clock()),
          'dayType': targets.dayType.label,
          'dayTypeSource': targets.source.rawValue,
          'phase': phaseName,
          'training': training,
          'planned': plannedTexts,
          'recovery': recovery,
          'goal': _settings.nutrition.goal.label,
          'diet': _settings.nutrition.diet.label,
          'mealCount': todays.length.toDouble(),
          'meals': [for (final meal in todays) '${meal.category.label}: ${meal.title}'],
          'nutrients': [
            for (final nutrient in Nutrient.values)
              if (targets.values[nutrient] case final target?)
                {
                  'label': nutrient.label,
                  'unit': nutrient.unit,
                  // Unbekannt (keine Angabe) statt 0, bei Lücken mit Zahl der Einträge ohne Angabe.
                  'actual': intake.isUnknown(nutrient) ? null : totals[nutrient] ?? 0,
                  'target': target,
                  'upperLimit': nutrient.isUpperLimit,
                  if (nutrient.isReference) 'reference': true,
                  if (intake.isPartial(nutrient)) 'missing': intake.missingCount(nutrient),
                },
          ],
          'evidence': CoachingNote.evidenceInput(NutritionController.reviewEvidence),
        };
      });
      final response = await _ai.run('nutrition_review', input: input);
      _latestReview = (
        day: reviewedDay,
        points: CoachingNote.points(response.output),
        sources: CoachingNote.sources(response.output),
        model: response.model,
      );
    });
  }
}
