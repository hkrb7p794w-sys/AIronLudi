import '../exercise_catalog.dart';
import '../exercise_library.dart';
import '../gym_book_import.dart';
import 'exercise_motion.dart';
import 'gym_gear.dart';
import 'motions_core.dart';
import 'motions_legs.dart';
import 'motions_pull.dart';
import 'motions_push.dart';
import 'vec3.dart';

/// Gefundener Bewegungsablauf; [similarTo] nennt die Übung der Bibliothek, wenn der Ablauf nur ähnlich ist
/// (eigene oder unbekannte Übungen).
final class ExerciseMotionMatch {
  const ExerciseMotionMatch(this.motion, {this.similarTo});

  final ExerciseMotion motion;
  final ExerciseInfo? similarTo;
}

/// Bewegungsabläufe aller Übungen der Bibliothek.
abstract final class ExerciseMotions {
  static final _cache = <String, ExerciseMotion>{};

  /// Ablauf einer Übung der Bibliothek.
  static ExerciseMotion? of(String id) {
    if (_cache[id] case final known?) return known;
    final build = table[id];
    return build == null ? null : _cache[id] = build();
  }

  /// Ablauf für jede Übung, auch eigene: erst die ID, dann der Name (auch GymBook-Namen), zuletzt Muskel und Gerät.
  static ExerciseMotionMatch? match(String id, {required String name, ExerciseInfo? info}) {
    if (of(id) case final exact?) return ExerciseMotionMatch(exact);
    final similar = _byName(name) ?? (info == null ? null : _typical(info));
    final motion = similar == null ? null : of(similar);
    return motion == null ? null : ExerciseMotionMatch(motion, similarTo: ExerciseLibrary.byID[similar]);
  }

  static String _plain(String text) => ' ${text.toLowerCase().replaceAll(RegExp('[^a-zäöüß0-9]+'), ' ').trim()} ';

  /// Längster bekannter Name, der als Ganzes im Namen steckt („Bankdrücken Pause“ → „Bankdrücken“).
  static String? _byName(String name) {
    final text = _plain(name);
    String? best;
    var length = 4;
    void consider(String candidate, String id) {
      final other = _plain(candidate);
      if (other.length > length && text.contains(other) && table.containsKey(id)) {
        best = id;
        length = other.length;
      }
    }

    for (final item in ExerciseLibrary.all) {
      consider(item.name, item.id);
    }
    for (final MapEntry(key: other, value: id) in GymBookImport.mapping.entries) {
      consider(other, id);
    }
    return best;
  }

  /// Typische Übung für Muskel und Gerät.
  static String? _typical(ExerciseInfo info) {
    final tool = info.equipment.firstOrNull;
    return switch (info.group) {
      MuscleGroup.chest => switch (tool) {
        Equipment.barbell || Equipment.bench => 'bankdruecken',
        Equipment.dumbbell || Equipment.kettlebell => 'kurzhantel_bankdruecken',
        Equipment.machine => 'brustpresse',
        Equipment.cable || Equipment.band => 'fliegende_kabel',
        _ => 'liegestuetze',
      },
      MuscleGroup.back => switch (tool) {
        Equipment.barbell => 'rudern_langhantel',
        Equipment.dumbbell || Equipment.bench => 'rudern_kurzhantel',
        Equipment.kettlebell => 'rudern_kettlebell_einarmig',
        Equipment.machine => 'rudern_geraet',
        Equipment.cable || Equipment.band => 'latziehen',
        Equipment.pullupBar => 'klimmzug',
        _ => 'superman',
      },
      MuscleGroup.shoulders => switch (tool) {
        Equipment.barbell => 'schulterdruecken',
        Equipment.kettlebell => 'schulterdruecken_kettlebell_einarmig',
        Equipment.machine => 'schulterdruecken_geraet',
        Equipment.cable || Equipment.band => 'seitheben_kabel',
        _ => 'kurzhantel_schulterdruecken',
      },
      MuscleGroup.biceps => switch (tool) {
        Equipment.barbell => 'bizeps_curl',
        Equipment.machine => 'curl_geraet',
        Equipment.cable || Equipment.band => 'hammer_curl_kabel',
        Equipment.kettlebell => 'konzentrations_curl_kettlebell',
        Equipment.pullupBar => 'klimmzug_untergriff',
        _ => 'kurzhantel_curl',
      },
      MuscleGroup.triceps => switch (tool) {
        Equipment.barbell => 'trizeps_langhantel_liegend',
        Equipment.dumbbell || Equipment.kettlebell => 'trizepsstrecken',
        Equipment.machine => 'trizeps_geraet',
        Equipment.cable || Equipment.band => 'trizeps_pushdown',
        Equipment.bench => 'dips_bank',
        _ => 'dips',
      },
      MuscleGroup.legs => switch (tool) {
        Equipment.barbell => 'kniebeuge',
        Equipment.dumbbell => 'kniebeuge_kurzhanteln',
        Equipment.kettlebell => 'goblet_squat_kettlebell',
        Equipment.machine => 'beinpresse',
        Equipment.cable || Equipment.band => 'hueftstrecken_kabel',
        _ => 'kniebeuge_koerpergewicht',
      },
      MuscleGroup.core => switch (tool) {
        Equipment.cable || Equipment.band => 'pallof',
        Equipment.machine => 'crunch_geraet',
        Equipment.pullupBar => 'beinheben',
        _ => info.tracking == ExerciseTracking.time ? 'plank' : 'crunch',
      },
      MuscleGroup.forearms => switch (tool) {
        Equipment.barbell => 'handgelenk_curl_langhantel',
        Equipment.cable || Equipment.band => 'handgelenk_curl_kabel',
        _ => 'handgelenk_curl',
      },
      MuscleGroup.other => null,
    };
  }

