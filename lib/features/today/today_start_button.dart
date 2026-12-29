import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/tokens.dart';
import '../plan/start_unit.dart';
import '../plan/today_start.dart';
import '../subscription/plus_views.dart';

void startFromToday(BuildContext context, UnitStart start) {
  final settings = ProviderScope.containerOf(context, listen: false).read(coachSettingsProvider);
  start.start(context);
  if (start.place case final place? when !start.locked) settings.lastBikePlace = place.name;
}

class TodayStartButton extends StatelessWidget {
  const TodayStartButton({
    super.key,
    required this.title,
    required this.start,
    required this.highlighted,
    required this.paused,
  });

  final String title;
  final TodayStart start;
  final bool highlighted;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final primary = start.primary;
    final overrides = paused && !start.resumesGym;
    final style = UnitStartSection.buttonStyle.copyWith(
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          FilledButton.icon(
            style: highlighted ? style : tonalButtonStyle(context, style),
            onPressed: () => startFromToday(context, primary),
            icon: Icon(primary.icon),
            label: Text(
              overrides ? tr('Trotzdem starten') : primary.label,
              semanticsLabel: overrides ? tr('Trotzdem starten: {0}', [title]) : null,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          if (start.secondary case final secondary?)
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              onPressed: () => startFromToday(context, secondary),
              icon: secondary.locked ? const PlusLock() : null,
              iconAlignment: IconAlignment.end,
              label: Text(secondary.label, textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }
}
