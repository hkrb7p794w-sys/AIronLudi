/// Workouts, die Freunde in AIronQuads teilen (Auftrag vom 23.12.2026, Worker `worker/src/shared-workouts.ts`).
library;

import '../social/social.dart';
import 'custom_workout.dart';

final class SharedWorkout {
  const SharedWorkout({required this.id, required this.workout, required this.by, required this.mine});

  /// Kennung auf dem Server (gilt je Person).
  final String id;

  /// Mit der Kennung, unter der es hier gespeichert wird: bei eigenen dieselbe, bei Freunden mit deren Namen davor.
  final CustomWorkout workout;
  final SocialPerson by;

  /// Von dir geteilt.
  final bool mine;

  String get byName => by.displayName.isNotEmpty ? by.displayName : by.username;

  static const maxIdLength = 80;

  /// Kennung eines eigenen Workouts, wie sie der Server annimmt.
  static String serverId(String id) {
    final clean = id.replaceAll(RegExp('[^A-Za-z0-9._-]'), '-').replaceFirst(RegExp('^[._-]+'), '');
    if (clean.isEmpty) return 'workout';
    return clean.length > maxIdLength ? clean.substring(0, maxIdLength) : clean;
  }

  static Map<String, Object?> request(CustomWorkout workout) => {
    'title': workout.title,
    'blocks': [for (final block in workout.blocks) block.toJson()],
  };

  /// `null` bei unlesbaren Daten.
  static SharedWorkout? fromJson(Object? json) {
    if (json is! Map) return null;
    final (id, by) = (json['id'], json['by']);
    if (id is! String || by is! Map) return null;
    final (username, displayName) = (by['username'], by['displayName']);
    if (username is! String) return null;
    final mine = json['mine'] == true;
    final workout = CustomWorkout.fromJson({
      'id': mine ? id : '$username-$id',
      'title': json['title'],
      'blocks': json['blocks'],
    });
    if (workout == null) return null;
    return SharedWorkout(
      id: id,
      workout: workout,
      by: SocialPerson(username: username, displayName: displayName is String ? displayName : ''),
      mine: mine,
    );
  }

  /// Was hier noch fehlt: Workouts der Freunde und eigene, die nur noch auf dem Server liegen.
  static List<SharedWorkout> missing(List<SharedWorkout> shared, List<CustomWorkout> saved) {
    final have = {for (final workout in saved) serverId(workout.id)};
    return [
      for (final item in shared)
        if (!have.contains(serverId(item.workout.id))) item,
    ];
  }
}
