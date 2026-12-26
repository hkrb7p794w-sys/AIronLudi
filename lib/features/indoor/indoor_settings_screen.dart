import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import 'indoor_bike_views.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';

class IndoorSettingsScreen extends ConsumerWidget {
  const IndoorSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(indoorRideProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Einstellungen zur Fahrt'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('quads:autopause'),
                value: ride.autoPause,
                onChanged: ride.setAutoPause,
                secondary: const Icon(Icons.pause_circle_outline),
                title: Text(tr('Automatische Pause')),
                subtitle: Text(tr('Die Zeit läuft ab dem ersten Tritt und hält an, wenn du stehst.')),
              ),
              _CueRow(ride: ride),
              BikeTypeTile(ride: ride),
              const BikeFeelTile(),
            ],
          ),
        ],
      ),
    );
  }
}

class _CueRow extends StatelessWidget implements LeadingFormRow {
  const _CueRow({required this.ride});

  static Map<RideCueMode, String> get _labels => {
    RideCueMode.off: tr('Aus'),
    RideCueMode.tones: tr('Töne'),
    RideCueMode.voice: tr('Ansagen'),
  };
  static const _segmentPadding = 32.0;
  static const _stackedStyle = ButtonStyle(
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(LiquidRadii.inner))),
    ),
  );

  final IndoorRideController ride;

  bool _fitsSideBySide(BuildContext context, double width) {
    final style = Theme.of(context).segmentedButtonTheme.style?.textStyle?.resolve(const {});
    var widest = 0.0;
    for (final label in _labels.values) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return (widest + _segmentPadding) * _labels.length <= width;
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(leading: Icon(Icons.record_voice_over_outlined), title: Text(tr('Ansagen und Töne'))),
      Padding(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.l, 0, LiquidSpacing.l, LiquidSpacing.m),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked = !_fitsSideBySide(context, constraints.maxWidth);
            return SegmentedButton<RideCueMode>(
              key: const ValueKey('quads:ansagen'),
              showSelectedIcon: false,
              direction: stacked ? Axis.vertical : Axis.horizontal,
              style: stacked ? _stackedStyle : null,
              segments: [
                for (final entry in _labels.entries) ButtonSegment(value: entry.key, label: SegmentLabel(entry.value)),
              ],
              selected: {ride.cues},
              onSelectionChanged: (value) => ride.setCues(value.single),
            );
          },
        ),
      ),
    ],
  );
}
