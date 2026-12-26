import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/liquid.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import 'record_providers.dart';
import 'record_screen.dart';

/// Laufende Aufzeichnung über den Reitern: Strecke und Zeit, ein Tippen öffnet sie wieder.
class RecordBar extends ConsumerWidget {
  const RecordBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(recordProvider.select((record) => record.isRunning))) return const SizedBox.shrink();
    final record = ref.watch(recordProvider);
    final paused = record.isPaused;
    final values =
        '${TrackFormat.kilometers(record.distance)} ${Units.distanceUnit} · ${TrackFormat.clock(record.elapsed)}';
    final title = paused ? tr('{0}: Pause', [record.sport.title]) : tr('{0} läuft', [record.sport.title]);
    return Semantics(
      button: true,
      label: tr('{0}, {1}. Öffnen', [title, values]),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: LiquidSurface(
          key: const ValueKey('aufzeichnen:leiste'),
          strong: true,
          shadow: false,
          radius: LiquidRadii.inner,
          child: InkWell(
            onTap: () => RecordScreen.open(context, ref),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(
                      paused ? Icons.pause_circle_outline : AppSymbols.of(record.sport.symbol),
                      color: paused ? AppColors.of(context).caution : AppColors.of(context).good,
                    ),
                    Expanded(
                      child: Text(title, style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600)),
                    ),
                    Flexible(
                      child: Text(values, textAlign: TextAlign.end, style: AppText.callout(context)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
