import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_ride_controller.dart';

/// Zeile „Rad“ (Wunsch vom 21.12.2026): Radtyp für Tempo und Widerstand wie draußen – Rennrad, Zeitfahrrad, Gravel,
/// Mountainbike oder Trekkingrad.
class BikeTypeTile extends StatelessWidget {
  const BikeTypeTile({super.key, required this.ride});

  final IndoorRideController ride;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: ride, builder: _tile);

  Widget _tile(BuildContext context, Widget? _) {
    final bike = ride.setup.bike;
    return ListTile(
      key: const ValueKey('quads:rad'),
      leading: const Icon(Icons.pedal_bike_outlined),
      title: const Text('Rad'),
      subtitle: Text('${bike.label} · ${bike.detail}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final chosen = await showBikeTypeSheet(context, selected: bike);
        if (chosen != null) ride.setBike(chosen);
      },
    );
  }
}

/// Auswahl des Radtyps mit kurzer Erklärung, was er verändert.
Future<BikeType?> showBikeTypeSheet(BuildContext context, {required BikeType selected}) =>
    showModalBottomSheet<BikeType>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: LiquidSpacing.l),
          child: RadioGroup<BikeType>(
            groupValue: selected,
            onChanged: (value) => Navigator.of(context).pop(value),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.l),
                  child: Text('Rad', style: AppText.title(context)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    LiquidSpacing.l,
                    LiquidSpacing.s,
                    LiquidSpacing.l,
                    LiquidSpacing.m,
                  ),
                  child: Text(
                    'Luftwiderstand, Rollwiderstand und Gewicht des Rads bestimmen Tempo und Widerstand – wie draußen: '
                    'Mit dem Gravelbike brauchst du für dasselbe Tempo mehr Watt als mit dem Zeitfahrrad. Feste Watt '
                    'und Workouts im ERG ändern nur das Tempo.',
                    style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                  ),
                ),
                for (final bike in BikeType.values)
                  RadioListTile<BikeType>(
                    key: ValueKey('quads:rad-${bike.name}'),
                    value: bike,
                    title: Text(bike.label),
                    subtitle: Text('${bike.detail} · ${_speedAt200(bike)} km/h bei 200 W in der Ebene'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

/// Tempo bei 200 W in der Ebene (75 kg) – zum Vergleich der Räder.
String _speedAt200(BikeType bike) =>
    GermanFormat.decimal(CyclingPhysics.steadySpeed(200, 0, RideSetup.forBike(bike)) * 3.6);
