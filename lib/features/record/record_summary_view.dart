import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../activities/activity_detail_screen.dart';
import '../activities/activity_note_section.dart';
import '../activities/post_workout_section.dart' show EffortPicker;
import '../gear/activity_gear_section.dart';
import '../indoor/indoor_summary_view.dart';
import '../indoor/ride_recording_card.dart';
import 'record_map.dart';
import 'record_providers.dart';

/// Nach dem Beenden: Karte, Werte, Runden, Speichern und Übertragen.
class RecordSummaryView extends ConsumerStatefulWidget {
  const RecordSummaryView({super.key});

  @override
  ConsumerState<RecordSummaryView> createState() => _RecordSummaryViewState();
}

class _RecordSummaryViewState extends ConsumerState<RecordSummaryView> {
  final _map = MapController();

  Future<void> _completeRoute(PlannedRoute route) async {
    final saved = ref.read(recordHistoryProvider).saved;
    // `setCompleted` behält die Kennung der Aktivität.
    route.activityID = saved?.id;
    await ref.read(routeStoreProvider).setCompleted(route, completed: true);
  }

  Future<void> _edit(RideRecording recording) async {
    final record = ref.read(recordProvider);
    final picked = await showDialog<({String title, TrackSport sport})>(
      context: context,
      builder: (_) => _EditDialog(title: recording.title, sport: record.sport),
    );
    if (picked != null) record.edit(title: picked.title, sport: picked.sport);
  }

