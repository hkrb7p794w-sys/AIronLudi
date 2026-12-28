import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../features/endurance/endurance_controller.dart';
import '../../features/gym/gym_providers.dart';
import '../../features/indoor/indoor_providers.dart';
import '../../features/record/record_providers.dart';
import '../activities/live_activities.dart';
import '../providers.dart';
import 'widget_publisher.dart';
import 'widget_store.dart';

/// Plattformteil der Widgets (in Tests ein fester Ordner).
final widgetHostProvider = Provider<WidgetHost>((ref) => ChannelWidgetHost());

/// Live-Aktivitäten (Gym, Fahrt, Mahlzeiten); Plattformteil im `AppDelegate`.
final liveActivityHostProvider = Provider<LiveActivityHost>((ref) => ChannelLiveActivityHost());

final widgetStoreProvider = Provider<WidgetStore>((ref) => WidgetStore(ref.watch(widgetHostProvider)));

void publishWidgetsAfterLifecycle(Ref ref) => scheduleMicrotask(() {
  if (ref.mounted) unawaited(ref.read(widgetPublisherProvider).publish());
});

final Provider<WidgetPublisher> widgetPublisherProvider = Provider<WidgetPublisher>((ref) {
  final sync = ref.watch(garminSyncServiceProvider);
  return WidgetPublisher(
    store: ref.watch(widgetStoreProvider),
    settings: ref.read(coachSettingsProvider),
    settingsStore: ref.watch(settingsStoreProvider),
    metrics: ref.watch(metricsRepositoryProvider),
    activities: ref.watch(activityRepositoryProvider),
    gymSessions: ref.watch(gymRepositoryProvider),
    meals: ref.watch(mealRepositoryProvider),
    gym: ref.read(gymControllerProvider),
    garminProfile: () => sync.profile,
    watchZones: () => sync.raw(GarminEndpoint.heartRateZones),
    schedule: ref.watch(seasonScheduleProvider),
    endurancePlan: () => ref.read(enduranceControllerProvider).plan,
    liveActivities: ref.watch(liveActivityHostProvider),
    rideShown: () => ref.read(rideLiveActivityProvider).shown || ref.read(recordLiveProvider).shown,
    isDemo: ref.read(appModelProvider).isDemo,
  );
});
