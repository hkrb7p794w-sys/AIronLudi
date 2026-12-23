import 'dart:math' as math;

import '../analysis/activity_source.dart';
import '../fit/fit_encoder.dart';
import '../gym/exercise_catalog.dart';
import '../gym/exercise_library.dart';
import '../gym/gym_session.dart';
import '../json/json_value.dart';
import 'garmin_activity.dart';

/// Art der Übertragung.
enum StrengthSyncMode { fill, replace }

/// Nutzdaten für `PUT exerciseSets`.
final class StrengthSyncResult {
  const StrengthSyncResult({required this.payload, required this.mode, required this.sets});

  final Map<String, Object?> payload;
  final StrengthSyncMode mode;
  final int sets;
}

/// Was mit einer Einheit geschieht.
sealed class StrengthSyncAction {
  const StrengthSyncAction();

  static const upload = _SyncPlain('upload');
  static const wait = _SyncPlain('wait');
  static const none = _SyncPlain('none');
}

final class StrengthSyncEnrich extends StrengthSyncAction {
  const StrengthSyncEnrich(this.activityID);

  final int activityID;

  @override
  bool operator ==(Object other) => other is StrengthSyncEnrich && other.activityID == activityID;

  @override
  int get hashCode => activityID.hashCode;

  @override
  String toString() => 'enrich($activityID)';
}

final class _SyncPlain extends StrengthSyncAction {
  const _SyncPlain(this.name);

  final String name;

  @override
  String toString() => name;
}

/// Ein abgehakter Satz mit seiner Übung.
final class _FlatSet {
  const _FlatSet({
    required this.exerciseID,
    required this.name,
    required this.group,
    required this.set,
    required this.isTime,
  });

  final String exerciseID;
  final String name;
  final MuscleGroup? group;
  final LoggedSet set;
  final bool isTime;
}

/// Ganzzahlige Werte wie `JSONEncoder` (1 statt 1.0).
Object _number(double value) => value == value.roundToDouble() && value.abs() < 9e15 ? value.toInt() : value;

/// Sätze einer Gym-Einheit in die Krafttraining-Aktivität der Uhr schreiben – statt einer zweiten Aktivität.
///
/// Garmin Connect kann zwei Aktivitäten nicht zusammenführen. Die Connect-Webseite bearbeitet die Sätze einer
/// Krafttraining-Aktivität aber über `GET/PUT /activity-service/activity/{id}/exerciseSets` (inoffiziell; so auch
/// python-garminconnect `set_activity_exercise_sets` und strong-garmin-sync, MIT-Lizenz). Damit bleiben Kalorien,
/// Herzfrequenz und Zeit der Uhr erhalten, und die Übungen, Wiederholungen und Gewichte kommen dazu.
///
/// Zwei Arten wie bei strong-garmin-sync: **Füllen**, wenn die Uhr mindestens so viele aktive Satz-Abschnitte
/// erkannt hat wie die App Sätze (die echte Zeit je Satz bleibt), sonst **Ersetzen** durch einen Satz je App-Satz,
/// gleichmäßig über die Dauer verteilt.
abstract final class GarminStrengthSync {
  /// Höchster Abstand der Startzeiten von Einheit und Uhr-Aktivität.
  static const matchWindow = Duration(hours: 2);

  /// Längere aktive Abschnitte sind kein einzelner Satz (die Uhr hat mehrere zusammengefasst).
  static const maxSetSeconds = 600.0;

  // Übungsnamen

