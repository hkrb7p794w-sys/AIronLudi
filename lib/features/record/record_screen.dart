import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/liquid.dart';
import 'record_controller.dart';
import 'record_live_view.dart';
import 'record_providers.dart';
import 'record_ready_view.dart';
import 'record_summary_view.dart';

/// Laufen, Gehen oder Radfahren mit dem Telefon aufzeichnen (Auftrag vom 23.12.2026): vorbereiten, unterwegs, Auswertung.
/// Zurück lässt eine laufende Aufzeichnung weiterlaufen; die Leiste über den Reitern führt wieder hierher.
class RecordScreen extends ConsumerStatefulWidget {
  const RecordScreen({super.key, this.sport, this.route, this.workout});

  final TrackSport? sport;
  final PlannedRoute? route;

  /// Einheit aus dem Plan.
  final TrackWorkout? workout;

  /// Über den Reitern öffnen, damit die Karte den ganzen Bildschirm hat; nur eine Seite zur Zeit.
  static void open(BuildContext context, WidgetRef ref, {TrackSport? sport, PlannedRoute? route}) {
    if (ref.read(recordProvider).isViewed) return;
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => RecordScreen(sport: sport, route: route),
        ),
      ),
    );
  }

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  late final RecordController _record = ref.read(recordProvider);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _record.open(sport: widget.sport, route: widget.route, workout: widget.workout);
    // Freigabe in den Einstellungen erteilt: beim Zurückkehren gleich weitermachen.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_record.problem != null) _record.retryLocation();
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _record.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phase = ref.watch(recordProvider.select((record) => record.phase));
    return LiquidSwitcher(
      child: switch (phase) {
        RecordPhase.ready => const RecordReadyView(key: ValueKey('ready')),
        RecordPhase.running => const RecordLiveView(key: ValueKey('running')),
        RecordPhase.finished => const RecordSummaryView(key: ValueKey('finished')),
      },
    );
  }
}
