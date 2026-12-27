import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';

class OnboardingField extends StatelessWidget {
  const OnboardingField(this.controller, this.label, {super.key, this.keyboard, this.error});

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboard;
  final String? error;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, errorText: error, errorMaxLines: 3),
    ),
  );
}

abstract final class GoalInput {
  static bool isUnreadableAmount(String text, {bool allowsZero = false}) {
    if (text.trim().isEmpty) return false;
    final value = parseNumber(text);
    return value == null || !value.isFinite || value < 0 || (value == 0 && !allowsZero);
  }

  static bool isUnreadableCount(String text) => text.trim().isNotEmpty && (int.tryParse(text.trim()) ?? 0) <= 0;

  static bool isUnreadablePace(String text) => text.trim().isNotEmpty && (TimeText.seconds(text) ?? 0) <= 0;

  static bool isUnreadableTargetWeight(String text, double? kilograms) =>
      text.trim().isNotEmpty && (kilograms == null || !GoalRules.isTargetWeight(kilograms));
}

class ImprovementGoalsSection extends StatelessWidget {
  const ImprovementGoalsSection({
    super.key,
    required this.showsRun,
    required this.showsWeight,
    required this.runDistance,
    required this.runPace,
    required this.restingHeartRate,
    required this.targetWeight,
    required this.targetKilograms,
    required this.weeks,
    required this.runKilometers,
    required this.paceSeconds,
  });

  final bool showsRun;
  final bool showsWeight;
  final TextEditingController runDistance;
  final TextEditingController runPace;
  final TextEditingController restingHeartRate;
  final TextEditingController targetWeight;
  final double? targetKilograms;
  final TextEditingController weeks;
  final double? runKilometers;
  final int? paceSeconds;

  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  String? get _distanceError =>
      GoalInput.isUnreadableAmount(runDistance.text) ? tr('Bitte die Strecke als Zahl angeben.') : null;

  String? get _paceError =>
      GoalInput.isUnreadablePace(runPace.text) ? tr('Bitte die Pace als Minuten:Sekunden angeben.') : null;

  String? get _heartRateError => _countError(restingHeartRate);

  String? get _weightError =>
      GoalInput.isUnreadableTargetWeight(targetWeight.text, targetKilograms) ? GoalRules.targetWeightHint : null;

  String? get _weeksError => _countError(weeks);

  static String? _countError(TextEditingController field) =>
      GoalInput.isUnreadableCount(field.text) ? tr('Bitte eine ganze Zahl ab 1 angeben.') : null;

  bool get isReadable => [
    if (showsRun) ...[_distanceError, _paceError],
    _heartRateError,
    if (showsWeight) ...[_weightError, _weeksError],
  ].every((error) => error == null);

  ImprovementTargets targets(ImprovementTargets previous, {required bool forEvent}) {
    final enteredWeeks = _weeksError == null ? int.tryParse(weeks.text.trim()) : previous.weeksToTargetWeight;
    return ImprovementTargets(
      runDistanceKilometers: forEvent
          ? null
          : _distanceError == null
          ? runKilometers
          : previous.runDistanceKilometers,
      runPaceSecondsPerKilometer: forEvent
          ? null
          : _paceError == null
          ? paceSeconds
          : previous.runPaceSecondsPerKilometer,
      restingHeartRate: _heartRateError == null
          ? int.tryParse(restingHeartRate.text.trim())
          : previous.restingHeartRate,
      targetWeightKilograms: _weightError == null ? targetKilograms : previous.targetWeightKilograms,
      weeksToTargetWeight: enteredWeeks,
      targetWeightDate: enteredWeeks == null || enteredWeeks == previous.weeksToTargetWeight
          ? previous.targetWeightDate
          : null,
      weightPace: previous.weightPace,
    );
  }

  @override
  Widget build(BuildContext context) => FormSection(
    header: tr('Ziele (alles optional)'),
    footer: showsWeight
        ? tr('Das Tempo beim Gewicht begrenzt die App auf einen gesunden Bereich, auch wenn der Wunsch schneller wäre.')
        : null,
    children: [
      if (showsRun) ...[
        OnboardingField(
          runDistance,
          Units.isImperial ? tr('Strecke am Stück in Meilen (z. B. 6)') : tr('Strecke am Stück in km (z. B. 10)'),
          keyboard: _decimal,
          error: _distanceError,
        ),
        OnboardingField(
          runPace,
          Units.isImperial
              ? tr('Wunschtempo in Minuten je Meile (z. B. 9:15)')
              : tr('Wunschtempo in min/km (z. B. 5:45)'),
          keyboard: TextInputType.datetime,
          error: _paceError,
        ),
      ],
      OnboardingField(
        restingHeartRate,
        tr('Ruhepuls senken auf … bpm'),
        keyboard: TextInputType.number,
        error: _heartRateError,
      ),
      if (showsWeight) ...[
        OnboardingField(
          targetWeight,
          Units.isImperial ? tr('Zielgewicht in Pfund') : tr('Zielgewicht in kg'),
          keyboard: _decimal,
          error: _weightError,
        ),
        OnboardingField(
          weeks,
          tr('In wie vielen Wochen? (optional)'),
          keyboard: TextInputType.number,
          error: _weeksError,
        ),
      ],
    ],
  );
}
