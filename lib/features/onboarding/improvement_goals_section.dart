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

class ImprovementGoalsSection extends StatelessWidget {
  const ImprovementGoalsSection({
    super.key,
    required this.showsRun,
    required this.showsWeight,
    required this.runDistance,
    required this.runPace,
    required this.restingHeartRate,
    required this.targetWeight,
    required this.weeks,
  });

  final bool showsRun;
  final bool showsWeight;
  final TextEditingController runDistance;
  final TextEditingController runPace;
  final TextEditingController restingHeartRate;
  final TextEditingController targetWeight;
  final TextEditingController weeks;

  static const _decimal = TextInputType.numberWithOptions(decimal: true);

  static bool _isUnreadableNumber(String text) {
    if (text.trim().isEmpty) return false;
    final value = parseNumber(text);
    return value == null || !value.isFinite || value <= 0;
  }

  static bool _isUnreadablePace(String text) => text.trim().isNotEmpty && (TimeText.seconds(text) ?? 0) <= 0;

  bool get isReadable =>
      !(showsRun && (_isUnreadableNumber(runDistance.text) || _isUnreadablePace(runPace.text))) &&
      !(showsWeight && _isUnreadableNumber(targetWeight.text));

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
          error: _isUnreadableNumber(runDistance.text) ? tr('Bitte die Strecke als Zahl angeben.') : null,
        ),
        OnboardingField(
          runPace,
          Units.isImperial
              ? tr('Wunschtempo in Minuten je Meile (z. B. 9:15)')
              : tr('Wunschtempo in min/km (z. B. 5:45)'),
          keyboard: TextInputType.datetime,
          error: _isUnreadablePace(runPace.text) ? tr('Bitte die Pace als Minuten:Sekunden angeben.') : null,
        ),
      ],
      OnboardingField(restingHeartRate, tr('Ruhepuls senken auf … bpm'), keyboard: TextInputType.number),
      if (showsWeight) ...[
        OnboardingField(
          targetWeight,
          Units.isImperial ? tr('Zielgewicht in Pfund') : tr('Zielgewicht in kg'),
          keyboard: _decimal,
          error: _isUnreadableNumber(targetWeight.text) ? tr('Bitte das Gewicht als Zahl angeben.') : null,
        ),
        OnboardingField(weeks, tr('In wie vielen Wochen? (optional)'), keyboard: TextInputType.number),
      ],
    ],
  );
}
