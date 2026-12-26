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
    final lap = TrackLap(
      number: 3,
      meters: Units.splitMeters,
      seconds: 332,
      totalMeters: 3 * Units.splitMeters,
      totalSeconds: 1000,
      averageHeartRate: 148,
    );
    final example = TrackCues.lap(TrackLapEvent(lap, lap), sport: TrackSport.run, fields: settings.fields);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Aufzeichnung'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Runden'),
            footer: tr(
              'Nach jeder Runde kommt eine Ansage, und die Runde steht in der Auswertung. Unterwegs setzt du mit '
              '„Runde“ jederzeit eine eigene. Änderungen gelten ab der nächsten Aufzeichnung.',
            ),
            children: [
              for (final sport in TrackSport.values)
                MenuPickerTile<int>(
                  key: ValueKey('aufzeichnung:runde-${sport.rawValue}'),
                  title: sport.label,
                  value: settings.lapChoice(sport),
                  values: [0, ...sport.lapChoices],
                  label: TrackFormat.lapLength,
                  onChanged: (meters) => change(settings.withLap(sport, meters)),
                ),
            ],
          ),
          FormSection(
            header: tr('Ansagen'),
            footer: settings.voice
                ? tr('Zum Beispiel: „{0}“ Musik wird währenddessen leiser.', [example.speech])
                : tr('Ohne Ansagen bleibt auch die Navigation entlang einer Route stumm.'),
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:ansagen'),
                title: Text(tr('Ansagen')),
                subtitle: Text(tr('Auch bei gesperrtem Bildschirm und über Kopfhörer')),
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
                      Text(tr('Nach der Strecke folgt'), style: AppText.callout(context)),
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
                  title: tr('Zusätzlich nach Zeit'),
                  value: settings.cueMinutes ?? 0,
                  values: const [0, ...TrackSettings.minuteChoices],
                  label: (minutes) => minutes == 0 ? tr('Aus') : tr('alle {0} min', [minutes]),
                  onChanged: (minutes) => change(settings.copyWith(cueMinutes: () => minutes == 0 ? null : minutes)),
                ),
              ],
            ],
          ),
          FormSection(
            header: tr('Unterwegs'),
            children: [
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:countdown'),
                title: Text(tr('Countdown vor dem Start')),
                subtitle: Text(tr('Drei Sekunden, um das Telefon einzustecken')),
                value: settings.countdown,
                onChanged: (on) => change(settings.copyWith(countdown: on)),
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:auto-pause'),
                title: Text(tr('Automatische Pause')),
                subtitle: Text(tr('Hält die Zeit an, solange du stehst, etwa an der Ampel; nicht bei Intervallen')),
                value: settings.autoPause,
                onChanged: (on) => change(settings.copyWith(autoPause: on)),
              ),
              SwitchListTile.adaptive(
                title: Text(tr('Bildschirm anlassen')),
                subtitle: Text(tr('Praktisch in der Lenkerhalterung, braucht mehr Akku')),
                value: settings.keepScreenOn,
                onChanged: (on) => change(settings.copyWith(keepScreenOn: on)),
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('aufzeichnung:sperrbildschirm'),
                title: Text(tr('Auf dem Sperrbildschirm zeigen')),
                subtitle: Text(tr('Strecke, Zeit und Pace mit Pause-Knopf')),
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
                tr('Mitteilungen entlang einer Route schaltest du unter Ich › Mitteilungen ein.'),
                style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
              ),
            ),
        ],
      ),
    );
  }
}