  @override
  Widget build(BuildContext context) {
    final record = ref.watch(recordProvider);
    final recording = record.recording;
    final recorder = record.recorder;
    if (recording == null || recorder == null) return const Scaffold();
    final sport = record.sport;
    final summary = recording.summary;
    final seconds = recording.timerSeconds;
    final maxSpeed = recording.samples.isEmpty ? null : recording.maxSpeed;
    final unit = TrackFormat.paceUnit(sport);
    final name = TrackFormat.paceName(sport);
    final id = record.route?.id;
    final route = id == null ? null : ref.watch(routeStoreProvider).route(id);
    final pause = recording.samples.isEmpty ? 0 : recording.elapsedSeconds - seconds;
    final history = ref.watch(recordHistoryProvider);
    final saved = identical(history.recording, recording) ? history.saved : null;
    final settings = ref.watch(coachSettingsProvider);
    final effort = saved == null ? null : settings.efforts['${saved.id}'];
    final bests = TrackAnalysis.bests(recording.samples, sport);
    final flat = TrackAnalysis.flatSpeed(recording.samples, sport, ascent: recording.elevationGain);
    final hasTrack = record.track.any((part) => part.length > 1);
    return Scaffold(
      appBar: AppBar(
        title: Text(recording.title),
        automaticallyImplyLeading: false,
        actions: [
          if (saved != null)
            IconButton(
              key: const ValueKey('aufzeichnen:bearbeiten'),
              tooltip: tr('Name und Sportart ändern'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => unawaited(_edit(recording)),
            ),
          BarTextButton(
            tr('Fertig'),
            onPressed: () {
              unawaited(ref.read(reviewServiceProvider).succeeded(ReviewMoment.workout));
              unawaited(Navigator.of(context).maybePop());
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (hasTrack)
            Padding(
              padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, LiquidSpacing.m),
              child: SizedBox(
                height: 260,
                child: ClipRRect(
                  borderRadius: LiquidRadii.cardAll,
                  child: RecordMap(controller: _map, track: record.track, route: record.route, fitTrack: true),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: RideMetricGrid(
              metrics: [
                (value: TrackFormat.kilometers(summary.distanceMeters), unit: Units.distanceUnit, label: tr('Strecke')),
                (value: TrackFormat.clock(seconds), unit: null, label: tr('Zeit in Bewegung')),
                (
                  value: TrackFormat.pace(sport, seconds == 0 ? null : summary.distanceMeters / seconds),
                  unit: unit,
                  label: GermanFormat.average(name),
                ),
                if (flat != null)
                  (value: TrackFormat.pace(sport, flat), unit: unit, label: tr('Ø auf flacher Strecke')),
                (
                  value: TrackFormat.pace(sport, maxSpeed),
                  unit: unit,
                  label: sport.usesPace ? tr('schnellste') : tr('maximal'),
                ),
                (value: '${recording.elevationGain.round()}', unit: 'm', label: tr('bergauf')),
                (value: '${recording.calories}', unit: 'kcal', label: tr('Energie, geschätzt')),
                if (summary.averageHeartRate case final average?) (value: '$average', unit: 'bpm', label: tr('Ø Puls')),
                if (summary.maxHeartRate case final highest?)
                  (value: '$highest', unit: 'bpm', label: tr('höchster Puls')),
                if (pause > 0) (value: TrackFormat.clock(pause), unit: null, label: tr('Pausen')),
              ],
            ),
          ),
          const SizedBox(height: LiquidSpacing.m),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: RideRecordingCard(recording: recording, history: recordHistoryProvider),
          ),
          if (saved != null) ...[
            FormSection(
              children: [
                if (effort == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: EffortPicker(
                      pick: (value) => settings.efforts = {...settings.efforts, '${saved.id}': value},
                    ),
                  )
                else
                  ListTile(
                    leading: const Icon(Icons.bolt),
                    title: Text(tr('Anstrengung {0}/10', [effort])),
                    subtitle: Text(tr('Antippen zum Ändern')),
                    onTap: () => settings.efforts = {
                      for (final entry in settings.efforts.entries)
                        if (entry.key != '${saved.id}') entry.key: entry.value,
                    },
                  ),
              ],
            ),
            ActivityNoteSection(activityID: saved.id),
            ActivityGearSection(activity: saved),
            FormSection(
              children: [
                ListTile(
                  key: const ValueKey('aufzeichnen:details'),
                  leading: const Icon(Icons.show_chart),
                  title: Text(tr('Verlauf und alle Werte')),
                  subtitle: Text(tr('Pace, Puls und Höhe über die Strecke')),
                  trailing: const DisclosureChevron(),
                  onTap: () => unawaited(
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => ActivityDetailScreen(activity: saved))),
                  ),
                ),
              ],
            ),
          ],
          if (bests.isNotEmpty)
            FormSection(
              header: tr('Schnellste Abschnitte'),
              children: [
                for (final best in bests)
                  LabeledRow(
                    label: best.label,
                    value: [
                      TrackFormat.clock(best.seconds),
                      // Beim einzelnen Kilometer ist die Zeit schon die Pace.
                      if (best.meters != 1000) TrackFormat.paceText(sport, best.meters / best.seconds),
                    ].join(' · '),
                  ),
              ],
            ),
          if (recorder.laps.isNotEmpty) RecordLaps(recorder: recorder, sport: sport),
          if (route != null && !route.isCompleted)
            FormSection(
              children: [
                ListTile(
                  key: const ValueKey('aufzeichnen:route-erledigt'),
                  leading: const Icon(Icons.task_alt),
                  title: Text(tr('Route als erledigt markieren')),
                  subtitle: Text(tr('„{0}“ wandert ins Archiv.', [route.name])),
                  onTap: () => unawaited(_completeRoute(route)),
                ),
              ],
            )
          else if (route != null)
            FormSection(
              children: [
                ListTile(
                  leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
                  title: Text(tr('Route erledigt')),
                ),
              ],
            ),
          const SizedBox(height: LiquidSpacing.l),
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, LiquidSpacing.s),
            child: OutlinedButton.icon(
              key: const ValueKey('aufzeichnen:doch-weiter'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: record.continueRecording,
              icon: const Icon(Icons.play_arrow),
              label: Text(tr('Doch weiter aufzeichnen')),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: record.reset,
              child: Text(tr('Neue Aufzeichnung')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Name und Sportart berichtigen.
class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.title, required this.sport});

  final String title;
  final TrackSport sport;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _title = TextEditingController(text: widget.title);
  late TrackSport _sport = widget.sport;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Aktivität bearbeiten')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: LiquidSpacing.m,
        children: [
          TextField(
            key: const ValueKey('aufzeichnen:name'),
            controller: _title,
            maxLength: 80,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr('Name')),
          ),
          FlowChips<TrackSport>(
            items: TrackSport.values,
            label: (sport) => sport.label,
            isSelected: (sport) => sport == _sport,
            onToggle: (sport) => setState(() => _sport = sport),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
      TextButton(
        key: const ValueKey('aufzeichnen:sichern'),
        onPressed: () => Navigator.of(context).pop((title: _title.text, sport: _sport)),
        child: Text(tr('Sichern')),
      ),
    ],
  );
}

/// Runden mit Balken: je länger, desto schneller; die schnellste ist hervorgehoben.
class RecordLaps extends StatelessWidget {
  const RecordLaps({super.key, required this.recorder, required this.sport});

  final TrackRecorder recorder;

  /// Kann nachträglich berichtigt sein.
  final TrackSport sport;

  @override
  Widget build(BuildContext context) {
    final rest = recorder.currentLap(DateTime.now());
    // Der angefangene Rest nach der letzten vollen Runde gehört dazu.
    final laps = [
      ...recorder.laps,
      if (rest.meters >= 10 && rest.seconds >= 1)
        TrackLap(
          number: rest.number,
          meters: rest.meters,
          seconds: rest.seconds,
          totalMeters: recorder.distance,
          totalSeconds: recorder.samples.length.toDouble(),
        ),
    ];
    // In einer Einheit ist jede Runde ein Schritt; danach geht es ohne Art weiter.
    String name(TrackLap lap) => switch (recorder.lapMarks.elementAtOrNull(lap.number - 1)?.kind) {
      final kind? => RideCues.kindName(kind),
      null => tr('Runde'),
    };
    final best = laps.map((lap) => lap.speed).reduce((a, b) => a > b ? a : b);
    final scheme = Theme.of(context).colorScheme;
    return FormSection(
      header: tr('Runden'),
      children: [
        for (final lap in laps)
          Semantics(
            label:
                '${name(lap)} ${lap.number}: ${RouteFormat.distance(lap.meters)}, ${TrackFormat.clock(lap.seconds)}, '
                '${TrackFormat.paceText(sport, lap.speed)}'
                '${lap.averageHeartRate == null ? '' : tr(', Puls {0}', [lap.averageHeartRate])}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 6,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: LiquidSpacing.m,
                    children: [
                      Text(
                        '${lap.number} · ${name(lap) == tr('Runde') ? '' : '${name(lap)} · '}${RouteFormat.distance(lap.meters)}',
                        style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        [
                          TrackFormat.clock(lap.seconds),
                          TrackFormat.paceText(sport, lap.speed),
                          if (lap.averageHeartRate case final heart?) tr('{0} bpm', [heart]),
                        ].join(' · '),
                        style: AppText.callout(context),
                      ),
                    ],
                  ),
                  LiquidProgressBar(
                    value: best <= 0 ? 0 : lap.speed / best,
                    color: lap.speed == best ? scheme.primary : scheme.primary.withValues(alpha: 0.45),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
