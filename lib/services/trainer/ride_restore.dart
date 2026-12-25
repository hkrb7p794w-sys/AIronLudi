import 'package:coach_core/coach_core.dart';

import '../../data/settings/settings_store.dart';
import 'ride_export.dart';

/// Fahrt aus AIronQuads, die im Verlauf fehlt, deren FIT-Datei aber noch auf dem Gerät liegt.
final class LostRide {
  const LostRide({required this.id, required this.recording});

  final int id;
  final RideRecording recording;
}

/// Holt Fahrten zurück, die durch frühere Fehler aus dem Verlauf verschwunden sind (Entscheidung vom 22.12.2026). Die
/// FIT-Dateien liegen im Zwischenspeicher; hat das System ihn geleert, lässt sich nichts mehr finden.
final class RideRestore {
  RideRestore({required this.export, required this.settings});

  final RideExport export;
  final SettingsStore settings;

  static String get title => tr('AIronQuads (zurückgeholt)');

  static String titleOf(FitActivity fit) {
    final indoor = fit.subSport == RideRecording.fitIndoorCycling || fit.subSport == RideRecording.fitVirtualActivity;
    final sport = indoor ? null : TrackSport.ofFit(fit.sport);
    return sport == null ? title : tr('{0} (zurückgeholt)', [sport.title]);
  }

  Set<int> get _ignored => {
    if (settings.json(SettingsKeys.trainerIgnoredRides) case final List<Object?> ids)
      for (final id in ids)
        if (id is num) id.toInt(),
  };

  /// Fehlende Fahrten, die neueste zuerst. Nicht dabei: zu kurze, ausgeblendete und solche, für die schon eine
  /// Aktivität derselben Sportart und Zeit im Verlauf steht (z. B. die Kopie aus Garmin Connect).
  Future<List<LostRide>> find() async {
    final ignored = _ignored;
    final ids = export.reports.cachedFileIds.where((id) => RideRecording.isRide(id) && !ignored.contains(id)).toList();
    if (ids.isEmpty) return const [];
    final activities = await export.activities.all(includeParallel: true);
    final known = {for (final activity in activities) activity.id};
    final rides = [
      for (final activity in activities)
        if (_span(activity) case final span?) (span.$1, span.$2, activity.sport),
    ];
    final lost = <LostRide>[];
    for (final id in ids) {
      if (known.contains(id)) continue;
      final recording = _read(id);
      if (recording == null || !recording.isWorthSaving) continue;
      final (start, end) = (recording.start, recording.end);
      final sport = recording.activity().sport;
      if (rides.any((ride) => ride.$3 == sport && ride.$1.isBefore(end) && ride.$2.isAfter(start))) continue;
      lost.add(LostRide(id: id, recording: recording));
    }
    return lost..sort((a, b) => b.recording.start.compareTo(a.recording.start));
  }

  RideRecording? _read(int id) {
    final file = export.reports.cachedFile(id);
    if (file == null) return null;
    try {
      final fit = FitDecoder.decode(file);
      return RideRecording.fromFit(fit, title: titleOf(fit));
    } on Object {
      return null;
    }
  }

  static (DateTime, DateTime)? _span(GarminActivity activity) {
    final start = DateTime.tryParse(activity.startLocal ?? '');
    if (start == null) return null;
    final seconds = activity.elapsedSeconds ?? activity.durationSeconds ?? 0;
    return (start, start.add(Duration(seconds: seconds.round())));
  }

  Future<void> restore(Iterable<LostRide> rides) async {
    for (final ride in rides) {
      await export.restore(ride.recording, id: ride.id);
    }
  }

  /// Nicht mehr anbieten (z. B. absichtlich gelöscht); die Dateien bleiben liegen.
  Future<void> ignore(Iterable<LostRide> rides) => settings.setJson(SettingsKeys.trainerIgnoredRides, [
    ..._ignored.union({for (final ride in rides) ride.id}),
  ]);
}
