import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../data/storage.dart';
import '../../services/gym/rest_alarm.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import 'gym_controller.dart';
import 'gym_heart_rate_recording.dart';
import 'gym_heart_rate_rest.dart';

/// Eine Einheit für App und Live-Aktivität (deren Knöpfe laufen auch ohne geöffnete Gym-Ansicht) – wie
/// `GymViewModel.shared`.
///
/// Mit eingeschaltetem Puls und gekoppeltem Pulssender zeichnet [GymHeartRateRecording] den Puls der offenen Einheit auf; beim Beenden kommt er
/// mit der maximalen Herzfrequenz für die Zonen in die gespeicherte Einheit (Verbesserung 20).
final gymControllerProvider = ChangeNotifierProvider<GymController>((ref) {
  final store = ref.watch(settingsStoreProvider);
  final controller = GymController(
    store: store,
    alarm: NotificationRestAlarm(
      ref.watch(notificationCenterProvider),
      enabled: () => ref.read(coachSettingsProvider).reminders.restOver,
    ),
    sound: ref.watch(restSoundPlayerProvider),
  );
  // `.notifier`: die Aufzeichnung hört selbst auf den Monitor; ein Neubau bei jedem Schlag wäre falsch.
  final recording = GymHeartRateRecording(
    gym: controller,
    monitor: ref.watch(heartRateMonitorProvider.notifier),
    store: store,
    enabled: () => ref.read(coachSettingsProvider).gym.usesHeartRate,
  );
  // Pause nach Puls (Verbesserung 22); HFmax nur lesen, nicht beobachten.
  final rest = GymHeartRateRest(
    gym: controller,
    monitor: ref.watch(heartRateMonitorProvider.notifier),
    settings: () => ref.read(coachSettingsProvider).gym,
    maxHeartRate: () => ref.read(maxHeartRateProvider).value?.value,
  );
  ref
    ..listen(appAccessProvider, (_, access) => controller.access = access, fireImmediately: true)
    ..listen(
      coachSettingsProvider.select((settings) => settings.gym.usesHeartRate),
      (_, _) => recording.settingsChanged(),
    )
    ..onDispose(recording.dispose)
    ..onDispose(rest.dispose);
  controller.heartRateFor = (session) =>
      recording.finish(session, () async => (await ref.read(maxHeartRateProvider.future))?.value);
  return controller;
});

/// Ton am Pausenende (auch zum Probehören in den Gym-Einstellungen).
final restSoundPlayerProvider = Provider<RestSoundPlaying>((ref) => AssetRestSoundPlayer());