  // Endrichtungen beim Heben.
  static const _side = V3(0.18, 0.02, 1);
  static const _front = V3(1, 0.02, 0);

  static V3 _frontPulley(int s) => const V3(-0.6, 0.12, 0);
  static V3 _frontPulleyOne(int s) => const V3(-0.6, 0.12, 0.22);
  static V3 _sidePulley(int s) => const V3(0.05, 0.12, -1.05);

  // dart format off
  static final Map<String, ExerciseMotion Function()> table = {
    // Brust
    'bankdruecken': PushMotions.press,
    'kurzhantel_bankdruecken': () => PushMotions.press(tool: Tool.dumbbell),
    'schraegbankdruecken': () => PushMotions.press(incline: 30),
    'kurzhantel_schraegbankdruecken': () => PushMotions.press(incline: 30, tool: Tool.dumbbell),
    'brustpresse': () => PushMotions.press(incline: 85, tool: Tool.machine),
    'fliegende': PushMotions.fly,
    'liegestuetze': PushMotions.pushup,
    'fliegende_kabel_hoch': () => PushMotions.cableFly(height: 2.05, end: -0.75),
    'liegestuetze_drehung': () => PushMotions.pushup(turning: true),
    'negativ_liegestuetze': () => PushMotions.pushup(feet: 0.45),
    'negativ_liegestuetze_ball': () => PushMotions.pushup(feet: 0.6, ball: true),
    'schraegliegestuetze': () => PushMotions.pushup(hands: 0.45),
    'schraegliegestuetze_ball': () => PushMotions.pushup(hands: 0.55, ball: true, grip: 0.16),
    'pullover_kurzhantel': PushMotions.pullover,
    'pullover_kurzhantel_ball': () => PushMotions.pullover(ball: true),
    'pullover_langhantel': () => PushMotions.pullover(tool: Tool.barbell),
    'negativ_bankdruecken_kabel': () => PushMotions.press(incline: -20, tool: Tool.cable),
    'negativ_bankdruecken_multipresse': () => PushMotions.press(incline: -20, tool: Tool.smith),
    'negativ_bankdruecken_kurzhanteln': () => PushMotions.press(incline: -20, tool: Tool.dumbbell),
    'negativ_bankdruecken': () => PushMotions.press(incline: -20),
    'schraegbankdruecken_multipresse': () => PushMotions.press(incline: 30, tool: Tool.smith),
    'schraegbankdruecken_kabel': () => PushMotions.press(incline: 30, tool: Tool.cable),
    'schraegbankdruecken_geraet': () => PushMotions.press(incline: 35, tool: Tool.machine),
    'bankdruecken_geraet': () => PushMotions.press(tool: Tool.machine),
    'bankdruecken_kabel_sitzend': () => PushMotions.press(incline: 85, tool: Tool.cable),
    'bankdruecken_kabel': () => PushMotions.press(tool: Tool.cable),
    'bankdruecken_multipresse': () => PushMotions.press(tool: Tool.smith),
    'bankdruecken_breit': () => PushMotions.press(grip: 0.4),
    'fliegende_kabel_tief': () => PushMotions.cableFly(height: 0.12, end: 0.25),
    'fliegende_schraegbank': () => PushMotions.fly(incline: 30),
    'fliegende_negativ': () => PushMotions.fly(incline: -20),
    'fliegende_geraet': PushMotions.pecDeck,
    'fliegende_kabel': () => PushMotions.cableFly(height: 1.4, end: -0.05),
    'fliegende_kabel_schraegbank': () => PushMotions.fly(incline: 30, tool: Tool.cable),

    // Rücken
    'klimmzug': PullMotions.pullup,
    'latziehen': PullMotions.pulldown,
    'latziehen_einarmig': () => PullMotions.pulldown(one: true),
    'rudern_langhantel': PullMotions.bentRow,
    'rudern_kurzhantel': PullMotions.oneArmRow,
    'rudern_kabel': PullMotions.seatedRow,
    'rudern_koerpergewicht': PullMotions.invertedRow,
    'kabel_pullover': PullMotions.straightArm,
    'rueckenstrecker': CoreMotions.backExtension,
    'latziehen_gestreckt_einarmig': () => PullMotions.straightArm(one: true),
    'latziehen_geraet_untergriff': () => PullMotions.pulldown(machine: true, under: true, grip: 0.22),
    'latziehen_untergriff': () => PullMotions.pulldown(under: true, grip: 0.2),
    'klimmzug_untergriff': () => PullMotions.pullup(under: true, grip: 0.2),
    'klimmzug_eng': () => PullMotions.pullup(grip: 0.12),
    'latziehen_eng': () => PullMotions.pulldown(grip: 0.08),
    'latziehen_geraet': () => PullMotions.pulldown(machine: true),
    'latziehen_nacken': () => PullMotions.pulldown(neck: true, grip: 0.42),
    'pullover_geraet': PullMotions.pulloverMachine,
    'rudern_kurzhanteln_untergriff': () => PullMotions.bentRow(tool: Tool.dumbbell, under: true, grip: 0.2),
    'rudern_langhantel_untergriff': () => PullMotions.bentRow(under: true, grip: 0.21),
    'rudern_langhantel_untergriff_schraegbank': () => PullMotions.proneRow(under: true),
    'rudern_kabel_einarmig_sitzend': () => PullMotions.seatedRow(one: true),
    'rudern_kabel_einarmig': PullMotions.standingRow,
    'rudern_geraet': () => PullMotions.seatedRow(machine: true, grip: 0.12),
    'rudern_geraet_breit': () => PullMotions.seatedRow(machine: true, grip: 0.3),
    'rudern_kabel_breit': () => PullMotions.seatedRow(grip: 0.34),
    'rudern_kettlebell_einarmig': () => PullMotions.oneArmRow(tool: Tool.kettlebell),
    'rudern_landmine_einarmig': () => PullMotions.landmineRow(one: true),
    'rudern_landmine': PullMotions.landmineRow,
    'liegestuetz_rudern_ball': () => PullMotions.renegade(ball: true),
    'liegestuetz_rudern_kettlebell': () => PullMotions.renegade(tool: Tool.kettlebell),
    'liegestuetz_rudern': PullMotions.renegade,
    'rudern_langhantel_liegend': () => PullMotions.proneRow(incline: 0),
    'rudern_langhantel_schraegbank': PullMotions.proneRow,
    'rudern_t_stange': () => PullMotions.landmineRow(grip: 0.24),
    'rudern_t_stange_liegend': PullMotions.proneTBar,
    'rudern_multipresse': () => PullMotions.bentRow(tool: Tool.smith),
    'rudern_kurzhanteln': () => PullMotions.bentRow(tool: Tool.dumbbell, neutral: true, grip: 0.2),
    'rudern_kurzhanteln_schraegbank': () => PullMotions.proneRow(tool: Tool.dumbbell, neutral: true),
    'rueckenstrecker_geraet': CoreMotions.backExtensionMachine,
    'rueckenstrecker_ball': CoreMotions.ballExtension,
    'superman': CoreMotions.superman,
    'zercher_rueckenstrecker': () => CoreMotions.backExtension(zercher: true),
    'jefferson_curl': LegMotions.jefferson,
    'jefferson_curl_kurzhanteln': () => LegMotions.jefferson(tool: Tool.dumbbell),
    'jefferson_curl_langhantel': () => LegMotions.jefferson(tool: Tool.barbell),

    // Schultern
    'schulterdruecken': PushMotions.overhead,
    'kurzhantel_schulterdruecken': () => PushMotions.overhead(tool: Tool.dumbbell, seated: true),
    'seitheben': () => PushMotions.raise(to: _side),
    'frontheben': () => PushMotions.raise(to: _front, view: 48),
    'reverse_fly': PullMotions.bentFly,
    'face_pull': PullMotions.facePull,
    'aufrechtes_rudern': PullMotions.uprightRow,
    'shrugs': PullMotions.shrug,
    'reverse_fly_kabel': PullMotions.cableReverseFly,
    'seitheben_kabel': () => PushMotions.raise(to: _side, tool: Tool.cable, one: true, from: _sidePulley, view: 12),
    'frontheben_kabel': () => PushMotions.raise(to: _front, tool: Tool.cable, from: _frontPulley, view: 58),
    'frontheben_kabel_einarmig': () => PushMotions.raise(to: _front, tool: Tool.cable, one: true, from: _frontPulleyOne, view: 58),
    'frontheben_kabel_einarmig_hammer': () => PushMotions.raise(to: _front, tool: Tool.cable, one: true, neutral: true, from: _frontPulleyOne, view: 58),
    'frontheben_eine_kurzhantel': () => PushMotions.raise(to: _front, together: true, view: 48),
    'frontheben_sitzend': () => PushMotions.raise(to: _front, seated: true, view: 48),
    'frontheben_hammer': () => PushMotions.raise(to: _front, neutral: true, view: 48),
    'frontheben_einarmig_hammer': () => PushMotions.raise(to: _front, one: true, neutral: true, view: 48),
    'frontheben_langhantel': () => PushMotions.raise(to: _front, tool: Tool.barbell, view: 48),
    'frontheben_langhantel_sitzend': () => PushMotions.raise(to: _front, tool: Tool.barbell, seated: true, view: 48),
    'innenrotation_kabel': () => PullMotions.rotation(inward: true),
    'aussenrotation_kabel': () => PullMotions.rotation(inward: false),
    'arnold_press': () => PushMotions.overhead(tool: Tool.dumbbell, seated: true, arnold: true),
    'arnold_press_stehend': () => PushMotions.overhead(tool: Tool.dumbbell, arnold: true),
    'arnold_press_einarmig': () => PushMotions.overhead(tool: Tool.dumbbell, seated: true, arnold: true, one: true),
    'schulterdruecken_einarmig': () => PushMotions.overhead(tool: Tool.dumbbell, seated: true, one: true),
    'schulterdruecken_einarmig_stehend': () => PushMotions.overhead(tool: Tool.dumbbell, one: true),
    'schulterdruecken_kettlebell_einarmig': () => PushMotions.overhead(tool: Tool.kettlebell, one: true),
    'schulterdruecken_landmine_einarmig_kniend': () => PushMotions.landminePress(one: true, kneeling: true),
    'schulterdruecken_landmine_einarmig': () => PushMotions.landminePress(one: true),
    'schulterdruecken_landmine_kniend': () => PushMotions.landminePress(kneeling: true),
    'schulterdruecken_landmine': PushMotions.landminePress,
    'schulterdruecken_geraet': () => PushMotions.overhead(tool: Tool.machine, seated: true),
    'schulterdruecken_multipresse': () => PushMotions.overhead(tool: Tool.smith, seated: true),
    'schulterdruecken_multipresse_stehend': () => PushMotions.overhead(tool: Tool.smith),
    'nackendruecken_multipresse': () => PushMotions.overhead(tool: Tool.smith, seated: true, neck: true),
    'nackendruecken_multipresse_stehend': () => PushMotions.overhead(tool: Tool.smith, neck: true),
    'schulterdruecken_sitzend': () => PushMotions.overhead(seated: true),
    'nackendruecken': () => PushMotions.overhead(neck: true),
    'seitheben_sitzend': () => PushMotions.raise(to: _side, seated: true),
    'seitheben_kettlebell': () => PushMotions.raise(to: _side, tool: Tool.kettlebell),
    'seitheben_landmine': PushMotions.landmineRaise,
    'reverse_fly_kabel_gebeugt': () => PullMotions.bentFly(tool: Tool.cable),
    'reverse_fly_liegend': () => PullMotions.bentFly(lying: true),
    'reverse_fly_geraet': () => PushMotions.pecDeck(reverse: true),
    'shrugs_geraet': () => PullMotions.shrug(tool: Tool.machine),
    'shrugs_multipresse': () => PullMotions.shrug(tool: Tool.smith),
    'shrugs_hex': () => PullMotions.shrug(tool: Tool.hex),
    'shrugs_kurzhanteln': () => PullMotions.shrug(tool: Tool.dumbbell),
    'aufrechtes_rudern_sz': () => PullMotions.uprightRow(tool: Tool.ez),
    'aufrechtes_rudern_kabel': () => PullMotions.uprightRow(tool: Tool.cable),
    'aufrechtes_rudern_kettlebell': () => PullMotions.uprightRow(tool: Tool.kettlebell),
    'aufrechtes_rudern_kurzhanteln': () => PullMotions.uprightRow(tool: Tool.dumbbell),
    'aufrechtes_rudern_einarmig': () => PullMotions.uprightRow(tool: Tool.dumbbell, one: true),

    // Bizeps
    'bizeps_curl': () => PullMotions.curl(tool: Tool.barbell, width: 0.17),
    'kurzhantel_curl': PullMotions.curl,
    'hammer_curl': () => PullMotions.curl(grip: CurlGrip.hammer),
    'hammer_curl_kabel': () => PullMotions.curl(tool: Tool.rope, grip: CurlGrip.hammer, from: const V3(0.7, 0.12, 0)),
    'kabel_curl_liegend': PullMotions.lyingCurl,
    'zottman_curl': () => PullMotions.curl(grip: CurlGrip.zottman),
    'zottman_curl_sitzend': () => PullMotions.curl(grip: CurlGrip.zottman, seated: true),
    'zottman_preacher': () => PullMotions.preacher(tool: Tool.dumbbell, grip: CurlGrip.zottman),
    'zottman_preacher_einarmig': () => PullMotions.preacher(tool: Tool.dumbbell, grip: CurlGrip.zottman, one: true, standing: true),
    'curl_drehung': () => PullMotions.curl(grip: CurlGrip.twisting),
    'curl_drehung_schraegbank': () => PullMotions.curl(grip: CurlGrip.twisting, incline: 52),
    'curl_sitzend': () => PullMotions.curl(seated: true),
    'curl_schraegbank': () => PullMotions.curl(incline: 52),
    'hammer_curl_schraegbank': () => PullMotions.curl(grip: CurlGrip.hammer, incline: 52),
    'curl_geraet': PullMotions.curlMachine,
    'curl_kabel_hoch': PullMotions.highCurl,
    'curl_kabel_hoch_einarmig': () => PullMotions.highCurl(one: true),
    'curl_kabel_tief_einarmig': () => PullMotions.curl(tool: Tool.cable, one: true, from: const V3(0.7, 0.12, 0)),
    'curl_kabel_ruecken': () => PullMotions.curl(tool: Tool.cable, one: true, from: const V3(-0.75, 0.12, 0), upper: const V3(-0.42, -1, 0)),
    'curl_langhantel_breit': () => PullMotions.curl(tool: Tool.barbell, width: 0.34),
    'curl_sz_breit': () => PullMotions.curl(tool: Tool.ez, width: 0.26),
    'preacher_geraet': PullMotions.curlMachine,
    'preacher_kabel': () => PullMotions.preacher(tool: Tool.cable),
    'preacher_hammer': () => PullMotions.preacher(tool: Tool.dumbbell, grip: CurlGrip.hammer),
    'preacher_kurzhanteln': () => PullMotions.preacher(tool: Tool.dumbbell),
    'preacher_langhantel': () => PullMotions.preacher(tool: Tool.barbell),
    'preacher_sz': PullMotions.preacher,
    'preacher_einarmig_geraet': () => PullMotions.preacher(tool: Tool.machine, one: true),
    'preacher_einarmig_stehend': () => PullMotions.preacher(tool: Tool.dumbbell, one: true, standing: true),
    'spider_hammer': () => PullMotions.spider(tool: Tool.dumbbell, grip: CurlGrip.hammer),
    'spider_kurzhanteln': () => PullMotions.spider(tool: Tool.dumbbell),
    'spider_langhantel': () => PullMotions.spider(tool: Tool.barbell),
    'spider_sz': PullMotions.spider,
    'konzentrations_curl': PullMotions.concentration,
    'konzentrations_curl_kabel': () => PullMotions.concentration(tool: Tool.cable),
    'konzentrations_curl_kettlebell': () => PullMotions.concentration(tool: Tool.kettlebell),

    // Unterarme
    'handgelenk_curl': PullMotions.wristCurl,
    'handgelenk_curl_langhantel': () => PullMotions.wristCurl(tool: Tool.barbell),
    'handgelenk_curl_kabel': () => PullMotions.wristCurl(tool: Tool.cable),
    'handgelenk_curl_kettlebell': () => PullMotions.wristCurl(tool: Tool.kettlebell),
    'handgelenkstrecken_kabel': () => PullMotions.wristCurl(tool: Tool.cable, over: true),
    'handgelenkstrecken_kurzhanteln': () => PullMotions.wristCurl(over: true),
    'handgelenkstrecken_langhantel': () => PullMotions.wristCurl(tool: Tool.barbell, over: true),
    'reverse_curl': () => PullMotions.curl(tool: Tool.barbell, grip: CurlGrip.over, width: 0.17),
    'reverse_preacher_kabel': () => PullMotions.preacher(tool: Tool.cable, grip: CurlGrip.over),
    'reverse_preacher_kurzhanteln': () => PullMotions.preacher(tool: Tool.dumbbell, grip: CurlGrip.over),
    'reverse_preacher_langhantel': () => PullMotions.preacher(tool: Tool.barbell, grip: CurlGrip.over),
    'reverse_preacher_sz': () => PullMotions.preacher(grip: CurlGrip.over),
    'reverse_spider_kurzhanteln': () => PullMotions.spider(tool: Tool.dumbbell, grip: CurlGrip.over),
    'farmers_walk_hex': () => LegMotions.carryWalk(tool: Tool.hex),
    'farmers_walk_kettlebell': () => LegMotions.carryWalk(tool: Tool.kettlebell),
    'farmers_walk_kurzhanteln': LegMotions.carryWalk,

    // Trizeps
    'trizeps_pushdown': PushMotions.pushdown,
    'trizepsstrecken': PushMotions.overheadExtension,
    'dips': PushMotions.dips,
    'dips_barren': PushMotions.dips,
    'trizeps_kabel_schraegbank': () => PushMotions.lyingExtension(tool: Tool.cable, incline: 40),
    'trizeps_geraet': PushMotions.tricepsMachine,
    'trizeps_kabel_hoch_sitzend': () => PushMotions.overheadExtension(tool: Tool.cable, seated: true, neutral: true, pulley: 2.05),
    'trizeps_kabel_hoch': () => PushMotions.overheadExtension(tool: Tool.cable, pulley: 2.05),
    'trizeps_kabel_hoch_hammer': () => PushMotions.overheadExtension(tool: Tool.cable, neutral: true, pulley: 2.05),
    'trizeps_kabel_hammer': () => PushMotions.pushdown(tool: Tool.rope),
    'trizeps_kabel_tief_liegend': () => PushMotions.lyingExtension(tool: Tool.cable),
    'trizeps_kabel_tief': () => PushMotions.overheadExtension(tool: Tool.cable, pulley: 0.12),
    'trizeps_kabel_tief_hammer_liegend': () => PushMotions.lyingExtension(tool: Tool.rope, neutral: true),
    'trizeps_kabel_tief_hammer': () => PushMotions.overheadExtension(tool: Tool.cable, neutral: true, pulley: 0.12),
    'trizeps_kabel_tief_hammer_schraegbank': () => PushMotions.lyingExtension(tool: Tool.rope, neutral: true, incline: 40),
    'trizeps_kurzhantel_sitzend': () => PushMotions.overheadExtension(seated: true),
    'trizeps_kurzhanteln_liegend': () => PushMotions.lyingExtension(tool: Tool.dumbbell, neutral: true),
    'trizeps_langhantel_liegend': () => PushMotions.lyingExtension(tool: Tool.barbell),
    'trizeps_sz_liegend': PushMotions.lyingExtension,
    'trizeps_sz_sitzend': () => PushMotions.overheadExtension(tool: Tool.ez, seated: true),
    'trizeps_sz_schraegbank': () => PushMotions.lyingExtension(incline: 35),
    'kickback_gebeugt_einarmig': () => PushMotions.kickback(support: false),
    'kickback_kabel_gebeugt_einarmig': () => PushMotions.kickback(tool: Tool.cable, support: false),
    'trizeps_kabel_hoch_einarmig': () => PushMotions.overheadExtension(tool: Tool.cable, one: true, pulley: 2.05),
    'trizeps_kabel_hammer_einarmig': () => PushMotions.pushdown(tool: Tool.rope, one: true),
    'trizeps_kurzhantel_einarmig_sitzend': () => PushMotions.overheadExtension(seated: true, one: true),
    'trizeps_kurzhantel_einarmig': () => PushMotions.overheadExtension(one: true),
    'kickback': PushMotions.kickback,
    'kickback_kabel': () => PushMotions.kickback(tool: Tool.cable),
    'kickback_kabel_gebeugt': () => PushMotions.kickback(tool: Tool.cable, support: false, one: false),
    'trizeps_kabel_ueberkreuz': PushMotions.crossover,
    'trizeps_untergriff': () => PushMotions.pushdown(under: true),
    'trizeps_untergriff_einarmig': () => PushMotions.pushdown(under: true, one: true),
    'dips_bank': PushMotions.benchDips,
    'dips_ball': () => PushMotions.benchDips(ball: true),
    'dips_geraet': PushMotions.dipMachine,
    'bankdruecken_eng': () => PushMotions.press(grip: 0.17),
    'kurzhantel_bankdruecken_eng': () => PushMotions.press(tool: Tool.dumbbell, grip: 0.13, neutral: true),
    'kurzhantel_schraegbankdruecken_eng': () => PushMotions.press(tool: Tool.dumbbell, incline: 30, grip: 0.13, neutral: true),
    'liegestuetze_eng': () => PushMotions.pushup(grip: 0.12),
    'schraegliegestuetze_eng': () => PushMotions.pushup(grip: 0.12, hands: 0.45),

    // Beine
    'kniebeuge': LegMotions.squat,
    'goblet_squat': () => LegMotions.squat(how: Carry.goblet, tool: Tool.dumbbell),
    'beinpresse': () => LegMotions.legPress(slope: 8),
    'ausfallschritt': () => LegMotions.lunge(how: Carry.sides),
    'bulgarische_kniebeuge': LegMotions.bulgarian,
    'rumaenisches_kreuzheben': () => LegMotions.deadlift(romanian: true),
    'kreuzheben': LegMotions.deadlift,
    'hueftstoss': LegMotions.hipThrust,
    'beinstrecken': LegMotions.legExtension,
    'beinbeugen': () => LegMotions.legCurl(LegCurl.seated),
    'wadenheben': () => LegMotions.calfRaise(tool: Tool.machine),
    'kettlebell_swing': LegMotions.swing,
    'beinstrecken_einbeinig': () => LegMotions.legExtension(one: true),
    'beinstrecken_kabel_einbeinig': () => LegMotions.legExtension(cable: true),
    'beinpresse_45': LegMotions.legPress,
    'beinpresse_45_einbeinig': () => LegMotions.legPress(one: true),
    'beinpresse_einbeinig': () => LegMotions.legPress(slope: 8, one: true),
    'sissy_squat': LegMotions.sissy,
    'sissy_squat_kniend': () => LegMotions.sissy(kneeling: true),
    'sissy_squat_scheibe': () => LegMotions.sissy(plate: true),
    'kniebeuge_breit': () => LegMotions.squat(width: 0.34, out: 32),
    'belt_squat': () => LegMotions.squat(how: Carry.belt, tool: Tool.machine, width: 0.3, out: 28),
    'halbe_burpees': () => LegMotions.burpee(half: true),
    'sternspruenge': LegMotions.jumpingJack,
    'adduktoren_geraet': () => LegMotions.hipMachine(open: false),
    'adduktoren_kabel': () => LegMotions.standingHip(open: false),
    'good_morning_multipresse': () => LegMotions.goodMorning(tool: Tool.smith),
    'good_morning': LegMotions.goodMorning,
    'good_morning_sitzend': () => LegMotions.goodMorning(seated: true),
    'beinbeugen_liegend': () => LegMotions.legCurl(LegCurl.lying),
    'beinbeugen_stehend': () => LegMotions.legCurl(LegCurl.standing),
    'beinbeugen_kabel': () => LegMotions.legCurl(LegCurl.standing, cable: true),
    'beinbeugen_liegend_einbeinig': () => LegMotions.legCurl(LegCurl.lying, one: true),
    'beinbeugen_einbeinig': () => LegMotions.legCurl(LegCurl.seated, one: true),
    'nordic_curl': LegMotions.nordic,
    'wadenheben_einbeinig': () => LegMotions.calfRaise(one: true),
    'wadenheben_multipresse_einbeinig': () => LegMotions.calfRaise(how: Carry.back, tool: Tool.smith, one: true),
    'wadenheben_kurzhantel_einbeinig': () => LegMotions.calfRaise(how: Carry.sides, tool: Tool.dumbbell, one: true),
    'wadenheben_koerpergewicht': LegMotions.calfRaise,
    'wadenheben_gebeugt': LegMotions.bentCalf,
    'wadenheben_sitzend': LegMotions.seatedCalf,
    'wadenheben_multipresse': () => LegMotions.calfRaise(how: Carry.back, tool: Tool.smith),
    'wadenheben_kurzhantel_sitzend': () => LegMotions.seatedCalf(tool: Tool.dumbbell),
    'wadenheben_langhantel_sitzend': () => LegMotions.seatedCalf(tool: Tool.barbell),
    'wadenheben_langhantel': () => LegMotions.calfRaise(how: Carry.back, tool: Tool.barbell),
    'wadenpresse': () => LegMotions.legPress(calf: true),
    'abduktoren_liegend': LegMotions.lyingAbduction,
    'abduktoren_geraet': () => LegMotions.hipMachine(open: true),
    'abduktoren_geraet_stehend': () => LegMotions.standingHip(open: true, machine: true),
    'abduktoren_kabel': () => LegMotions.standingHip(open: true),
    'hueftstoss_koerpergewicht': () => LegMotions.hipThrust(tool: Tool.none),
    'hueftstoss_ball': () => LegMotions.hipThrust(tool: Tool.none, ball: true),
    'hueftstoss_geraet': () => LegMotions.hipThrust(tool: Tool.machine),
    'hueftstoss_multipresse': () => LegMotions.hipThrust(tool: Tool.smith),
    'hueftstoss_kurzhantel': () => LegMotions.hipThrust(tool: Tool.dumbbell),
    'beckenheben': LegMotions.bridge,
    'beckenheben_bank': () => LegMotions.bridge(raised: true),
    'beckenheben_kurzhantel': () => LegMotions.bridge(tool: Tool.dumbbell),
    'beckenheben_langhantel': () => LegMotions.bridge(tool: Tool.barbell),
    'beckenheben_langhantel_bank': () => LegMotions.bridge(tool: Tool.barbell, raised: true),
    'hueftstrecken': LegMotions.donkeyKick,
    'hueftstrecken_geraet': () => LegMotions.hipExtension(HipExtension.machine),
    'hueftstrecken_kabel': () => LegMotions.hipExtension(HipExtension.cable),
    'hueftstrecken_bank': () => LegMotions.hipExtension(HipExtension.bench),
    'hueftstrecken_gebeugt': () => LegMotions.donkeyKick(bent: true),
    'reverse_flutter_kicks': LegMotions.reverseFlutter,
    'seitliche_ausfallschritte': LegMotions.sideLunge,
    'step_ups': LegMotions.stepUp,
    'ausfallschritt_koerpergewicht': LegMotions.lunge,
    'ausfallschritt_kettlebell': () => LegMotions.lunge(how: Carry.sides, tool: Tool.kettlebell),
    'ausfallschritt_langhantel': () => LegMotions.lunge(how: Carry.back, tool: Tool.barbell),
    'kniebeuge_eine_kurzhantel': () => LegMotions.squat(how: Carry.goblet, tool: Tool.dumbbell, width: 0.24, out: 22),
    'goblet_squat_kettlebell': () => LegMotions.squat(how: Carry.goblet, tool: Tool.kettlebell),
    'kniebeuge_koerpergewicht': () => LegMotions.squat(how: Carry.none, tool: Tool.none),
    'kniebeuge_multipresse': () => LegMotions.squat(tool: Tool.smith),
    'kniebeuge_kurzhanteln': () => LegMotions.squat(how: Carry.sides, tool: Tool.dumbbell),
    'frontkniebeuge_kurzhanteln': () => LegMotions.squat(how: Carry.shoulders, tool: Tool.dumbbell),
    'kniebeuge_kurzhanteln_bank': () => LegMotions.squat(how: Carry.sides, tool: Tool.dumbbell, toBench: true),
    'frontkniebeuge': () => LegMotions.squat(how: Carry.front),
    'kniebeuge_bank': () => LegMotions.squat(toBench: true),
    'zercher_kabel': () => LegMotions.squat(how: Carry.zercher, tool: Tool.cable),
    'zercher_multipresse': () => LegMotions.squat(how: Carry.zercher, tool: Tool.smith),
    'zercher': () => LegMotions.squat(how: Carry.zercher),
    'pistol_squat': LegMotions.pistol,
    'pistol_squat_kettlebell': () => LegMotions.pistol(tool: Tool.kettlebell),
    'bulgarische_kniebeuge_koerpergewicht': () => LegMotions.bulgarian(how: Carry.none),
    'bulgarische_kniebeuge_guertel': () => LegMotions.bulgarian(how: Carry.belt),
    'bulgarische_kniebeuge_langhantel': () => LegMotions.bulgarian(how: Carry.back, tool: Tool.barbell),
    'bulgarische_zercher': () => LegMotions.bulgarian(how: Carry.zercher, tool: Tool.barbell),
    'hackenschmidt': LegMotions.hack,
    'hackenschmidt_landmine': LegMotions.landmineHack,
    'kniebeuge_guertel': () => LegMotions.squat(how: Carry.belt, tool: Tool.machine),
    'pendel_kniebeuge': () => LegMotions.hack(pendulum: true),
    'wandsitz': LegMotions.wallSit,
    'kreuzheben_hex': () => LegMotions.deadlift(tool: Tool.hex),
    'kreuzheben_multipresse': () => LegMotions.deadlift(tool: Tool.smith),
    'kreuzheben_kurzhanteln': () => LegMotions.deadlift(tool: Tool.dumbbell),
    'zercher_kreuzheben': LegMotions.zercherDeadlift,
    'kreuzheben_gestreckt': () => LegMotions.deadlift(stiff: true),
    'kreuzheben_gestreckt_kurzhanteln': () => LegMotions.deadlift(stiff: true, tool: Tool.dumbbell),
    'sumo_kreuzheben': () => LegMotions.deadlift(sumo: true),
    'rumaenisches_kreuzheben_kettlebell': () => LegMotions.deadlift(romanian: true, tool: Tool.kettlebell),
    'rumaenisches_kreuzheben_kurzhanteln': () => LegMotions.deadlift(romanian: true, tool: Tool.dumbbell),
    'swing_kurzhantel': () => LegMotions.swing(tool: Tool.dumbbell),
    'swing_kettlebell_einarmig': () => LegMotions.swing(one: true),
    'reissen': LegMotions.snatch,
    'reissen_kettlebell_einarmig': () => LegMotions.snatch(tool: Tool.kettlebell),
    'reissen_kurzhantel_einarmig': () => LegMotions.snatch(tool: Tool.dumbbell),
    'burpees': LegMotions.burpee,

    // Rumpf
    'plank': CoreMotions.plank,
    'seitstuetz': CoreMotions.sidePlank,
    'dead_bug': CoreMotions.deadBug,
    'crunch': CoreMotions.crunch,
    'crunch_geraet': CoreMotions.crunchMachine,
    'beinheben': CoreMotions.hangingRaise,
    'pallof': CoreMotions.pallof,
    'rotation': CoreMotions.cableTwist,
    'crunch_kabel': CoreMotions.cableCrunch,
    'rumpfdrehung_geraet': CoreMotions.twistMachine,
    'rumpfdrehung_landmine': CoreMotions.landmineTwist,
    'russische_drehungen': CoreMotions.russianTwist,
    'russische_drehungen_kettlebell': () => CoreMotions.russianTwist(tool: Tool.kettlebell),
    'russische_drehungen_kurzhantel': () => CoreMotions.russianTwist(tool: Tool.dumbbell),
    'rumpfdrehung_langhantel': CoreMotions.barbellTwist,
    'rumpfdrehung_kabel_sitzend': () => CoreMotions.cableTwist(seated: true),
    'seitbeugen_kabel': () => CoreMotions.sideBend(tool: Tool.cable),
    'seitbeugen_kurzhantel': CoreMotions.sideBend,
    'pallof_liegend': () => CoreMotions.pallof(lying: true),
    'pallof_kniend': () => CoreMotions.pallof(kneeling: true),
    'bergsteiger': CoreMotions.mountainClimber,
    'ab_roller': CoreMotions.rollout,
    'rollout_kurzhanteln': () => CoreMotions.rollout(tool: Tool.dumbbell),
    'rollout_langhantel': () => CoreMotions.rollout(tool: Tool.barbell),
    'rollout_sz': () => CoreMotions.rollout(tool: Tool.ez),
    'crunch_drehung': () => CoreMotions.crunch(twisting: true),
    'fahrrad_crunch': CoreMotions.bicycle,
    'situp': CoreMotions.situp,
    'situp_schraegbank': () => CoreMotions.situp(decline: true),
    'situp_drehung': () => CoreMotions.situp(twisting: true),
    'situp_drehung_schraegbank': () => CoreMotions.situp(twisting: true, decline: true),
    'flutter_kicks': () => CoreMotions.lyingRaise(flutter: true),
    'crunch_kabel_sitzend': () => CoreMotions.cableCrunch(seated: true),
    'beinheben_liegend': CoreMotions.lyingRaise,
    'beinheben_schraegbank': () => CoreMotions.lyingRaise(incline: true),
    'crunch_ball': () => CoreMotions.crunch(ball: true),
    'dead_bug_ball': () => CoreMotions.deadBug(ball: true),
  };
  // dart format on
}
