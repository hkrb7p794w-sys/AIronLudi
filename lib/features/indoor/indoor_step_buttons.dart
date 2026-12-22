import 'package:flutter/material.dart';

import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Zwei große Knöpfe zum Schalten bzw. Ändern der Watt, in der Mitte auf Wunsch der Gang.
class IndoorStepButtons extends StatelessWidget {
  const IndoorStepButtons({
    super.key,
    required this.downLabel,
    required this.upLabel,
    required this.onDown,
    required this.onUp,
    required this.center,
  });

  final String downLabel;
  final String upLabel;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    // Wenig Innenabstand und eine Zeile: „Leichter“/„Schwerer“ sollen nie mitten im Wort umbrechen; bei großer Schrift
    // wird der Text eher etwas kleiner.
    final size = FilledButton.styleFrom(
      minimumSize: const Size(64, 56),
      padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.s),
    );
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: FilledButton.tonalIcon(
              key: const ValueKey('quads:runter'),
              style: tonalButtonStyle(context, size),
              onPressed: onDown,
              icon: const Icon(Icons.remove),
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(downLabel, maxLines: 1)),
            ),
          ),
          if (center case final center?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.m),
              // Bei großer Schrift nie breiter als ein gutes Drittel, sonst bleibt für die Knöpfe kein Platz.
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.36),
                child: FittedBox(fit: BoxFit.scaleDown, child: center),
              ),
            )
          else
            const SizedBox(width: LiquidSpacing.m),
          Expanded(
            child: FilledButton.tonalIcon(
              key: const ValueKey('quads:hoch'),
              style: tonalButtonStyle(context, size),
              onPressed: onUp,
              icon: const Icon(Icons.add),
              label: FittedBox(fit: BoxFit.scaleDown, child: Text(upLabel, maxLines: 1)),
            ),
          ),
        ],
      ),
    );
  }
}
