import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'record_providers.dart';

/// Runden, Ansagen und Verhalten der Aufzeichnung.
class RecordSettingsScreen extends ConsumerWidget {
  const RecordSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(recordProvider);
    final settings = record.settings;
    final change = record.updateSettings;
    // Laut vorlesen, was die Wahl bedeutet: ein Beispiel mit runden Zahlen.
    const lap = TrackLap(
      number: 3,
      meters: 1000,
      seconds: 332,
      totalMeters: 3000,
      totalSeconds: 1000,
      averageHeartRate: 148,
    );
    final example = TrackCues.lap(const TrackLapEvent(lap, lap), sport: TrackSport.run, fields: settings.fields);
    return Scaffold(
      appBar: AppBar(title: const Text('Aufzeichnung')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: 'Runden',
            footer:
                'Nach jeder Runde kommt eine Ansage, und die Runde steht in der Auswertung. Unterwegs setzt du mit '
                '„Runde“ jederzeit eine eigene. Änderungen gelten ab der nächsten Aufzeichnung.',
            children: [
              for (final sport in TrackSport.values)
                MenuPickerTile<int>(
                  key: ValueKey('aufzeichnung:runde-${sport.rawValue}'),
                  title: sport.label,
                  value: settings.lapMeters(sport) ?? 0,
                  values: [0, ...sport.lapChoices],
                  label: TrackFormat.lapLength,
                  onChanged: (meters) => change(settings.withLap(sport, meters)),
                ),
            ],
          ),
          FormSection(
            header: 'Ansagen',
            footer: settings.voice
                ? 'Zum Beispiel: „${example.speech}“ Musik wird währenddessen leiser.'
                : 'Ohne Ansagen bleibt auch die Navigation entlang einer Route stumm.',
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:ansagen'),
                title: const Text('Ansagen'),
                subtitle: const Text('Auch bei gesperrtem Bildschirm und über Kopfhörer'),
                value: settings.voice,
                onChanged: (on) => change(settings.copyWith(voice: on)),
              ),
              if (settings.voice) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text('Nach der Strecke folgt', style: AppText.callout(context)),
                      FlowChips<TrackCueField>(
                        items: TrackCueField.values,
                        label: (field) => field.label,
                        isSelected: settings.fields.contains,
                        onToggle: (field) => change(
                          settings.copyWith(
                            // Reihenfolge der Ansage steht in `TrackCues`, hier zählt nur, was dabei ist.
                            fields: settings.fields.contains(field)
                                ? settings.fields.difference({field})
                                : {...settings.fields, field},
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                MenuPickerTile<int>(
                  key: const ValueKey('aufzeichnung:zeitansage'),
                  title: 'Zusätzlich nach Zeit',
                  value: settings.cueMinutes ?? 0,
                  values: const [0, ...TrackSettings.minuteChoices],
                  label: (minutes) => minutes == 0 ? 'Aus' : 'alle $minutes min',
                  onChanged: (minutes) => change(settings.copyWith(cueMinutes: () => minutes == 0 ? null : minutes)),
                ),
              ],
            ],
          ),
          FormSection(
            header: 'Unterwegs',
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:countdown'),
                title: const Text('Countdown vor dem Start'),
                subtitle: const Text('Drei Sekunden, um das Telefon einzustecken'),
                value: settings.countdown,
                onChanged: (on) => change(settings.copyWith(countdown: on)),
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:auto-pause'),
                title: const Text('Automatische Pause'),
                subtitle: const Text('Hält die Zeit an, solange du stehst, etwa an der Ampel; nicht bei Intervallen'),
                value: settings.autoPause,
                onChanged: (on) => change(settings.copyWith(autoPause: on)),
              ),
              SwitchListTile.adaptive(
                title: const Text('Bildschirm anlassen'),
                subtitle: const Text('Praktisch in der Lenkerhalterung, braucht mehr Akku'),
                value: settings.keepScreenOn,
                onChanged: (on) => change(settings.copyWith(keepScreenOn: on)),
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:sperrbildschirm'),
                title: const Text('Auf dem Sperrbildschirm zeigen'),
                subtitle: const Text('Strecke, Zeit und Pace mit Pause-Knopf'),
                value: settings.liveActivity,
                onChanged: (on) => change(settings.copyWith(liveActivity: on)),
              ),
            ],
          ),
          if (ref.watch(coachSettingsProvider).reminders case final reminders
              when !reminders.offRoute || !reminders.routeArrival)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'Mitteilungen entlang einer Route schaltest du unter Ich › Mitteilungen ein.',
                style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
              ),
            ),
        ],
      ),
    );
  }
}
