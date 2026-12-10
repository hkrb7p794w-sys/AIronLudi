import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:intl/intl.dart';

import '../../data/storage.dart';
import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../settings/heart_rate_sensor_screen.dart';
import 'hrv_measurement_controller.dart';

/// Ablauf der Messung; endet mit der Seite.
final hrvMeasurementControllerProvider = ChangeNotifierProvider.autoDispose<HrvMeasurementController>(
  (ref) => HrvMeasurementController(
    monitor: ref.watch(heartRateMonitorProvider.notifier),
    store: ref.watch(sourceStoreProvider),
  ),
);

/// HRV-Messung am Morgen mit Pulssender (Verbesserung 23): 2 Minuten ruhig liegen oder sitzen, Ergebnis mit dem
/// üblichen Bereich. Ohne nächtliche HRV von Uhr oder Health zählt sie für Erholung und Morgenbericht.
class HrvMeasurementScreen extends ConsumerStatefulWidget {
  const HrvMeasurementScreen({super.key});

  @override
  ConsumerState<HrvMeasurementScreen> createState() => _HrvMeasurementScreenState();
}

class _HrvMeasurementScreenState extends ConsumerState<HrvMeasurementScreen> {
  late final HeartRateMonitor _monitor = ref.read(heartRateMonitorProvider);
  late final Future<void> Function(bool on) _screenAwake = ref.read(screenAwakeProvider);
  bool _awake = false;

  @override
  void initState() {
    super.initState();
    _monitor.acquire();
  }

  @override
  void dispose() {
    if (_awake) unawaited(_screenAwake(false));
    _monitor.release();
    super.dispose();
  }

  /// Bildschirm bleibt während der Messung an (sonst sperrt er sich mitten in den 2 Minuten).
  void _keepAwake(bool on) {
    if (on == _awake) return;
    _awake = on;
    unawaited(_screenAwake(on));
  }

  @override
  Widget build(BuildContext context) {
    final monitor = ref.watch(heartRateMonitorProvider);
    final controller = ref.watch(hrvMeasurementControllerProvider);
    _keepAwake(controller.isRunning);
    return Scaffold(
      appBar: AppBar(title: const Text('HRV-Messung')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (monitor.paired == null)
            FormSection(
              footer:
                  'Die Messung braucht die Abstände der einzelnen Herzschläge. Die liefern Brustgurte; Uhren beim '
                  'Übertragen der Herzfrequenz meist nicht.',
              children: [
                EmptyNotice(
                  text: 'Für die Messung brauchst du einen Brustgurt mit Bluetooth.',
                  action: 'Pulssender koppeln',
                  icon: Icons.monitor_heart_outlined,
                  onAction: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const HeartRateSensorScreen())),
                ),
              ],
            )
          else if (controller.isRunning)
            _RunningSection(controller: controller, bpm: monitor.beatsPerMinute)
          else if (controller.result case final result?)
            _ResultSection(controller: controller, result: result)
          else ...[
            if (controller.problem case final problem?)
              FormSection(
                children: [ErrorNotice(title: problem.title, message: problem.advice, onRetry: controller.start)],
              ),
            _StartSection(monitor: monitor, controller: controller),
          ],
          if (controller.history.isNotEmpty) _HistorySection(history: controller.history),
        ],
      ),
    );
  }
}

/// Texte zu den Gründen, warum eine Messung nichts ergab.
extension HrvProblemText on HrvProblem {
  String get title => switch (this) {
    HrvProblem.noIntervals => 'Dein Sender liefert keine Schlagabstände',
    HrvProblem.tooFew => 'Zu wenige Herzschläge gemessen',
    HrvProblem.unsteady => 'Messung zu unruhig',
  };

  String get advice => switch (this) {
    HrvProblem.noIntervals =>
      'Für die HRV braucht es die Abstände der einzelnen Schläge. Die liefern Brustgurte; Uhren beim Übertragen der '
          'Herzfrequenz meist nicht.',
    HrvProblem.tooFew => 'Die Verbindung war unterbrochen oder der Gurt hatte keinen Hautkontakt. Gurt anfeuchten, anlegen und neu messen.',
    HrvProblem.unsteady =>
      'Viele Schläge passten nicht zusammen – meist durch Bewegung. Ruhig liegen bleiben, normal atmen und neu messen.',
  };
}

String _clock(Duration duration) {
  final seconds = duration.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _StartSection extends StatelessWidget {
  const _StartSection({required this.monitor, required this.controller});

  final HeartRateMonitor monitor;
  final HrvMeasurementController controller;

  @override
  Widget build(BuildContext context) {
    final bpm = monitor.beatsPerMinute;
    final problem = monitor.problem;
    final status = switch (monitor.state) {
      HeartRateLinkState.connected when bpm == null => 'Verbunden – Gurt anlegen',
      HeartRateLinkState.connected => 'Puls $bpm bpm',
      HeartRateLinkState.connecting => 'Verbindet …',
      HeartRateLinkState.reconnecting => 'Verbindung unterbrochen, verbindet erneut …',
      HeartRateLinkState.disconnected => 'Nicht verbunden',
    };
    return FormSection(
      header: 'So geht’s',
      footer:
          'Am besten morgens nach dem Aufwachen, vor Kaffee und Training, jeden Tag gleich (liegend oder sitzend). Die '
          'Messung dauert 2 Minuten: 1 Minute zur Ruhe kommen, 1 Minute messen. Eine Messung je Tag; eine neue ersetzt '
          'die des Tages.',
      children: [
        if (problem != null) ...[
          ErrorNotice(
            title: problem.title,
            message: problem.advice,
            onRetry: monitor.connectPaired,
            busy: monitor.state != HeartRateLinkState.disconnected,
          ),
          FormSection.rowDivider(),
        ],
        Semantics(
          liveRegion: true,
          child: ListTile(
            leading: Icon(Icons.favorite, color: AppPalette.red),
            title: Text(status),
            trailing: monitor.state == HeartRateLinkState.disconnected && problem == null
                ? TextButton(onPressed: monitor.connectPaired, child: const Text('Verbinden'))
                : null,
          ),
        ),
        FormSection.rowDivider(),
        Padding(
          padding: const EdgeInsets.all(LiquidSpacing.l),
          child: FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: bpm == null ? null : controller.start,
            child: const Text('Messung starten'),
          ),
        ),
      ],
    );
  }
}