  /// Garmins Kategorie und Unterkategorie als Text, wie die Satz-Schnittstelle sie erwartet (FIT-Profil,
  /// `ExerciseCategory` und `*ExerciseName`). Unterkategorien, die nicht sicher im Profil stehen, bleiben leer –
  /// Garmin nimmt die Kategorie allein immer an.
  // dart format off
  static const Map<String, ({String category, String? name})> names = {
    'bankdruecken': (category: 'BENCH_PRESS', name: 'BARBELL_BENCH_PRESS'),
    'kurzhantel_bankdruecken': (category: 'BENCH_PRESS', name: 'DUMBBELL_BENCH_PRESS'),
    'schraegbankdruecken': (category: 'BENCH_PRESS', name: 'INCLINE_BARBELL_BENCH_PRESS'),
    'kurzhantel_schraegbankdruecken': (category: 'BENCH_PRESS', name: 'INCLINE_DUMBBELL_BENCH_PRESS'),
    'brustpresse': (category: 'BENCH_PRESS', name: null),
    'fliegende': (category: 'FLYE', name: 'DUMBBELL_FLYE'),
    'fliegende_kabel_hoch': (category: 'FLYE', name: 'CABLE_CROSSOVER'),
    'liegestuetze': (category: 'PUSH_UP', name: 'PUSH_UP'),
    'klimmzug': (category: 'PULL_UP', name: 'PULL_UP'),
    'latziehen': (category: 'PULL_UP', name: 'WIDE_GRIP_LAT_PULLDOWN'),
    'latziehen_einarmig': (category: 'PULL_UP', name: 'LAT_PULLDOWN'),
    'kabel_pullover': (category: 'PULL_UP', name: 'STANDING_CABLE_PULLOVER'),
    'rudern_langhantel': (category: 'ROW', name: null),
    'rudern_kurzhantel': (category: 'ROW', name: 'DUMBBELL_ROW'),
    'rudern_kabel': (category: 'ROW', name: 'SEATED_CABLE_ROW'),
    'rudern_koerpergewicht': (category: 'ROW', name: null),
    'face_pull': (category: 'ROW', name: 'FACE_PULL'),
    'rueckenstrecker': (category: 'HYPEREXTENSION', name: null),
    'schulterdruecken': (category: 'SHOULDER_PRESS', name: 'OVERHEAD_BARBELL_PRESS'),
    'kurzhantel_schulterdruecken': (category: 'SHOULDER_PRESS', name: 'SEATED_DUMBBELL_SHOULDER_PRESS'),
    'seitheben': (category: 'LATERAL_RAISE', name: null),
    'seitheben_kabel': (category: 'LATERAL_RAISE', name: 'ONE_ARM_CABLE_LATERAL_RAISE'),
    'frontheben': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'reverse_fly': (category: 'FLYE', name: null),
    'reverse_fly_kabel': (category: 'FLYE', name: 'SINGLE_ARM_STANDING_CABLE_REVERSE_FLYE'),
    'aufrechtes_rudern': (category: 'SHRUG', name: null),
    'shrugs': (category: 'SHRUG', name: 'BARBELL_SHRUG'),
    'bizeps_curl': (category: 'CURL', name: 'BARBELL_BICEPS_CURL'),
    'kurzhantel_curl': (category: 'CURL', name: null),
    'hammer_curl': (category: 'CURL', name: 'DUMBBELL_HAMMER_CURL'),
    'hammer_curl_kabel': (category: 'CURL', name: 'CABLE_HAMMER_CURL'),
    'kabel_curl_liegend': (category: 'CURL', name: 'CABLE_BICEPS_CURL'),
    'handgelenk_curl': (category: 'CURL', name: null),
    'trizeps_pushdown': (category: 'TRICEPS_EXTENSION', name: 'TRICEPS_PRESSDOWN'),
    'trizepsstrecken': (category: 'TRICEPS_EXTENSION', name: 'OVERHEAD_DUMBBELL_TRICEPS_EXTENSION'),
    'trizeps_kabel_schraegbank': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'dips': (category: 'TRICEPS_EXTENSION', name: 'BODY_WEIGHT_DIP'),
    'dips_barren': (category: 'TRICEPS_EXTENSION', name: 'WEIGHTED_DIP'),
    'kniebeuge': (category: 'SQUAT', name: 'BARBELL_BACK_SQUAT'),
    'goblet_squat': (category: 'SQUAT', name: 'GOBLET_SQUAT'),
    'beinpresse': (category: 'SQUAT', name: 'LEG_PRESS'),
    'ausfallschritt': (category: 'LUNGE', name: 'DUMBBELL_LUNGE'),
    'bulgarische_kniebeuge': (category: 'LUNGE', name: null),
    'rumaenisches_kreuzheben': (category: 'DEADLIFT', name: null),
    'kreuzheben': (category: 'DEADLIFT', name: 'BARBELL_DEADLIFT'),
    'hueftstoss': (category: 'HIP_RAISE', name: null),
    'kettlebell_swing': (category: 'HIP_RAISE', name: 'KETTLEBELL_SWING'),
    'beinstrecken': (category: 'UNKNOWN', name: null),
    'beinbeugen': (category: 'LEG_CURL', name: 'LEG_CURL'),
    'wadenheben': (category: 'CALF_RAISE', name: 'STANDING_CALF_RAISE'),
    'plank': (category: 'PLANK', name: 'PLANK'),
    'seitstuetz': (category: 'PLANK', name: 'SIDE_PLANK'),
    'dead_bug': (category: 'HIP_STABILITY', name: 'DEAD_BUG'),
    'crunch': (category: 'CRUNCH', name: 'CRUNCH'),
    'crunch_geraet': (category: 'CRUNCH', name: 'WEIGHTED_CRUNCH'),
    'crunch_kabel': (category: 'CRUNCH', name: 'CABLE_CRUNCH'),
    'beinheben': (category: 'LEG_RAISE', name: 'HANGING_LEG_RAISE'),
    'pallof': (category: 'CORE', name: null),
    'rotation': (category: 'CORE', name: 'RUSSIAN_TWIST'),
    'frontheben_kabel': (category: 'LATERAL_RAISE', name: 'CABLE_FRONT_RAISE'),
    'frontheben_kabel_einarmig': (category: 'LATERAL_RAISE', name: 'CABLE_FRONT_RAISE'),
    'frontheben_kabel_einarmig_hammer': (category: 'LATERAL_RAISE', name: 'CABLE_FRONT_RAISE'),
    'frontheben_eine_kurzhantel': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'frontheben_sitzend': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'frontheben_hammer': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'frontheben_einarmig_hammer': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'frontheben_langhantel': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'frontheben_langhantel_sitzend': (category: 'LATERAL_RAISE', name: 'FRONT_RAISE'),
    'innenrotation_kabel': (category: 'SHOULDER_STABILITY', name: 'CABLE_INTERNAL_ROTATION'),
    'aussenrotation_kabel': (category: 'SHOULDER_STABILITY', name: 'CABLE_EXTERNAL_ROTATION'),
    'arnold_press': (category: 'SHOULDER_PRESS', name: 'ARNOLD_PRESS'),
    'arnold_press_stehend': (category: 'SHOULDER_PRESS', name: 'ARNOLD_PRESS'),
    'arnold_press_einarmig': (category: 'SHOULDER_PRESS', name: 'ARNOLD_PRESS'),
    'schulterdruecken_einarmig': (category: 'SHOULDER_PRESS', name: 'SINGLE_ARM_DUMBBELL_SHOULDER_PRESS'),
    'schulterdruecken_einarmig_stehend': (category: 'SHOULDER_PRESS', name: 'SINGLE_ARM_DUMBBELL_SHOULDER_PRESS'),
    'schulterdruecken_kettlebell_einarmig': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_landmine_einarmig_kniend': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_landmine_einarmig': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_landmine_kniend': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_landmine': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_geraet': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_multipresse': (category: 'SHOULDER_PRESS', name: 'SMITH_MACHINE_OVERHEAD_PRESS'),
    'schulterdruecken_multipresse_stehend': (category: 'SHOULDER_PRESS', name: 'SMITH_MACHINE_OVERHEAD_PRESS'),
    'nackendruecken_multipresse': (category: 'SHOULDER_PRESS', name: 'SMITH_MACHINE_OVERHEAD_PRESS'),
    'nackendruecken_multipresse_stehend': (category: 'SHOULDER_PRESS', name: 'SMITH_MACHINE_OVERHEAD_PRESS'),
    'schulterdruecken_sitzend': (category: 'SHOULDER_PRESS', name: 'SEATED_BARBELL_SHOULDER_PRESS'),
    'nackendruecken': (category: 'SHOULDER_PRESS', name: 'SEATED_BARBELL_SHOULDER_PRESS'),
    'seitheben_sitzend': (category: 'LATERAL_RAISE', name: 'SEATED_LATERAL_RAISE'),
    'seitheben_kettlebell': (category: 'LATERAL_RAISE', name: null),
    'seitheben_landmine': (category: 'LATERAL_RAISE', name: null),
    'reverse_fly_kabel_gebeugt': (category: 'LATERAL_RAISE', name: 'BENT_OVER_LATERAL_RAISE'),
    'reverse_fly_liegend': (category: 'FLYE', name: 'FACE_DOWN_INCLINE_REVERSE_FLYE'),
    'reverse_fly_geraet': (category: 'FLYE', name: null),
    'beinstrecken_einbeinig': (category: 'UNKNOWN', name: null),
    'beinstrecken_kabel_einbeinig': (category: 'UNKNOWN', name: null),
    'beinpresse_45': (category: 'SQUAT', name: 'LEG_PRESS'),
    'beinpresse_45_einbeinig': (category: 'SQUAT', name: 'LEG_PRESS'),
    'beinpresse_einbeinig': (category: 'SQUAT', name: 'LEG_PRESS'),
    'sissy_squat': (category: 'SQUAT', name: null),
    'sissy_squat_kniend': (category: 'SQUAT', name: null),
    'sissy_squat_scheibe': (category: 'SQUAT', name: null),
    'kniebeuge_breit': (category: 'SQUAT', name: 'WIDE_STANCE_BARBELL_SQUAT'),
    'belt_squat': (category: 'SQUAT', name: 'SUMO_SQUAT'),
    'halbe_burpees': (category: 'TOTAL_BODY', name: 'SQUAT_THRUSTS'),
    'sternspruenge': (category: 'PLYO', name: 'STAR_JUMP_SQUATS'),
    'adduktoren_geraet': (category: 'HIP_STABILITY', name: null),
    'adduktoren_kabel': (category: 'HIP_STABILITY', name: 'WEIGHTED_STANDING_ADDUCTION'),
    'good_morning_multipresse': (category: 'LEG_CURL', name: 'GOOD_MORNING'),
    'good_morning': (category: 'LEG_CURL', name: 'GOOD_MORNING'),
    'good_morning_sitzend': (category: 'LEG_CURL', name: 'SEATED_BARBELL_GOOD_MORNING'),
    'beinbeugen_liegend': (category: 'LEG_CURL', name: 'LEG_CURL'),
    'beinbeugen_stehend': (category: 'LEG_CURL', name: 'LEG_CURL'),
    'beinbeugen_kabel': (category: 'LEG_CURL', name: 'LEG_CURL'),
    'beinbeugen_liegend_einbeinig': (category: 'LEG_CURL', name: 'LEG_CURL'),
    'beinbeugen_einbeinig': (category: 'LEG_CURL', name: 'LEG_CURL'),
    'nordic_curl': (category: 'LEG_CURL', name: null),
    'wadenheben_einbeinig': (category: 'CALF_RAISE', name: 'SINGLE_LEG_STANDING_CALF_RAISE'),
    'wadenheben_multipresse_einbeinig': (category: 'CALF_RAISE', name: 'SINGLE_LEG_STANDING_CALF_RAISE'),
    'wadenheben_kurzhantel_einbeinig': (category: 'CALF_RAISE', name: 'SINGLE_LEG_STANDING_DUMBBELL_CALF_RAISE'),
    'wadenheben_koerpergewicht': (category: 'CALF_RAISE', name: 'STANDING_CALF_RAISE'),
    'wadenheben_gebeugt': (category: 'CALF_RAISE', name: 'WEIGHTED_DONKEY_CALF_RAISE'),
    'wadenheben_sitzend': (category: 'CALF_RAISE', name: 'WEIGHTED_SEATED_CALF_RAISE'),
    'wadenheben_multipresse': (category: 'CALF_RAISE', name: 'WEIGHTED_STANDING_CALF_RAISE'),
    'wadenheben_kurzhantel_sitzend': (category: 'CALF_RAISE', name: 'WEIGHTED_SEATED_CALF_RAISE'),
    'wadenheben_langhantel_sitzend': (category: 'CALF_RAISE', name: 'WEIGHTED_SEATED_CALF_RAISE'),
    'wadenheben_langhantel': (category: 'CALF_RAISE', name: 'STANDING_BARBELL_CALF_RAISE'),
    'wadenpresse': (category: 'CALF_RAISE', name: null),
    'abduktoren_liegend': (category: 'HIP_STABILITY', name: 'SIDE_LYING_LEG_RAISE'),
    'abduktoren_geraet': (category: 'HIP_STABILITY', name: null),
    'abduktoren_geraet_stehend': (category: 'HIP_STABILITY', name: null),
    'abduktoren_kabel': (category: 'HIP_STABILITY', name: 'STANDING_CABLE_HIP_ABDUCTION'),
    'hueftstoss_koerpergewicht': (category: 'HIP_RAISE', name: null),
    'hueftstoss_ball': (category: 'HIP_RAISE', name: 'HIP_RAISE_WITH_HEAD_ON_SWISS_BALL'),
    'hueftstoss_geraet': (category: 'HIP_RAISE', name: null),
    'hueftstoss_multipresse': (category: 'HIP_RAISE', name: null),
    'hueftstoss_kurzhantel': (category: 'HIP_RAISE', name: null),
    'beckenheben': (category: 'HIP_RAISE', name: 'HIP_RAISE'),
    'beckenheben_bank': (category: 'HIP_RAISE', name: 'HIP_RAISE'),
    'beckenheben_kurzhantel': (category: 'HIP_RAISE', name: 'WEIGHTED_HIP_RAISE'),
    'beckenheben_langhantel': (category: 'HIP_RAISE', name: 'BARBELL_HIP_THRUST_ON_FLOOR'),
    'beckenheben_langhantel_bank': (category: 'HIP_RAISE', name: 'WEIGHTED_HIP_RAISE'),
    'hueftstrecken': (category: 'HIP_STABILITY', name: 'QUADRUPED_WITH_LEG_LIFT'),
    'hueftstrecken_geraet': (category: 'HIP_STABILITY', name: null),
    'hueftstrecken_kabel': (category: 'HIP_STABILITY', name: 'WEIGHTED_STANDING_REAR_LEG_RAISE'),
    'hueftstrecken_bank': (category: 'HIP_STABILITY', name: 'QUADRUPED_WITH_LEG_LIFT'),
    'hueftstrecken_gebeugt': (category: 'HIP_STABILITY', name: 'QUADRUPED_HIP_EXTENSION'),
    'reverse_flutter_kicks': (category: 'HIP_RAISE', name: 'REVERSE_HIP_RAISE'),
    'seitliche_ausfallschritte': (category: 'LUNGE', name: 'SIDE_LUNGE'),
    'step_ups': (category: 'SQUAT', name: 'STEP_UP'),
    'ausfallschritt_koerpergewicht': (category: 'LUNGE', name: 'LUNGE'),
    'ausfallschritt_kettlebell': (category: 'LUNGE', name: 'WEIGHTED_LUNGE'),
    'ausfallschritt_langhantel': (category: 'LUNGE', name: 'BARBELL_LUNGE'),
    'kniebeuge_eine_kurzhantel': (category: 'SQUAT', name: 'WEIGHTED_SQUAT'),
    'goblet_squat_kettlebell': (category: 'SQUAT', name: 'GOBLET_SQUAT'),
    'kniebeuge_koerpergewicht': (category: 'SQUAT', name: 'AIR_SQUAT'),
    'kniebeuge_multipresse': (category: 'SQUAT', name: null),
    'kniebeuge_kurzhanteln': (category: 'SQUAT', name: 'DUMBBELL_SQUAT'),
    'frontkniebeuge_kurzhanteln': (category: 'SQUAT', name: 'DUMBBELL_FRONT_SQUAT'),
    'kniebeuge_kurzhanteln_bank': (category: 'SQUAT', name: 'DUMBBELL_SQUAT'),
    'frontkniebeuge': (category: 'SQUAT', name: 'BARBELL_FRONT_SQUAT'),
    'kniebeuge_bank': (category: 'SQUAT', name: 'BARBELL_BOX_SQUAT'),
    'zercher_kabel': (category: 'SQUAT', name: 'ZERCHER_SQUAT'),
    'zercher_multipresse': (category: 'SQUAT', name: 'ZERCHER_SQUAT'),
    'zercher': (category: 'SQUAT', name: 'ZERCHER_SQUAT'),
    'pistol_squat': (category: 'SQUAT', name: 'PISTOL_SQUAT'),
    'pistol_squat_kettlebell': (category: 'SQUAT', name: 'WEIGHTED_PISTOL_SQUAT'),
    'bulgarische_kniebeuge_koerpergewicht': (category: 'LUNGE', name: null),
    'bulgarische_kniebeuge_guertel': (category: 'LUNGE', name: null),
    'bulgarische_kniebeuge_langhantel': (category: 'LUNGE', name: 'BARBELL_BULGARIAN_SPLIT_SQUAT'),
    'bulgarische_zercher': (category: 'LUNGE', name: 'BARBELL_BULGARIAN_SPLIT_SQUAT'),
    'hackenschmidt': (category: 'SQUAT', name: null),
    'hackenschmidt_landmine': (category: 'SQUAT', name: null),
    'kniebeuge_guertel': (category: 'SQUAT', name: null),
    'pendel_kniebeuge': (category: 'SQUAT', name: null),
    'wandsitz': (category: 'SQUAT', name: 'BODY_WEIGHT_WALL_SQUAT'),
    'rumpfdrehung_geraet': (category: 'CORE', name: null),
    'rumpfdrehung_landmine': (category: 'CORE', name: null),
    'russische_drehungen': (category: 'CORE', name: 'RUSSIAN_TWIST'),
    'russische_drehungen_kettlebell': (category: 'CORE', name: 'RUSSIAN_TWIST'),
    'russische_drehungen_kurzhantel': (category: 'CORE', name: 'RUSSIAN_TWIST'),
    'rumpfdrehung_langhantel': (category: 'CORE', name: 'BODY_BAR_OBLIQUE_TWIST'),
    'rumpfdrehung_kabel_sitzend': (category: 'CORE', name: null),
    'seitbeugen_kabel': (category: 'CORE', name: 'CABLE_SIDE_BEND'),
    'seitbeugen_kurzhantel': (category: 'CORE', name: 'WEIGHTED_SIDE_BEND'),
    'pallof_liegend': (category: 'CORE', name: 'CABLE_CORE_PRESS'),
    'pallof_kniend': (category: 'CORE', name: 'CABLE_CORE_PRESS'),
    'bergsteiger': (category: 'PLANK', name: 'MOUNTAIN_CLIMBER'),
    'ab_roller': (category: 'CORE', name: 'KNEELING_AB_WHEEL'),
    'rollout_kurzhanteln': (category: 'CORE', name: null),
    'rollout_langhantel': (category: 'CORE', name: 'BARBELL_ROLLOUT'),
    'rollout_sz': (category: 'CORE', name: 'BARBELL_ROLLOUT'),
    'crunch_drehung': (category: 'CRUNCH', name: 'ELBOW_TO_KNEE_CRUNCH'),
    'fahrrad_crunch': (category: 'CRUNCH', name: 'BICYCLE_CRUNCH'),
    'situp': (category: 'SIT_UP', name: 'SIT_UP'),
    'situp_schraegbank': (category: 'SIT_UP', name: 'SIT_UP'),
    'situp_drehung': (category: 'SIT_UP', name: 'ALTERNATING_SIT_UP'),
    'situp_drehung_schraegbank': (category: 'SIT_UP', name: 'ALTERNATING_SIT_UP'),
    'flutter_kicks': (category: 'CRUNCH', name: 'FLUTTER_KICKS'),
    'crunch_kabel_sitzend': (category: 'CRUNCH', name: 'CABLE_CRUNCH'),
    'beinheben_liegend': (category: 'LEG_RAISE', name: 'LYING_STRAIGHT_LEG_RAISE'),
    'beinheben_schraegbank': (category: 'LEG_RAISE', name: null),
    'crunch_ball': (category: 'CRUNCH', name: 'SWISS_BALL_CRUNCH'),
    'dead_bug_ball': (category: 'HIP_STABILITY', name: 'DEAD_BUG'),
    'handgelenk_curl_langhantel': (category: 'CURL', name: 'BARBELL_WRIST_CURL'),
    'handgelenk_curl_kabel': (category: 'CURL', name: null),
    'handgelenk_curl_kettlebell': (category: 'CURL', name: null),
    'handgelenkstrecken_kabel': (category: 'CURL', name: 'REVERSE_GRIP_WRIST_CURL'),
    'handgelenkstrecken_kurzhanteln': (category: 'CURL', name: 'DUMBBELL_REVERSE_WRIST_CURL'),
    'handgelenkstrecken_langhantel': (category: 'CURL', name: 'BARBELL_REVERSE_WRIST_CURL'),
    'reverse_curl': (category: 'CURL', name: 'REVERSE_GRIP_BARBELL_BICEPS_CURL'),
    'reverse_preacher_kabel': (category: 'CURL', name: null),
    'reverse_preacher_kurzhanteln': (category: 'CURL', name: null),
    'reverse_preacher_langhantel': (category: 'CURL', name: null),
    'reverse_preacher_sz': (category: 'CURL', name: null),
    'reverse_spider_kurzhanteln': (category: 'CURL', name: null),
    'farmers_walk_hex': (category: 'CARRY', name: 'FARMERS_WALK'),
    'farmers_walk_kettlebell': (category: 'CARRY', name: 'FARMERS_WALK'),
    'farmers_walk_kurzhanteln': (category: 'CARRY', name: 'FARMERS_WALK'),
    'zottman_curl': (category: 'CURL', name: 'STANDING_ZOTTMAN_BICEPS_CURL'),
    'zottman_curl_sitzend': (category: 'CURL', name: 'STANDING_ZOTTMAN_BICEPS_CURL'),
    'zottman_preacher': (category: 'CURL', name: null),
    'zottman_preacher_einarmig': (category: 'CURL', name: null),
    'curl_drehung': (category: 'CURL', name: 'TWISTING_STANDING_DUMBBELL_BICEPS_CURL'),
    'curl_drehung_schraegbank': (category: 'CURL', name: 'INCLINE_DUMBBELL_BICEPS_CURL'),
    'curl_sitzend': (category: 'CURL', name: 'SEATED_DUMBBELL_BICEPS_CURL'),
    'curl_schraegbank': (category: 'CURL', name: 'INCLINE_DUMBBELL_BICEPS_CURL'),
    'hammer_curl_schraegbank': (category: 'CURL', name: null),
    'curl_geraet': (category: 'CURL', name: null),
    'curl_kabel_hoch': (category: 'CURL', name: null),
    'curl_kabel_hoch_einarmig': (category: 'CURL', name: null),
    'curl_kabel_tief_einarmig': (category: 'CURL', name: 'CABLE_BICEPS_CURL'),
    'curl_kabel_ruecken': (category: 'CURL', name: 'BEHIND_THE_BACK_ONE_ARM_CABLE_CURL'),
    'curl_langhantel_breit': (category: 'CURL', name: 'BARBELL_BICEPS_CURL'),
    'curl_sz_breit': (category: 'CURL', name: 'WIDE_GRIP_EZ_BAR_BICEPS_CURL'),
    'preacher_geraet': (category: 'CURL', name: null),
    'preacher_kabel': (category: 'CURL', name: 'PREACHER_CURL_WITH_CABLE'),
    'preacher_hammer': (category: 'CURL', name: null),
    'preacher_kurzhanteln': (category: 'CURL', name: null),
    'preacher_langhantel': (category: 'CURL', name: null),
    'preacher_sz': (category: 'CURL', name: 'EZ_BAR_PREACHER_CURL'),
    'preacher_einarmig_geraet': (category: 'CURL', name: 'ONE_ARM_PREACHER_CURL'),
    'preacher_einarmig_stehend': (category: 'CURL', name: 'ONE_ARM_PREACHER_CURL'),
    'spider_hammer': (category: 'CURL', name: null),
    'spider_kurzhanteln': (category: 'CURL', name: null),
    'spider_langhantel': (category: 'CURL', name: null),
    'spider_sz': (category: 'CURL', name: null),
    'konzentrations_curl': (category: 'CURL', name: 'ONE_ARM_CONCENTRATION_CURL'),
    'konzentrations_curl_kabel': (category: 'CURL', name: 'ONE_ARM_CONCENTRATION_CURL'),
    'konzentrations_curl_kettlebell': (category: 'CURL', name: 'ONE_ARM_CONCENTRATION_CURL'),
    'trizeps_geraet': (category: 'TRICEPS_EXTENSION', name: null),
    'trizeps_kabel_hoch_sitzend': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kabel_hoch': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kabel_hoch_hammer': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kabel_hammer': (category: 'TRICEPS_EXTENSION', name: 'ROPE_PRESSDOWN'),
    'trizeps_kabel_tief_liegend': (category: 'TRICEPS_EXTENSION', name: 'CABLE_LYING_TRICEPS_EXTENSION'),
    'trizeps_kabel_tief': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kabel_tief_hammer_liegend': (category: 'TRICEPS_EXTENSION', name: 'CABLE_LYING_TRICEPS_EXTENSION'),
    'trizeps_kabel_tief_hammer': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kabel_tief_hammer_schraegbank': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kurzhantel_sitzend': (category: 'TRICEPS_EXTENSION', name: 'SINGLE_DUMBBELL_SEATED_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kurzhanteln_liegend': (category: 'TRICEPS_EXTENSION', name: 'DUMBBELL_LYING_TRICEPS_EXTENSION'),
    'trizeps_langhantel_liegend': (category: 'TRICEPS_EXTENSION', name: null),
    'trizeps_sz_liegend': (category: 'TRICEPS_EXTENSION', name: 'LYING_EZ_BAR_TRICEPS_EXTENSION'),
    'trizeps_sz_sitzend': (category: 'TRICEPS_EXTENSION', name: 'SEATED_EZ_BAR_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_sz_schraegbank': (category: 'TRICEPS_EXTENSION', name: 'INCLINE_EZ_BAR_LYING_TRICEPS_EXTENSION'),
    'kickback_gebeugt_einarmig': (category: 'TRICEPS_EXTENSION', name: 'DUMBBELL_KICKBACK'),
    'kickback_kabel_gebeugt_einarmig': (category: 'TRICEPS_EXTENSION', name: 'CABLE_KICKBACK'),
    'trizeps_kabel_hoch_einarmig': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_kabel_hammer_einarmig': (category: 'TRICEPS_EXTENSION', name: 'TRICEPS_PRESSDOWN'),
    'trizeps_kurzhantel_einarmig_sitzend': (category: 'TRICEPS_EXTENSION', name: 'SEATED_SINGLE_ARM_OVERHEAD_DUMBBELL_EXTENSION'),
    'trizeps_kurzhantel_einarmig': (category: 'TRICEPS_EXTENSION', name: 'SINGLE_ARM_DUMBBELL_OVERHEAD_TRICEPS_EXTENSION'),
    'kickback': (category: 'TRICEPS_EXTENSION', name: 'DUMBBELL_KICKBACK'),
    'kickback_kabel': (category: 'TRICEPS_EXTENSION', name: 'CABLE_KICKBACK'),
    'kickback_kabel_gebeugt': (category: 'TRICEPS_EXTENSION', name: 'CABLE_KICKBACK'),
    'trizeps_kabel_ueberkreuz': (category: 'TRICEPS_EXTENSION', name: 'CABLE_OVERHEAD_TRICEPS_EXTENSION'),
    'trizeps_untergriff': (category: 'TRICEPS_EXTENSION', name: 'REVERSE_GRIP_TRICEPS_PRESSDOWN'),
    'trizeps_untergriff_einarmig': (category: 'TRICEPS_EXTENSION', name: 'REVERSE_GRIP_TRICEPS_PRESSDOWN'),
    'dips_bank': (category: 'TRICEPS_EXTENSION', name: 'BENCH_DIP'),
    'dips_ball': (category: 'TRICEPS_EXTENSION', name: 'BENCH_DIP'),
    'dips_geraet': (category: 'TRICEPS_EXTENSION', name: null),
    'bankdruecken_eng': (category: 'BENCH_PRESS', name: 'CLOSE_GRIP_BARBELL_BENCH_PRESS'),
    'kurzhantel_bankdruecken_eng': (category: 'BENCH_PRESS', name: 'NEUTRAL_GRIP_DUMBBELL_BENCH_PRESS'),
    'kurzhantel_schraegbankdruecken_eng': (category: 'BENCH_PRESS', name: 'NEUTRAL_GRIP_DUMBBELL_INCLINE_BENCH_PRESS'),
    'liegestuetze_eng': (category: 'PUSH_UP', name: 'CLOSE_HANDS_PUSH_UP'),
    'schraegliegestuetze_eng': (category: 'PUSH_UP', name: 'INCLINE_PUSH_UP'),
    'liegestuetze_drehung': (category: 'PUSH_UP', name: 'T_PUSH_UP'),
    'negativ_liegestuetze': (category: 'PUSH_UP', name: 'DECLINE_PUSH_UP'),
    'negativ_liegestuetze_ball': (category: 'PUSH_UP', name: 'PUSH_UP_WITH_FEET_ON_SWISS_BALL'),
    'schraegliegestuetze': (category: 'PUSH_UP', name: 'INCLINE_PUSH_UP'),
    'schraegliegestuetze_ball': (category: 'PUSH_UP', name: 'SWISS_BALL_PUSH_UP'),
    'pullover_kurzhantel': (category: 'PULL_UP', name: null),
    'pullover_kurzhantel_ball': (category: 'PULL_UP', name: null),
    'pullover_langhantel': (category: 'PULL_UP', name: null),
    'negativ_bankdruecken_kabel': (category: 'BENCH_PRESS', name: null),
    'negativ_bankdruecken_multipresse': (category: 'BENCH_PRESS', name: null),
    'negativ_bankdruecken_kurzhanteln': (category: 'BENCH_PRESS', name: 'DECLINE_DUMBBELL_BENCH_PRESS'),
    'negativ_bankdruecken': (category: 'BENCH_PRESS', name: null),
    'schraegbankdruecken_multipresse': (category: 'BENCH_PRESS', name: 'INCLINE_SMITH_MACHINE_BENCH_PRESS'),
    'schraegbankdruecken_kabel': (category: 'BENCH_PRESS', name: null),
    'schraegbankdruecken_geraet': (category: 'BENCH_PRESS', name: null),
    'bankdruecken_geraet': (category: 'BENCH_PRESS', name: null),
    'bankdruecken_kabel_sitzend': (category: 'BENCH_PRESS', name: null),
    'bankdruecken_kabel': (category: 'BENCH_PRESS', name: null),
    'bankdruecken_multipresse': (category: 'BENCH_PRESS', name: 'SMITH_MACHINE_BENCH_PRESS'),
    'bankdruecken_breit': (category: 'BENCH_PRESS', name: 'WIDE_GRIP_BARBELL_BENCH_PRESS'),
    'fliegende_kabel_tief': (category: 'FLYE', name: 'CABLE_CROSSOVER'),
    'fliegende_schraegbank': (category: 'FLYE', name: 'INCLINE_DUMBBELL_FLYE'),
    'fliegende_negativ': (category: 'FLYE', name: 'DECLINE_DUMBBELL_FLYE'),
    'fliegende_geraet': (category: 'FLYE', name: null),
    'fliegende_kabel': (category: 'FLYE', name: 'CABLE_CROSSOVER'),
    'fliegende_kabel_schraegbank': (category: 'FLYE', name: null),
    'latziehen_gestreckt_einarmig': (category: 'PULL_UP', name: 'STRAIGHT_ARM_PULLDOWN'),
    'latziehen_geraet_untergriff': (category: 'PULL_UP', name: 'REVERSE_GRIP_PULLDOWN'),
    'latziehen_untergriff': (category: 'PULL_UP', name: 'REVERSE_GRIP_PULLDOWN'),
    'klimmzug_untergriff': (category: 'PULL_UP', name: 'CHIN_UP'),
    'klimmzug_eng': (category: 'PULL_UP', name: null),
    'latziehen_eng': (category: 'PULL_UP', name: 'CLOSE_GRIP_LAT_PULLDOWN'),
    'latziehen_geraet': (category: 'PULL_UP', name: 'LAT_PULLDOWN'),
    'latziehen_nacken': (category: 'PULL_UP', name: null),
    'pullover_geraet': (category: 'PULL_UP', name: null),
    'rudern_kurzhanteln_untergriff': (category: 'ROW', name: null),
    'rudern_langhantel_untergriff': (category: 'ROW', name: 'REVERSE_GRIP_BARBELL_ROW'),
    'rudern_langhantel_untergriff_schraegbank': (category: 'ROW', name: null),
    'rudern_kabel_einarmig_sitzend': (category: 'ROW', name: 'SINGLE_ARM_CABLE_ROW'),
    'rudern_kabel_einarmig': (category: 'ROW', name: 'SINGLE_ARM_CABLE_ROW'),
    'rudern_geraet': (category: 'ROW', name: null),
    'rudern_geraet_breit': (category: 'ROW', name: null),
    'rudern_kabel_breit': (category: 'ROW', name: 'WIDE_GRIP_SEATED_CABLE_ROW'),
    'rudern_kettlebell_einarmig': (category: 'ROW', name: 'KETTLEBELL_ROW'),
    'rudern_landmine_einarmig': (category: 'ROW', name: 'ONE_ARM_BENT_OVER_ROW'),
    'rudern_landmine': (category: 'ROW', name: 'T_BAR_ROW'),
    'liegestuetz_rudern_ball': (category: 'ROW', name: null),
    'liegestuetz_rudern_kettlebell': (category: 'ROW', name: 'RENEGADE_ROW'),
    'liegestuetz_rudern': (category: 'ROW', name: 'RENEGADE_ROW'),
    'rudern_langhantel_liegend': (category: 'ROW', name: null),
    'rudern_langhantel_schraegbank': (category: 'ROW', name: null),
    'rudern_t_stange': (category: 'ROW', name: 'T_BAR_ROW'),
    'rudern_t_stange_liegend': (category: 'ROW', name: 'T_BAR_ROW'),
    'rudern_multipresse': (category: 'ROW', name: null),
    'rudern_kurzhanteln': (category: 'ROW', name: 'BENT_OVER_ROW_WITH_DUMBELL'),
    'rudern_kurzhanteln_schraegbank': (category: 'ROW', name: 'CHEST_SUPPORTED_DUMBBELL_ROW'),
    'rueckenstrecker_geraet': (category: 'HYPEREXTENSION', name: null),
    'rueckenstrecker_ball': (category: 'HYPEREXTENSION', name: 'SWISS_BALL_BACK_EXTENSION'),
    'superman': (category: 'HYPEREXTENSION', name: 'SUPERMAN_FROM_FLOOR'),
    'zercher_rueckenstrecker': (category: 'HYPEREXTENSION', name: null),
    'jefferson_curl': (category: 'HYPEREXTENSION', name: null),
    'jefferson_curl_kurzhanteln': (category: 'HYPEREXTENSION', name: null),
    'jefferson_curl_langhantel': (category: 'HYPEREXTENSION', name: null),
    'kreuzheben_hex': (category: 'DEADLIFT', name: 'TRAP_BAR_DEADLIFT'),
    'kreuzheben_multipresse': (category: 'DEADLIFT', name: null),
    'kreuzheben_kurzhanteln': (category: 'DEADLIFT', name: 'DUMBBELL_DEADLIFT'),
    'zercher_kreuzheben': (category: 'DEADLIFT', name: null),
    'kreuzheben_gestreckt': (category: 'DEADLIFT', name: 'BARBELL_STRAIGHT_LEG_DEADLIFT'),
    'kreuzheben_gestreckt_kurzhanteln': (category: 'DEADLIFT', name: 'DUMBBELL_STRAIGHT_LEG_DEADLIFT'),
    'sumo_kreuzheben': (category: 'DEADLIFT', name: 'SUMO_DEADLIFT'),
    'rumaenisches_kreuzheben_kettlebell': (category: 'DEADLIFT', name: 'ROMANIAN_DEADLIFT'),
    'rumaenisches_kreuzheben_kurzhanteln': (category: 'DEADLIFT', name: 'ROMANIAN_DEADLIFT'),
    'swing_kurzhantel': (category: 'HIP_SWING', name: null),
    'swing_kettlebell_einarmig': (category: 'HIP_SWING', name: 'SINGLE_ARM_KETTLEBELL_SWING'),
    'reissen': (category: 'OLYMPIC_LIFT', name: 'BARBELL_SNATCH'),
    'reissen_kettlebell_einarmig': (category: 'OLYMPIC_LIFT', name: 'SINGLE_ARM_KETTLEBELL_SNATCH'),
    'reissen_kurzhantel_einarmig': (category: 'OLYMPIC_LIFT', name: 'SINGLE_ARM_DUMBBELL_SNATCH'),
    'burpees': (category: 'TOTAL_BODY', name: 'BURPEE'),
    'shrugs_geraet': (category: 'SHRUG', name: null),
    'shrugs_multipresse': (category: 'SHRUG', name: null),
    'shrugs_hex': (category: 'SHRUG', name: null),
    'shrugs_kurzhanteln': (category: 'SHRUG', name: 'DUMBBELL_SHRUG'),
    'aufrechtes_rudern_sz': (category: 'SHRUG', name: 'BARBELL_UPRIGHT_ROW'),
    'aufrechtes_rudern_kabel': (category: 'SHRUG', name: 'UPRIGHT_ROW'),
    'aufrechtes_rudern_kettlebell': (category: 'SHRUG', name: 'UPRIGHT_ROW'),
    'aufrechtes_rudern_kurzhanteln': (category: 'SHRUG', name: 'DUMBBELL_UPRIGHT_ROW'),
    'aufrechtes_rudern_einarmig': (category: 'SHRUG', name: 'DUMBBELL_UPRIGHT_ROW'),
    // Ergänzung vom 23.12.2026
    'liegestuetze_knie': (category: 'PUSH_UP', name: 'KNEELING_PUSH_UP'),
    'liegestuetze_breit': (category: 'PUSH_UP', name: null),
    'liegestuetze_explosiv': (category: 'PUSH_UP', name: 'EXPLOSIVE_PUSH_UP'),
    'liegestuetze_archer': (category: 'PUSH_UP', name: null),
    'liegestuetze_schlinge': (category: 'PUSH_UP', name: 'SUSPENDED_PUSH_UP'),
    'floor_press': (category: 'BENCH_PRESS', name: 'BARBELL_FLOOR_PRESS'),
    'floor_press_kurzhanteln': (category: 'BENCH_PRESS', name: 'DUMBBELL_FLOOR_PRESS'),
    'hex_press': (category: 'BENCH_PRESS', name: null),
    'svend_press': (category: 'BENCH_PRESS', name: null),
    'dips_brust': (category: 'TRICEPS_EXTENSION', name: null),
    'brustpresse_band': (category: 'PUSH_UP', name: 'CHEST_PRESS_WITH_BAND'),
    'klimmzug_neutral': (category: 'PULL_UP', name: null),
    'klimmzug_geraet': (category: 'PULL_UP', name: null),
    'klimmzug_band': (category: 'PULL_UP', name: null),
    'schulterblatt_klimmzug': (category: 'PULL_UP', name: null),
    'muscle_up': (category: 'LATERAL_RAISE', name: 'MUSCLE_UP'),
    'rack_pull': (category: 'DEADLIFT', name: 'RACK_PULL'),
    'pendlay_rudern': (category: 'ROW', name: null),
    'meadows_rudern': (category: 'ROW', name: 'T_BAR_ROW'),
    'rudern_schlinge': (category: 'ROW', name: 'SUSPENDED_INVERTED_ROW'),
    'rudern_band': (category: 'ROW', name: null),
    'latziehen_band': (category: 'PULL_UP', name: 'KNEELING_LAT_PULLDOWN'),
    'push_press': (category: 'SHOULDER_PRESS', name: 'BARBELL_PUSH_PRESS'),
    'push_press_kurzhanteln': (category: 'SHOULDER_PRESS', name: 'DUMBBELL_PUSH_PRESS'),
    'z_press': (category: 'SHOULDER_PRESS', name: null),
    'schulterdruecken_band': (category: 'SHOULDER_PRESS', name: null),
    'seitheben_band': (category: 'LATERAL_RAISE', name: null),
    'seitheben_geraet': (category: 'LATERAL_RAISE', name: null),
    'y_heben': (category: 'SHOULDER_STABILITY', name: 'INCLINE_Y_RAISE'),
    'band_pull_apart': (category: 'SHOULDER_STABILITY', name: null),
    'pike_liegestuetze': (category: 'PUSH_UP', name: null),
    'handstand_liegestuetze': (category: 'PUSH_UP', name: 'HANDSTAND_PUSH_UP'),
    'aussenrotation_band': (category: 'SHOULDER_STABILITY', name: 'BAND_EXTERNAL_ROTATION'),
    'innenrotation_band': (category: 'SHOULDER_STABILITY', name: 'BAND_INTERNAL_ROTATION'),
    'aussenrotation_liegend': (category: 'SHOULDER_STABILITY', name: 'LYING_EXTERNAL_ROTATION'),
    'cuban_press': (category: 'SHOULDER_PRESS', name: null),
    'curl_band': (category: 'CURL', name: null),
    'drag_curl': (category: 'CURL', name: null),
    'hammer_curl_ueberkreuz': (category: 'CURL', name: 'CROSS_BODY_DUMBBELL_HAMMER_CURL'),
    'trizeps_band': (category: 'TRICEPS_EXTENSION', name: null),
    'trizeps_band_ueberkopf': (category: 'TRICEPS_EXTENSION', name: null),
    'jm_press': (category: 'TRICEPS_EXTENSION', name: null),
    'tate_press': (category: 'TRICEPS_EXTENSION', name: null),
    'aushaengen': (category: 'CARRY', name: null),
    'plate_pinch': (category: 'CARRY', name: null),
    'wrist_roller': (category: 'CURL', name: null),
    'ausfallschritt_rueckwaerts': (category: 'LUNGE', name: null),
    'ausfallschritt_rueckwaerts_kurzhanteln': (category: 'LUNGE', name: null),
    'ausfallschritt_gehend': (category: 'LUNGE', name: 'WALKING_LUNGE'),
    'ausfallschritt_gehend_kurzhanteln': (category: 'LUNGE', name: 'WALKING_DUMBBELL_LUNGE'),
    'split_squat': (category: 'LUNGE', name: null),
    'split_squat_kurzhanteln': (category: 'SQUAT', name: 'DUMBBELL_SPLIT_SQUAT'),
    'knicks_ausfallschritt': (category: 'LUNGE', name: null),
    'step_ups_kurzhanteln': (category: 'SQUAT', name: 'DUMBBELL_STEP_UP'),
    'box_jumps': (category: 'PLYO', name: null),
    'squat_jumps': (category: 'PLYO', name: 'BODY_WEIGHT_JUMP_SQUAT'),
    'cossack_squat': (category: 'LUNGE', name: null),
    'rdl_einbeinig_kurzhanteln': (category: 'DEADLIFT', name: 'SINGLE_LEG_ROMANIAN_DEADLIFT_WITH_DUMBBELL'),
    'rdl_einbeinig_kettlebell': (category: 'DEADLIFT', name: null),
    'hueftstoss_einbeinig': (category: 'HIP_RAISE', name: 'SINGLE_LEG_HIP_RAISE'),
    'beckenheben_einbeinig': (category: 'HIP_RAISE', name: 'SINGLE_LEG_HIP_RAISE'),
    'kabel_pull_through': (category: 'HIP_RAISE', name: null),
    'glute_ham_raise': (category: 'LEG_CURL', name: null),
    'reverse_hyper': (category: 'HYPEREXTENSION', name: null),
    'tibialis_raise': (category: 'CALF_RAISE', name: null),
    'clamshell_band': (category: 'HIP_RAISE', name: null),
    'seitgang_band': (category: 'HIP_STABILITY', name: 'LATERAL_WALKS_WITH_BAND_AT_ANKLES'),
    'copenhagen_plank': (category: 'PLANK', name: null),
    'beinbeugen_ball': (category: 'LEG_CURL', name: 'SWISS_BALL_HIP_RAISE_AND_LEG_CURL'),
    'beinbeugen_gleitend': (category: 'LEG_CURL', name: 'SLIDING_LEG_CURL'),
    'hueftbeuger_kabel': (category: 'LEG_RAISE', name: null),
    'overhead_squat': (category: 'SQUAT', name: 'OVERHEAD_SQUAT'),
    'safety_bar_kniebeuge': (category: 'SQUAT', name: null),
    'kniebeuge_pause': (category: 'SQUAT', name: null),
    'kniebeuge_band': (category: 'SQUAT', name: 'SQUATS_WITH_BAND'),
    'kreuzheben_defizit': (category: 'DEADLIFT', name: null),
    'thruster': (category: 'SQUAT', name: 'THRUSTERS'),
    'thruster_kurzhanteln': (category: 'SQUAT', name: null),
    'wall_ball': (category: 'SQUAT', name: 'WALL_BALL'),
    'umsetzen': (category: 'OLYMPIC_LIFT', name: 'BARBELL_POWER_CLEAN'),
    'stossen': (category: 'OLYMPIC_LIFT', name: 'CLEAN_AND_JERK'),
    'umsetzen_kurzhanteln': (category: 'OLYMPIC_LIFT', name: 'DUMBBELL_CLEAN'),
    'umsetzen_kettlebell': (category: 'OLYMPIC_LIFT', name: null),
    'umsetzen_druecken_kettlebell': (category: 'OLYMPIC_LIFT', name: null),
    'schlitten_schieben': (category: 'TOTAL_BODY', name: null),
    'schlitten_ziehen': (category: 'TOTAL_BODY', name: null),
    'battle_ropes': (category: 'TOTAL_BODY', name: null),
    'seilspringen': (category: 'CARDIO', name: 'JUMP_ROPE'),
    'turkish_getup': (category: 'CORE', name: null),
    'hollow_hold': (category: 'CORE', name: null),
    'bird_dog': (category: 'HIP_STABILITY', name: 'QUADRUPED'),
    'toes_to_bar': (category: 'CRUNCH', name: null),
    'knieheben_haengend': (category: 'LEG_RAISE', name: 'HANGING_KNEE_RAISE'),
    'knieheben_stuetz': (category: 'LEG_RAISE', name: null),
    'reverse_crunch': (category: 'CRUNCH', name: 'REVERSE_CRUNCH'),
    'v_ups': (category: 'SIT_UP', name: 'V_UP'),
    'l_sit': (category: 'CORE', name: null),
    'dragon_flag': (category: 'CORE', name: null),
    'woodchopper_hoch': (category: 'CHOP', name: 'CABLE_WOODCHOP'),
    'woodchopper_tief': (category: 'CHOP', name: 'CABLE_ROTATIONAL_LIFT'),
    'seitstuetz_hueftheben': (category: 'PLANK', name: 'SIDE_PLANK_LIFT'),
    'plank_schultertippen': (category: 'PLANK', name: 'STRAIGHT_ARM_PLANK_WITH_SHOULDER_TOUCH'),
    'koffertragen': (category: 'CARRY', name: null),
    'ueberkopf_tragen': (category: 'CARRY', name: 'OVERHEAD_CARRY'),
    'baerengang': (category: 'PLANK', name: null),
  };
  // dart format on

  /// FIT-Kategorien als Text (für eigene Übungen über `GarminExerciseMapping`).
  static const Map<int, String> categories = {
    0: 'BENCH_PRESS',
    1: 'CALF_RAISE',
    2: 'CARDIO',
    3: 'CARRY',
    4: 'CHOP',
    5: 'CORE',
    6: 'CRUNCH',
    7: 'CURL',
    8: 'DEADLIFT',
    9: 'FLYE',
    10: 'HIP_RAISE',
    11: 'HIP_STABILITY',
    12: 'HIP_SWING',
    13: 'HYPEREXTENSION',
    14: 'LATERAL_RAISE',
    15: 'LEG_CURL',
    16: 'LEG_RAISE',
    17: 'LUNGE',
    18: 'OLYMPIC_LIFT',
    19: 'PLANK',
    20: 'PLYO',
    21: 'PULL_UP',
    22: 'PUSH_UP',
    23: 'ROW',
    24: 'SHOULDER_PRESS',
    25: 'SHOULDER_STABILITY',
    26: 'SHRUG',
    27: 'SIT_UP',
    28: 'SQUAT',
    29: 'TOTAL_BODY',
    30: 'TRICEPS_EXTENSION',
  };

  /// Kategorie und Name für Garmin. Eigene Übungen über Name bzw. Muskelgruppe der geloggten Übung (sonst kämen sie
  /// als „Unbekannt“ an).
  static ({String category, String? name}) garminName(String exerciseID, {String name = '', MuscleGroup? group}) {
    if (names[exerciseID] case final known?) return known;
    if (GarminExerciseMapping.libraryID(name) case final id?) {
      if (names[id] case final known?) return known;
    }
    final code = GarminExerciseMapping.code(exerciseID, name: name, group: group);
    return (category: categories[code.category] ?? 'UNKNOWN', name: null);
  }

  // Ablauf

  /// So lange wartet eine Einheit auf die Aufzeichnung der Uhr, bevor sie als eigene Aktivität hochgeladen wird.
  static const fallbackDelay = Duration(hours: 3);

  /// Was mit einer Einheit geschieht: nur wartende Einheiten werden bearbeitet (ältere ohne Verbindung bleiben
  /// unberührt). Mit Aufzeichnung der Uhr: Sätze hineinschreiben; ohne: warten, nach [fallbackDelay] hochladen.
  static StrengthSyncAction action(
    GymSession session, {
    required List<GarminActivity> activities,
    required Set<int> linked,
    required DateTime now,
    required bool fallbackUpload,
  }) {
    if (session.garmin?.status != GarminLinkStatus.pending) return StrengthSyncAction.none;
    if (match(session, activities: activities, linked: linked) case final found?) {
      return StrengthSyncEnrich(found.id);
    }
    final ended = session.end ?? session.start;
    return fallbackUpload && now.difference(ended) >= fallbackDelay
        ? StrengthSyncAction.upload
        : StrengthSyncAction.wait;
  }

  // Zuordnung

  /// Die Uhr-Aktivität zu einer Einheit: Krafttraining von Garmin (keine Apple-Health- oder nachgetragene), Start
  /// höchstens 2 h entfernt, noch keiner anderen Einheit zugeordnet. Bevorzugt mit Herzfrequenz (von der Uhr
  /// aufgezeichnet, kein hochgeladener Export), dann die nächstgelegene. Startzeiten in der Zeitzone des Geräts.
  static GarminActivity? match(
    GymSession session, {
    required List<GarminActivity> activities,
    required Set<int> linked,
  }) {
    (GarminActivity, Duration)? best;
    for (final activity in activities) {
      if (activity.sport != ActivitySport.strength ||
          ActivitySource.of(activity.id) != ActivitySource.garmin ||
          linked.contains(activity.id)) {
        continue;
      }
      final start = activityStart(activity);
      if (start == null) continue;
      final distance = start.difference(session.start).abs();
      if (distance > matchWindow) continue;
      final candidate = (activity, distance);
      if (best == null) {
        best = candidate;
        continue;
      }
      final candidateWatch = activity.averageHeartRate != null;
      final bestWatch = best.$1.averageHeartRate != null;
      // Wie `min(by:)`: nur ersetzen, wenn der Kandidat echt „kleiner“ ist.
      final better = candidateWatch != bestWatch ? candidateWatch : distance < best.$2;
      if (better) best = candidate;
    }
    return best?.$1;
  }

  /// Hat die Aktivität schon Wiederholungen (vom Benutzer oder einer früheren Übertragung)?
  static bool isEnriched(JsonValue exerciseSets) => (exerciseSets['exerciseSets']?.arrayValue ?? const <JsonValue>[])
      .any((set) => (set['repetitionCount']?.doubleValue ?? 0) > 0);

  // Nutzdaten

  /// Alle abgehakten Sätze in Reihenfolge, Aufwärmsätze eingeschlossen (sie sind tatsächlich gemacht worden).
  static List<_FlatSet> _flatten(GymSession session, List<ExerciseInfo> custom) => [
    for (final exercise in session.exercises)
      for (final set in exercise.loggedSets)
        _FlatSet(
          exerciseID: exercise.exerciseID,
          name: exercise.name,
          group: exercise.group,
          set: set,
          isTime: ExerciseLibrary.info(exercise.exerciseID, custom: custom)?.tracking == ExerciseTracking.time,
        ),
  ];

  /// Nutzdaten für PUT aus der Antwort von GET ([existing]). Rein, ohne Netz.
  static StrengthSyncResult payload({
    required JsonValue existing,
    required GymSession session,
    List<ExerciseInfo> custom = const [],
    bool useNames = true,
  }) {
    final rawRoot = existing.raw;
    final root = rawRoot is Map
        ? <String, Object?>{for (final entry in rawRoot.entries) '${entry.key}': entry.value}
        : <String, Object?>{};
    var sets = [for (final set in existing['exerciseSets']?.arrayValue ?? const <JsonValue>[]) set.raw];
    final flat = _flatten(session, custom);
    final active = [
      for (var index = 0; index < sets.length; index++)
        if (JsonValue(sets[index])['setType']?.stringValue == 'ACTIVE' &&
            (JsonValue(sets[index])['duration']?.doubleValue ?? 0) <= maxSetSeconds)
          index,
    ];
    final StrengthSyncMode mode;
    if (flat.isNotEmpty && active.length >= flat.length) {
      mode = StrengthSyncMode.fill;
      for (var offset = 0; offset < flat.length; offset++) {
        final index = active[offset];
        final original = sets[index];
        if (original is! Map) continue;
        sets[index] = {
          for (final entry in original.entries) '${entry.key}': entry.value,
          ..._fields(flat[offset], useNames: useNames),
        };
      }
    } else {
      mode = StrengthSyncMode.replace;
      final range =
          span([for (final set in sets) JsonValue(set)]) ??
          (start: session.start, end: session.end ?? session.start.add(const Duration(hours: 1)));
      final total = math.max(1.0, range.end.difference(range.start).inMicroseconds / 1e6);
      final gap = total / math.max(flat.length, 1);
      sets = [
        for (var offset = 0; offset < flat.length; offset++)
          () {
            final item = flat[offset];
            // Wie im FIT-Export: 3 s je Wiederholung, mindestens 20 s – nie länger als 80 % des Abstands.
            final duration = item.isTime
                ? item.set.reps.toDouble()
                : math.max(5.0, math.min(gap * 0.8, math.max(item.set.reps * 3.0, 20.0)));
            return <String, Object?>{
              ..._fields(item, useNames: useNames),
              'setType': 'ACTIVE',
              'startTime': timeText(range.start.add(Duration(microseconds: (gap * offset * 1e6).round()))),
              'duration': _number(duration),
              'wktStepIndex': null,
              'messageIndex': offset,
            };
          }(),
      ];
    }
    root['exerciseSets'] = sets;
    return StrengthSyncResult(payload: root, mode: mode, sets: flat.length);
  }

  /// Übung, Wiederholungen und Gewicht (Gramm) eines Satzes. Halteübungen ohne Wiederholungen; Körpergewicht und
  /// Unterstützung ohne Gewicht.
  static Map<String, Object?> _fields(_FlatSet item, {required bool useNames}) {
    final garmin = garminName(item.exerciseID, name: item.name, group: item.group);
    // `probability` wie bei einer in Connect bearbeiteten Übung (die Uhr setzt ihre Erkennungssicherheit).
    return {
      'exercises': [
        {'category': garmin.category, 'name': useNames ? garmin.name : null, 'probability': 100},
      ],
      'repetitionCount': item.isTime ? null : item.set.reps,
      'weight': item.set.weightKg > 0 ? _number((item.set.weightKg * 1000).roundToDouble()) : null,
    };
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// „2026-11-02T07:30:00.0“ in UTC.
  static String timeText(DateTime date) {
    final utc = date.toUtc();
    return '${utc.year.toString().padLeft(4, '0')}-${_two(utc.month)}-${_two(utc.day)}T${_two(utc.hour)}:'
        '${_two(utc.minute)}:${_two(utc.second)}.0';
  }

  static DateTime? parseTime(String? text) {
    if (text == null) return null;
    final head = String.fromCharCodes(text.runes.take(19));
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})$').firstMatch(head);
    if (match == null) return null;
    final parts = [for (var group = 1; group <= 6; group++) int.parse(match.group(group)!)];
    if (parts[1] < 1 ||
        parts[1] > 12 ||
        parts[2] < 1 ||
        parts[2] > 31 ||
        parts[3] > 23 ||
        parts[4] > 59 ||
        parts[5] > 59) {
      return null;
    }
    return DateTime.utc(parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]);
  }

  /// Anfang und Ende der Satz-Abschnitte der Uhr.
  static ({DateTime start, DateTime end})? span(List<JsonValue> sets) {
    DateTime? start;
    DateTime? end;
    for (final set in sets) {
      final begin = parseTime(set['startTime']?.stringValue);
      if (begin == null) continue;
      final finish = begin.add(Duration(microseconds: ((set['duration']?.doubleValue ?? 0) * 1e6).round()));
      if (start == null || begin.isBefore(start)) start = begin;
      if (end == null || finish.isAfter(end)) end = finish;
    }
    return start == null || end == null ? null : (start: start, end: end);
  }
}
