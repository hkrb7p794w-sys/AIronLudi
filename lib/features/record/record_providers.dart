import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../app/user_providers.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/activities/ride_live_presenter.dart';
import '../../services/fuel/fuel_store.dart';
import '../../services/providers.dart';
import '../../services/record/track_location.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/ride_history.dart';
import '../../services/trainer/ride_log.dart';
import '../../services/widgets/widget_providers.dart';
import '../indoor/indoor_providers.dart';
import 'record_controller.dart';

final trackLocationProvider = Provider<TrackLocationSource>((ref) => const DeviceTrackLocationSource());

/// Uhr der Aufzeichnung läuft; Widget-Tests treiben sie selbst.
final recordTicksProvider = Provider<bool>((ref) => true);
final recordClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Zwischenstand der laufenden Aufzeichnung, getrennt von den Fahrten in AIronQuads.
final recordLogProvider = Provider<RideLog>(
  (ref) => RideLog(ref.watch(userDirectoryProvider), name: 'laufende-aufzeichnungen'),
);

/// Fertige Aufzeichnungen in den Verlauf; lebt über den Bildschirm hinaus.
final recordHistoryProvider = ChangeNotifierProvider<RideHistory>(
  (ref) => RideHistory(export: () => ref.read(rideExportProvider), log: ref.watch(recordLogProvider)),
);

/// Hinweis unterwegs: Vibration, bei gesperrtem Bildschirm eine Mitteilung – je nach Schalter unter Mitteilungen.
final recordAlertProvider = Provider<void Function(RecordAlert alert)>((ref) {
  const id = 'coach.record.route';
  return (alert) {
    final notifications = ref.read(notificationCenterProvider);
    if (alert.kind == RecordAlertKind.backOnRoute) {
      unawaited(notifications?.removeDelivered([id]));
      return;
    }
    final offRoute = alert.kind == RecordAlertKind.offRoute;
    unawaited(offRoute ? HapticFeedback.heavyImpact() : HapticFeedback.mediumImpact());
    final reminders = ref.read(coachSettingsProvider).reminders;
    if (!(offRoute ? reminders.offRoute : reminders.routeArrival)) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
    unawaited(notifications?.showNow(id: id, title: alert.title, body: alert.body));
  };
});

/// Aufzeichnung unterwegs (je Benutzer). Lebt über die Seite hinaus: Sie läuft weiter, während man in der App blättert.
final recordProvider = ChangeNotifierProvider<RecordController>((ref) {
  final store = ref.watch(settingsStoreProvider);
  final voice = ref.watch(rideVoiceProvider);
  final live = ref.watch(recordLiveProvider);
  final controller = RecordController(
    location: ref.watch(trackLocationProvider),
    heart: ref.watch(heartRateMonitorProvider.notifier),
    settings: TrackSettings.fromJson(store.json(SettingsKeys.recordSettings)),
    onSettings: (settings) => unawaited(store.setJson(SettingsKeys.recordSettings, settings.toJson())),
    log: ref.watch(recordLogProvider),
    onFinished: (recording) => unawaited(ref.read(recordHistoryProvider).finished(recording)),
    onCue: voice.play,
    stopVoice: voice.stop,
    weight: () => ref.read(fuelBodyProvider).weight,
    screenAwake: ref.watch(screenAwakeProvider),
    directions: (route) => ref.read(routeDirectionsProvider(route).future),
    alert: ref.watch(recordAlertProvider),
    clock: ref.watch(recordClockProvider),
    ticks: ref.watch(recordTicksProvider),
  );
  live.attach(controller);
  ref.onDispose(live.detach);
  return controller;
});

/// Aufzeichnung auf dem Sperrbildschirm; „Mahlzeiten heute“ tritt so lange zurück.
final Provider<RecordLiveActivity> recordLiveProvider = Provider<RecordLiveActivity>(
  (ref) => RecordLiveActivity(
    host: ref.watch(liveActivityHostProvider),
    maxHeartRate: () => ref.read(maxHeartRateProvider).value?.value,
    clock: ref.watch(recordClockProvider),
    onShownChanged: () => unawaited(ref.read(widgetPublisherProvider).publish()),
  ),
);

/// Live-Aktivität (iOS) bzw. laufende Mitteilung (Android) der Aufzeichnung; Pause und Weiter per Knopf.
final class RecordLiveActivity extends RideLivePresenter {
  RecordLiveActivity({required super.host, this.maxHeartRate, super.onShownChanged, super.clock});

  final int? Function()? maxHeartRate;
  RecordController? _record;

  void attach(RecordController record) {
    _record?.removeListener(update);
    _record = record;
    record.addListener(update);
  }

  void detach() {
    final running = _record?.isRunning ?? false;
    _record?.removeListener(update);
    _record = null;
    if (running) host.onRideAction = null;
    end();
  }

  void update() {
    final record = _record;
    final recorder = record?.recorder;
    if (record == null || recorder == null || !record.isRunning || !record.settings.liveActivity) {
      if (shown) host.onRideAction = null;
      end();
      return;
    }
    final now = clock();
    final beats = record.heartRate;
    final state = TrackLive.state(
      recorder,
      now: now,
      goalProgress: record.progress,
      navigation: _navigation(record),
      step: switch (record.step) {
        final step? => [step.name, ?record.stepRemaining].join(' · '),
        _ => null,
      },
      heartRate: beats,
      heartRateZone: beats == null ? null : LiveHeartRateZone.zone(beats, maxHeartRate?.call()),
    );
    if (state == null) return;
    // Bei jedem Stand: Die Seite von AIronQuads bindet die Knöpfe an sich und löst sie beim Schließen.
    host.onRideAction = record.perform;
    show(state, title: record.route?.name ?? record.sport.title, now: now);
  }

  /// „In 200 m: Links abbiegen“ bzw. Abstand zur Route.
  static String? _navigation(RecordController record) {
    final following = record.following;
    if (following == null) return null;
    if (following.arrived) return tr('Ziel erreicht');
    if (following.isOffRoute) return tr('Abseits der Route ({0})', [Units.shortDistance(following.offRouteMeters)]);
    final (next, meters) = (record.guidance?.next, record.guidance?.distanceToNext);
    if (next == null || meters == null) return tr('Noch {0}', [RouteFormat.distance(following.remainingMeters)]);
    return 'In ${NavigationMath.shownDistance(meters)}: ${next.instruction}';
  }
}
