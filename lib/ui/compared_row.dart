import 'package:flutter/material.dart';

import 'tokens.dart';

/// Kennzahl mit dem Wert des Zeitraums davor in Klammern. Bei großer Schrift rutscht der Wert unter den Namen.
class ComparedRow extends StatelessWidget {
  const ComparedRow({super.key, required this.label, required this.value, required this.previous});

  final String label;
  final String value;
  final String previous;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(label),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: value),
              TextSpan(
                text: '  ($previous)',
                style: TextStyle(color: AppColors.muted(context)),
              ),
            ],
          ),
          style: AppText.body(context),
        ),
      ],
    ),
  );
}
