import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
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
    final hasTrack = record.track.any((part) => part.length > 1);
    return Scaffold(
      appBar: AppBar(
        title: Text(recording.title),
        automaticallyImplyLeading: false,
        actions: [BarTextButton('Fertig', onPressed: () => Navigator.of(context).maybePop())],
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
                (value: TrackFormat.kilometers(summary.distanceMeters), unit: 'km', label: 'Strecke'),
                (value: TrackFormat.clock(seconds), unit: null, label: 'Zeit in Bewegung'),
                (
                  value: TrackFormat.pace(sport, seconds == 0 ? null : summary.distanceMeters / seconds),
                  unit: unit,
                  label: 'Ø $name',
                ),
                (
                  value: TrackFormat.pace(sport, maxSpeed),
                  unit: unit,
                  label: sport.usesPace ? 'schnellste' : 'maximal',
                ),
                (value: '${recording.elevationGain.round()}', unit: 'm', label: 'bergauf'),
                (value: '${recording.calories}', unit: 'kcal', label: 'Energie, geschätzt'),
                if (summary.averageHeartRate case final average?) (value: '$average', unit: 'bpm', label: 'Ø Puls'),
                if (summary.maxHeartRate case final highest?) (value: '$highest', unit: 'bpm', label: 'höchster Puls'),
                if (pause > 0) (value: TrackFormat.clock(pause), unit: null, label: 'Pausen'),
              ],
            ),
          ),
          const SizedBox(height: LiquidSpacing.m),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: RideRecordingCard(recording: recording, history: recordHistoryProvider),
          ),
          if (recorder.laps.isNotEmpty) RecordLaps(recorder: recorder),
          if (route != null && !route.isCompleted)
            FormSection(
              children: [
                ListTile(
                  key: const ValueKey('aufzeichnen:route-erledigt'),
                  leading: const Icon(Icons.task_alt),
                  title: const Text('Route als erledigt markieren'),
                  subtitle: Text('„${route.name}“ wandert ins Archiv.'),
                  onTap: () => unawaited(_completeRoute(route)),
                ),
              ],
            )
          else if (route != null)
            FormSection(
              children: [
                ListTile(
                  leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
                  title: const Text('Route erledigt'),
                ),
              ],
            ),
          const SizedBox(height: LiquidSpacing.l),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              onPressed: record.reset,
              child: const Text('Neue Aufzeichnung'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Runden mit Balken: je länger, desto schneller; die schnellste ist hervorgehoben.
class RecordLaps extends StatelessWidget {
  const RecordLaps({super.key, required this.recorder});

  final TrackRecorder recorder;

  @override
  Widget build(BuildContext context) {
    final sport = recorder.sport;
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
    final best = laps.map((lap) => lap.speed).reduce((a, b) => a > b ? a : b);
    final scheme = Theme.of(context).colorScheme;
    return FormSection(
      header: 'Runden',
      children: [
        for (final lap in laps)
          Semantics(
            label:
                'Runde ${lap.number}: ${RouteFormat.distance(lap.meters)}, ${TrackFormat.clock(lap.seconds)}, '
                '${TrackFormat.paceText(sport, lap.speed)}'
                '${lap.averageHeartRate == null ? '' : ', Puls ${lap.averageHeartRate}'}',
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
                        '${lap.number} · ${RouteFormat.distance(lap.meters)}',
                        style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        [
                          TrackFormat.clock(lap.seconds),
                          TrackFormat.paceText(sport, lap.speed),
                          if (lap.averageHeartRate case final heart?) '$heart bpm',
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
