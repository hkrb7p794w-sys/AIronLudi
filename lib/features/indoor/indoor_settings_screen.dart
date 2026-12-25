import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import 'indoor_bike_views.dart';
import 'indoor_providers.dart';

class IndoorSettingsScreen extends ConsumerWidget {
  const IndoorSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ride = ref.watch(indoorRideProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Einstellungen zur Fahrt')),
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
                title: const Text('Automatische Pause'),
                subtitle: const Text('Die Zeit läuft ab dem ersten Tritt und hält an, wenn du stehst.'),
              ),
              ListTile(
                leading: const Icon(Icons.record_voice_over_outlined),
                title: const Text('Ansagen und Töne'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: LiquidSpacing.s),
                  child: SegmentedButton<RideCueMode>(
                    key: const ValueKey('quads:ansagen'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: RideCueMode.off, label: Text('Aus')),
                      ButtonSegment(value: RideCueMode.tones, label: Text('Töne')),
                      ButtonSegment(value: RideCueMode.voice, label: Text('Ansagen')),
                    ],
                    selected: {ride.cues},
                    onSelectionChanged: (value) => ride.setCues(value.single),
                  ),
                ),
              ),
              BikeTypeTile(ride: ride),
              const BikeFeelTile(),
            ],
          ),
        ],
      ),
    );
  }
}
