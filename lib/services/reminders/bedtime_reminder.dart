import 'package:coach_core/coach_core.dart';

import '../../platform/notifications.dart';

/// Erinnerung 30 Minuten vor der empfohlenen Schlafenszeit, täglich bis zur Neuberechnung (Port von
/// `BedtimeReminder`).
abstract final class BedtimeReminder {
  static const identifier = 'coach.bedtime';

  static Future<void> schedule(
    NotificationCenterBridge? center, {
    required SleepSettings settings,
    required int? bedtimeMinutes,
  }) async {
    if (center == null) return;
    await center.removePending(const [identifier]);
    if (!settings.reminder || bedtimeMinutes == null) return;
    if (await center.permission(requestIfNeeded: true) != NotificationPermission.allowed) return;
    final reminder = ((bedtimeMinutes - 30) % 1440 + 1440) % 1440;
    await center.add(
      LocalNotification(
        id: identifier,
        title: tr('Bald Schlafenszeit'),
        body: tr('Um {0} ins Bett – dann reicht der Schlaf für morgen.', [SleepCoach.clock(bedtimeMinutes)]),
        day: CalendarDay.today(),
        hour: reminder ~/ 60,
        minute: reminder % 60,
        repeatsDaily: true,
      ),
    );
  }
}
