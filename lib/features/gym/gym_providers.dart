import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../data/storage.dart';
import '../../services/gym/rest_alarm.dart';
import '../../services/providers.dart';
import 'gym_controller.dart';
import 'gym_heart_rate_recording.dart';
import 'gym_heart_rate_rest.dart';

/// Eine Einheit für App und Live-Aktivität (deren Knöpfe laufen auch ohne geöffnete Gym-Ansicht) – wie
/// `GymViewModel.shared`.
///
/// Mit gekoppeltem Pulssender zeichnet [GymHeartRateRecording] den Puls der offenen Einheit auf; beim Beenden kommt er
/// mit der maximalen Herzfrequenz für die Zonen in die gespeicherte Einheit (Verbesserung 20).
final gymControllerProvider = ChangeNotifierProvider<GymController>((ref) {
  final store = ref.watch(settingsStoreProvider);
  final controller = GymController(
    store: store,
    alarm: NotificationRestAlarm(ref.watch(notificationCenterProvider)),
    sound: ref.watch(restSoundPlayerProvider),
  );
  // `.notifier`: die Aufzeichnung hört selbst auf den Monitor; ein Neubau bei jedem Schlag wäre falsch.
  final recording = GymHeartRateRecording(
    gym: controller,
    monitor: ref.watch(heartRateMonitorProvider.notifier),
    store: store,
  );
  // Pause nach Puls (Verbesserung 22); HFmax nur lesen, nicht beobachten.
  final rest = GymHeartRateRest(
    gym: controller,
    monitor: ref.watch(heartRateMonitorProvider.notifier),
    settings: () => ref.read(coachSettingsProvider).gym,
    maxHeartRate: () => ref.read(liveMaxHeartRateProvider).value?.value,
  );
  ref
    ..onDispose(recording.dispose)
    ..onDispose(rest.dispose);
  controller.heartRateFor = (session) =>
      recording.finish(session, () async => (await ref.read(liveMaxHeartRateProvider.future))?.value);
  return controller;
});

/// Ton am Pausenende (auch zum Probehören in den Gym-Einstellungen).
final restSoundPlayerProvider = Provider<RestSoundPlaying>((ref) => AssetRestSoundPlayer());