class _RunningSection extends StatelessWidget {
  const _RunningSection({required this.controller, required this.bpm});

  final HrvMeasurementController controller;
  final int? bpm;

  @override
  Widget build(BuildContext context) {
    final settling = controller.phase == HrvPhase.settling;
    final phase = settling ? 'Zur Ruhe kommen' : 'Messen';
    final remaining = _clock(controller.remaining);
    final muted = AppText.callout(context).copyWith(color: AppColors.muted(context));
    return FormSection(
      footer: 'Ruhig liegen oder sitzen bleiben und normal atmen. Nicht sprechen.',
      children: [
        Padding(
          padding: const EdgeInsets.all(LiquidSpacing.l),
          child: Column(
            spacing: LiquidSpacing.m,
            children: [
              Semantics(
                label: 'Messung läuft: $phase, noch $remaining',
                excludeSemantics: true,
                child: SizedBox.square(
                  dimension: 180,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: controller.progress,
                        strokeWidth: 10,
                        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                      ),
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(remaining, style: LiquidText.kpi(context, size: 40)),
                            Text(phase, style: muted),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Text(bpm == null ? 'Kein Puls – Gurt prüfen' : 'Puls $bpm bpm', style: muted),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(120, 44)),
                onPressed: controller.cancel,
                child: const Text('Abbrechen'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResultSection extends StatelessWidget {
  const _ResultSection({required this.controller, required this.result});

  final HrvMeasurementController controller;
  final HrvMeasurement result;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final comparison = controller.comparison;
    String range(HrvComparison c) => '${c.low.round()}–${c.high.round()} ms';
    final (String text, Color color) = switch (comparison) {
      null => (
        'Ab 5 Messungen an verschiedenen Tagen vergleicht die App mit deinem üblichen Bereich.',
        AppColors.muted(context),
      ),
      HrvComparison(standing: HrvStanding.below) => (
        'Niedriger als üblich (üblich ${range(comparison)})',
        colors.caution,
      ),
      HrvComparison(standing: HrvStanding.usual) => ('Im üblichen Bereich (${range(comparison)})', colors.good),
      HrvComparison(standing: HrvStanding.above) => ('Höher als üblich (üblich ${range(comparison)})', colors.info),
    };
    final artifacts = (result.artifactShare * 100).round();
    return FormSection(
      header: 'Ergebnis',
      footer:
          'Gespeichert für heute. Liefert keine Uhr und kein Health eine HRV der Nacht, zählt die Messung für Erholung '
          'und Morgenbericht.${artifacts > 0 ? ' Verworfene Schläge: $artifacts %.' : ''}',
      children: [
        Padding(
          padding: const EdgeInsets.all(LiquidSpacing.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: LiquidSpacing.m,
            children: [
              Wrap(
                spacing: 24,
                runSpacing: 8,
                children: [
                  LiquidMetric(value: result.rmssd.round().toString(), unit: 'ms', label: 'HRV (RMSSD)'),
                  LiquidMetric(value: '${result.heartRate}', unit: 'bpm', label: 'Puls'),
                ],
              ),
              Text(text, style: AppText.callout(context).copyWith(color: color)),
            ],
          ),
        ),
        if (controller.saveFailed) ...[
          FormSection.rowDivider(),
          ErrorNotice(
            title: 'Nicht gespeichert',
            message: 'Die Messung ließ sich nicht sichern. Versuch es noch einmal.',
            onRetry: controller.retrySave,
            retryLabel: 'Erneut speichern',
          ),
        ],
        FormSection.rowDivider(),
        ListTile(
          title: const Text('Erneut messen'),
          textColor: Theme.of(context).colorScheme.primary,
          onTap: controller.start,
        ),
      ],
    );
  }
}

class _HistorySection extends StatelessWidget {
  const _HistorySection({required this.history});

  final List<HrvMeasurement> history;

  @override
  Widget build(BuildContext context) {
    final recent = history.reversed.take(7).toList();
    final format = DateFormat('EEE, d. MMM', 'de_DE');
    return FormSection(
      header: 'Letzte Messungen',
      children: [
        for (final (index, entry) in recent.indexed) ...[
          if (index > 0) FormSection.rowDivider(),
          ListTile(
            title: Text(format.format(entry.at)),
            trailing: Text(
              '${entry.rmssd.round()} ms · ${entry.heartRate} bpm',
              style: AppText.callout(context).copyWith(color: AppColors.muted(context)),
            ),
          ),
        ],
      ],
    );
  }
}
