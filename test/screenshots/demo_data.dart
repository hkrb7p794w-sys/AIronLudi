// Demo-Daten liegen in der App (Demo-Modus); der Prüfstand nutzt dieselben.
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/services/demo/demo_seed.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:aironludi/services/demo/demo_seed.dart';

Future<void> seedListingDay(ProviderContainer container) async {
  final today = CalendarDay.today();
  final metrics = demoMetrics(today).last
    ..trainingReadiness = 78
    ..trainingReadinessLevel = 'HIGH'
    ..hrvLastNightAverage = 64
    ..hrvWeeklyAverage = 63
    ..hrvStatus = 'BALANCED'
    ..restingHeartRate = 50
    ..sleepScore = 84
    ..sleepSeconds = 7.6 * 3600
    ..bodyBatteryAtWake = 82;
  final walk = GarminActivity(99000)
    ..typeKey = 'walking'
    ..name = tr('Spaziergang')
    ..startLocal = '${today.iso} 07:30:00'
    ..durationSeconds = 25 * 60
    ..distanceMeters = 2100
    ..averageHeartRate = 100;
  await container.read(metricsRepositoryProvider).replace(metrics);
  await container.read(activityRepositoryProvider).upsert(walk);
}
