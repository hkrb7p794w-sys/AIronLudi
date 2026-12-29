import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import 'exercise_catalog.dart';
import 'exercise_library.dart';
import 'gym_session.dart';
import 'routine.dart';

/// Einzelne Muskeln für die Heatmap (feiner als `MuscleGroup`).
enum Muscle implements RawEnum {
  chest,
  frontDelts,
  sideDelts,
  rearDelts,
  traps,
  lats,
  lowerBack,
  biceps,
  triceps,
  forearms,
  abs,
  obliques,
  glutes,
  quads,
  hamstrings,
  adductors,
  calves;

  @override
  String get rawValue => name;

  String get id => rawValue;

  String get label => switch (this) {
    chest => tr('Brust'),
    frontDelts => tr('Vordere Schulter'),
    sideDelts => tr('Seitliche Schulter'),
    rearDelts => tr('Hintere Schulter'),
    traps => tr('Nacken (Trapez)'),
    lats => tr('Latissimus'),
    lowerBack => tr('Unterer Rücken'),
    biceps => tr('Bizeps'),
    triceps => tr('Trizeps'),
    forearms => tr('Unterarme'),
    abs => tr('Bauch'),
    obliques => tr('Seitliche Bauchmuskeln'),
    glutes => tr('Gesäß'),
    quads => tr('Oberschenkel vorn'),
    hamstrings => tr('Oberschenkel hinten'),
    adductors => tr('Adduktoren'),
    calves => tr('Waden'),
  };

  /// Zuordnung zur bisherigen Muskelgruppe (Filter in der Bibliothek).
  MuscleGroup get group => switch (this) {
    chest => MuscleGroup.chest,
    frontDelts || sideDelts || rearDelts => MuscleGroup.shoulders,
    traps || lats || lowerBack => MuscleGroup.back,
    biceps => MuscleGroup.biceps,
    triceps => MuscleGroup.triceps,
    forearms => MuscleGroup.forearms,
    abs || obliques => MuscleGroup.core,
    glutes || quads || hamstrings || adductors || calves => MuscleGroup.legs,
  };

  static Muscle? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

/// Wie stark eine Übung welchen Muskel beansprucht: Hauptmuskel 1, mitarbeitende Muskeln 0,5 („fractional sets“,
/// wie die Auswertung von Pelland et al. 2025). Praxis-Zuordnung, keine Messung.
abstract final class MuscleMap {
  static const primary = 1.0;
  static const secondary = 0.5;

  // dart format off
  static const Map<String, Map<Muscle, double>> table = {
    'bankdruecken': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'kurzhantel_bankdruecken': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'schraegbankdruecken': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5},
    'kurzhantel_schraegbankdruecken': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5},
    'brustpresse': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'fliegende': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'fliegende_kabel_hoch': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'liegestuetze': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5, Muscle.abs: 0.5},
    'klimmzug': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5, Muscle.forearms: 0.5},
    'latziehen': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5},
    'latziehen_einarmig': {Muscle.lats: 1.0, Muscle.biceps: 0.5},
    'rudern_langhantel': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5, Muscle.lowerBack: 0.5},
    'rudern_kurzhantel': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_kabel': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_koerpergewicht': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'kabel_pullover': {Muscle.lats: 1.0},
    'rueckenstrecker': {Muscle.lowerBack: 1.0, Muscle.glutes: 0.5, Muscle.hamstrings: 0.5},
    'schulterdruecken': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'kurzhantel_schulterdruecken': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'seitheben': {Muscle.sideDelts: 1.0},
    'seitheben_kabel': {Muscle.sideDelts: 1.0},
    'frontheben': {Muscle.frontDelts: 1.0},
    'reverse_fly': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    'reverse_fly_kabel': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    'face_pull': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    'aufrechtes_rudern': {Muscle.sideDelts: 1.0, Muscle.traps: 0.5},
    'shrugs': {Muscle.traps: 1.0},
    'bizeps_curl': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'kurzhantel_curl': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'hammer_curl': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'hammer_curl_kabel': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'kabel_curl_liegend': {Muscle.biceps: 1.0},
    'trizeps_pushdown': {Muscle.triceps: 1.0},
    'trizepsstrecken': {Muscle.triceps: 1.0},
    'trizeps_kabel_schraegbank': {Muscle.triceps: 1.0},
    'dips': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'dips_barren': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'handgelenk_curl': {Muscle.forearms: 1.0},
    'kniebeuge': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.lowerBack: 0.5},
    'goblet_squat': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'beinpresse': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'ausfallschritt': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'bulgarische_kniebeuge': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'rumaenisches_kreuzheben': {Muscle.hamstrings: 1.0, Muscle.glutes: 1.0, Muscle.lowerBack: 0.5},
    'kreuzheben': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.quads: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.forearms: 0.5},
    'hueftstoss': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beinstrecken': {Muscle.quads: 1.0},
    'beinbeugen': {Muscle.hamstrings: 1.0},
    'wadenheben': {Muscle.calves: 1.0},
    'kettlebell_swing': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5},
    'plank': {Muscle.abs: 1.0, Muscle.obliques: 0.5},
    'seitstuetz': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'dead_bug': {Muscle.abs: 1.0},
    'crunch': {Muscle.abs: 1.0},
    'crunch_geraet': {Muscle.abs: 1.0},
    'crunch_kabel': {Muscle.abs: 1.0},
    'beinheben': {Muscle.abs: 1.0},
    'pallof': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'rotation': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    // Schulterübungen aus der GymBook-Liste (14.12.2026), wie die gleichen Bewegungen oben.
    'frontheben_kabel': {Muscle.frontDelts: 1.0},
    'frontheben_kabel_einarmig': {Muscle.frontDelts: 1.0},
    'frontheben_kabel_einarmig_hammer': {Muscle.frontDelts: 1.0},
    'frontheben_eine_kurzhantel': {Muscle.frontDelts: 1.0},
    'frontheben_sitzend': {Muscle.frontDelts: 1.0},
    'frontheben_hammer': {Muscle.frontDelts: 1.0},
    'frontheben_einarmig_hammer': {Muscle.frontDelts: 1.0},
    'frontheben_langhantel': {Muscle.frontDelts: 1.0},
    'frontheben_langhantel_sitzend': {Muscle.frontDelts: 1.0},
    'innenrotation_kabel': {Muscle.frontDelts: 1.0, Muscle.chest: 0.5},
    'aussenrotation_kabel': {Muscle.rearDelts: 1.0},
    'arnold_press': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'arnold_press_stehend': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'arnold_press_einarmig': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_einarmig': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_einarmig_stehend': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5, Muscle.obliques: 0.5},
    'schulterdruecken_kettlebell_einarmig': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_landmine_einarmig_kniend': {Muscle.frontDelts: 1.0, Muscle.chest: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_landmine_einarmig': {Muscle.frontDelts: 1.0, Muscle.chest: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_landmine_kniend': {Muscle.frontDelts: 1.0, Muscle.chest: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_landmine': {Muscle.frontDelts: 1.0, Muscle.chest: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_geraet': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_multipresse': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_multipresse_stehend': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'nackendruecken_multipresse': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'nackendruecken_multipresse_stehend': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'schulterdruecken_sitzend': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'nackendruecken': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'seitheben_sitzend': {Muscle.sideDelts: 1.0},
    'seitheben_kettlebell': {Muscle.sideDelts: 1.0},
    'seitheben_landmine': {Muscle.sideDelts: 1.0},
    'reverse_fly_kabel_gebeugt': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    'reverse_fly_liegend': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    'reverse_fly_geraet': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    // Beinübungen aus der GymBook-Liste (14.12.2026, zweiter Teil).
    'beinstrecken_einbeinig': {Muscle.quads: 1.0},
    'beinstrecken_kabel_einbeinig': {Muscle.quads: 1.0},
    'beinpresse_45': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'beinpresse_45_einbeinig': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'beinpresse_einbeinig': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'sissy_squat': {Muscle.quads: 1.0},
    'sissy_squat_kniend': {Muscle.quads: 1.0},
    'sissy_squat_scheibe': {Muscle.quads: 1.0},
    'kniebeuge_breit': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 1.0, Muscle.lowerBack: 0.5},
    'belt_squat': {Muscle.quads: 1.0, Muscle.adductors: 1.0, Muscle.glutes: 0.5},
    'halbe_burpees': {Muscle.quads: 1.0, Muscle.hamstrings: 0.5, Muscle.calves: 0.5, Muscle.abs: 0.5},
    'sternspruenge': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.calves: 0.5},
    'adduktoren_geraet': {Muscle.adductors: 1.0},
    'adduktoren_kabel': {Muscle.adductors: 1.0},
    'good_morning_multipresse': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5, Muscle.lowerBack: 0.5},
    'good_morning': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5, Muscle.lowerBack: 0.5},
    'good_morning_sitzend': {Muscle.lowerBack: 1.0, Muscle.glutes: 0.5, Muscle.hamstrings: 0.5},
    'beinbeugen_liegend': {Muscle.hamstrings: 1.0},
    'beinbeugen_stehend': {Muscle.hamstrings: 1.0},
    'beinbeugen_kabel': {Muscle.hamstrings: 1.0},
    'beinbeugen_liegend_einbeinig': {Muscle.hamstrings: 1.0},
    'beinbeugen_einbeinig': {Muscle.hamstrings: 1.0},
    'nordic_curl': {Muscle.hamstrings: 1.0},
    'wadenheben_einbeinig': {Muscle.calves: 1.0},
    'wadenheben_multipresse_einbeinig': {Muscle.calves: 1.0},
    'wadenheben_kurzhantel_einbeinig': {Muscle.calves: 1.0},
    'wadenheben_koerpergewicht': {Muscle.calves: 1.0},
    'wadenheben_gebeugt': {Muscle.calves: 1.0},
    'wadenheben_sitzend': {Muscle.calves: 1.0},
    'wadenheben_multipresse': {Muscle.calves: 1.0},
    'wadenheben_kurzhantel_sitzend': {Muscle.calves: 1.0},
    'wadenheben_langhantel_sitzend': {Muscle.calves: 1.0},
    'wadenheben_langhantel': {Muscle.calves: 1.0},
    'wadenpresse': {Muscle.calves: 1.0},
    'abduktoren_liegend': {Muscle.glutes: 1.0},
    'abduktoren_geraet': {Muscle.glutes: 1.0},
    'abduktoren_geraet_stehend': {Muscle.glutes: 1.0},
    'abduktoren_kabel': {Muscle.glutes: 1.0},
    'hueftstoss_koerpergewicht': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstoss_ball': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstoss_geraet': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstoss_multipresse': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstoss_kurzhantel': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beckenheben': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beckenheben_bank': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beckenheben_kurzhantel': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beckenheben_langhantel': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beckenheben_langhantel_bank': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstrecken': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstrecken_geraet': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstrecken_kabel': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstrecken_bank': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'hueftstrecken_gebeugt': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'reverse_flutter_kicks': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5},
    'seitliche_ausfallschritte': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'step_ups': {Muscle.quads: 1.0, Muscle.glutes: 1.0},
    'ausfallschritt_koerpergewicht': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'ausfallschritt_kettlebell': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'ausfallschritt_langhantel': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'kniebeuge_eine_kurzhantel': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'goblet_squat_kettlebell': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'kniebeuge_koerpergewicht': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'kniebeuge_multipresse': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'kniebeuge_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'frontkniebeuge_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'kniebeuge_kurzhanteln_bank': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'frontkniebeuge': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.adductors: 0.5},
    'kniebeuge_bank': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.lowerBack: 0.5},
    'zercher_kabel': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.abs: 0.5},
    'zercher_multipresse': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.abs: 0.5},
    'zercher': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.abs: 0.5},
    'pistol_squat': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.abs: 0.5},
    'pistol_squat_kettlebell': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.abs: 0.5},
    'bulgarische_kniebeuge_koerpergewicht': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'bulgarische_kniebeuge_guertel': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'bulgarische_kniebeuge_langhantel': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'bulgarische_zercher': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.abs: 0.5},
    'hackenschmidt': {Muscle.quads: 1.0, Muscle.glutes: 0.5},
    'hackenschmidt_landmine': {Muscle.quads: 1.0, Muscle.glutes: 0.5},
    'kniebeuge_guertel': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'pendel_kniebeuge': {Muscle.quads: 1.0, Muscle.glutes: 0.5},
    'wandsitz': {Muscle.quads: 1.0},
    'rumpfdrehung_geraet': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'rumpfdrehung_landmine': {Muscle.obliques: 1.0, Muscle.abs: 0.5, Muscle.frontDelts: 0.5},
    'russische_drehungen': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'russische_drehungen_kettlebell': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'russische_drehungen_kurzhantel': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'rumpfdrehung_langhantel': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'rumpfdrehung_kabel_sitzend': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'seitbeugen_kabel': {Muscle.obliques: 1.0},
    'seitbeugen_kurzhantel': {Muscle.obliques: 1.0},
    'pallof_liegend': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'pallof_kniend': {Muscle.obliques: 1.0, Muscle.abs: 0.5},
    'bergsteiger': {Muscle.abs: 1.0, Muscle.frontDelts: 0.5, Muscle.quads: 0.5},
    'ab_roller': {Muscle.abs: 1.0, Muscle.lats: 0.5, Muscle.frontDelts: 0.5},
    'rollout_kurzhanteln': {Muscle.abs: 1.0, Muscle.lats: 0.5, Muscle.frontDelts: 0.5},
    'rollout_langhantel': {Muscle.abs: 1.0, Muscle.lats: 0.5, Muscle.frontDelts: 0.5},
    'rollout_sz': {Muscle.abs: 1.0, Muscle.lats: 0.5, Muscle.frontDelts: 0.5},
    'crunch_drehung': {Muscle.abs: 1.0, Muscle.obliques: 1.0},
    'fahrrad_crunch': {Muscle.abs: 1.0, Muscle.obliques: 1.0},
    'situp': {Muscle.abs: 1.0},
    'situp_schraegbank': {Muscle.abs: 1.0},
    'situp_drehung': {Muscle.abs: 1.0, Muscle.obliques: 1.0},
    'situp_drehung_schraegbank': {Muscle.abs: 1.0, Muscle.obliques: 1.0},
    'flutter_kicks': {Muscle.abs: 1.0},
    'crunch_kabel_sitzend': {Muscle.abs: 1.0},
    'beinheben_liegend': {Muscle.abs: 1.0},
    'beinheben_schraegbank': {Muscle.abs: 1.0},
    'crunch_ball': {Muscle.abs: 1.0},
    'dead_bug_ball': {Muscle.abs: 1.0},
    'handgelenk_curl_langhantel': {Muscle.forearms: 1.0},
    'handgelenk_curl_kabel': {Muscle.forearms: 1.0},
    'handgelenk_curl_kettlebell': {Muscle.forearms: 1.0},
    'handgelenkstrecken_kabel': {Muscle.forearms: 1.0},
    'handgelenkstrecken_kurzhanteln': {Muscle.forearms: 1.0},
    'handgelenkstrecken_langhantel': {Muscle.forearms: 1.0},
    'reverse_curl': {Muscle.forearms: 1.0, Muscle.biceps: 0.5},
    'reverse_preacher_kabel': {Muscle.forearms: 1.0, Muscle.biceps: 0.5},
    'reverse_preacher_kurzhanteln': {Muscle.forearms: 1.0, Muscle.biceps: 0.5},
    'reverse_preacher_langhantel': {Muscle.forearms: 1.0, Muscle.biceps: 0.5},
    'reverse_preacher_sz': {Muscle.forearms: 1.0, Muscle.biceps: 0.5},
    'reverse_spider_kurzhanteln': {Muscle.forearms: 1.0, Muscle.biceps: 0.5},
    'farmers_walk_hex': {Muscle.forearms: 1.0, Muscle.traps: 1.0, Muscle.abs: 0.5, Muscle.glutes: 0.5, Muscle.quads: 0.5},
    'farmers_walk_kettlebell': {Muscle.forearms: 1.0, Muscle.traps: 1.0, Muscle.abs: 0.5, Muscle.glutes: 0.5, Muscle.quads: 0.5},
    'farmers_walk_kurzhanteln': {Muscle.forearms: 1.0, Muscle.traps: 1.0, Muscle.abs: 0.5, Muscle.glutes: 0.5, Muscle.quads: 0.5},
    'zottman_curl': {Muscle.biceps: 1.0, Muscle.forearms: 1.0},
    'zottman_curl_sitzend': {Muscle.biceps: 1.0, Muscle.forearms: 1.0},
    'zottman_preacher': {Muscle.biceps: 1.0, Muscle.forearms: 1.0},
    'zottman_preacher_einarmig': {Muscle.biceps: 1.0, Muscle.forearms: 1.0},
    'curl_drehung': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_drehung_schraegbank': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_sitzend': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_schraegbank': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'hammer_curl_schraegbank': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_geraet': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_kabel_hoch': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_kabel_hoch_einarmig': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_kabel_tief_einarmig': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_kabel_ruecken': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_langhantel_breit': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'curl_sz_breit': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_geraet': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_kabel': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_hammer': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_kurzhanteln': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_langhantel': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_sz': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_einarmig_geraet': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'preacher_einarmig_stehend': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'spider_hammer': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'spider_kurzhanteln': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'spider_langhantel': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'spider_sz': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'konzentrations_curl': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'konzentrations_curl_kabel': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'konzentrations_curl_kettlebell': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'trizeps_geraet': {Muscle.triceps: 1.0},
    'trizeps_kabel_hoch_sitzend': {Muscle.triceps: 1.0},
    'trizeps_kabel_hoch': {Muscle.triceps: 1.0},
    'trizeps_kabel_hoch_hammer': {Muscle.triceps: 1.0},
    'trizeps_kabel_hammer': {Muscle.triceps: 1.0},
    'trizeps_kabel_tief_liegend': {Muscle.triceps: 1.0},
    'trizeps_kabel_tief': {Muscle.triceps: 1.0},
    'trizeps_kabel_tief_hammer_liegend': {Muscle.triceps: 1.0},
    'trizeps_kabel_tief_hammer': {Muscle.triceps: 1.0},
    'trizeps_kabel_tief_hammer_schraegbank': {Muscle.triceps: 1.0},
    'trizeps_kurzhantel_sitzend': {Muscle.triceps: 1.0},
    'trizeps_kurzhanteln_liegend': {Muscle.triceps: 1.0},
    'trizeps_langhantel_liegend': {Muscle.triceps: 1.0},
    'trizeps_sz_liegend': {Muscle.triceps: 1.0},
    'trizeps_sz_sitzend': {Muscle.triceps: 1.0},
    'trizeps_sz_schraegbank': {Muscle.triceps: 1.0},
    'kickback_gebeugt_einarmig': {Muscle.triceps: 1.0},
    'kickback_kabel_gebeugt_einarmig': {Muscle.triceps: 1.0},
    'trizeps_kabel_hoch_einarmig': {Muscle.triceps: 1.0},
    'trizeps_kabel_hammer_einarmig': {Muscle.triceps: 1.0},
    'trizeps_kurzhantel_einarmig_sitzend': {Muscle.triceps: 1.0},
    'trizeps_kurzhantel_einarmig': {Muscle.triceps: 1.0},
    'kickback': {Muscle.triceps: 1.0},
    'kickback_kabel': {Muscle.triceps: 1.0},
    'kickback_kabel_gebeugt': {Muscle.triceps: 1.0},
    'trizeps_kabel_ueberkreuz': {Muscle.triceps: 1.0},
    'trizeps_untergriff': {Muscle.triceps: 1.0},
    'trizeps_untergriff_einarmig': {Muscle.triceps: 1.0},
    'dips_bank': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'dips_ball': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'dips_geraet': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'bankdruecken_eng': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'kurzhantel_bankdruecken_eng': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'kurzhantel_schraegbankdruecken_eng': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'liegestuetze_eng': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'schraegliegestuetze_eng': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'liegestuetze_drehung': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5, Muscle.obliques: 0.5},
    'negativ_liegestuetze': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5},
    'negativ_liegestuetze_ball': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5, Muscle.abs: 0.5},
    'schraegliegestuetze': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'schraegliegestuetze_ball': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5, Muscle.abs: 0.5},
    'pullover_kurzhantel': {Muscle.chest: 1.0, Muscle.lats: 0.5, Muscle.triceps: 0.5},
    'pullover_kurzhantel_ball': {Muscle.chest: 1.0, Muscle.lats: 0.5, Muscle.triceps: 0.5},
    'pullover_langhantel': {Muscle.chest: 1.0, Muscle.lats: 0.5, Muscle.triceps: 0.5},
    'negativ_bankdruecken_kabel': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'negativ_bankdruecken_multipresse': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'negativ_bankdruecken_kurzhanteln': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'negativ_bankdruecken': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'schraegbankdruecken_multipresse': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5},
    'schraegbankdruecken_kabel': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5},
    'schraegbankdruecken_geraet': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5, Muscle.triceps: 0.5},
    'bankdruecken_geraet': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'bankdruecken_kabel_sitzend': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'bankdruecken_kabel': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'bankdruecken_multipresse': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'bankdruecken_breit': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'fliegende_kabel_tief': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'fliegende_schraegbank': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'fliegende_negativ': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'fliegende_geraet': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'fliegende_kabel': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'fliegende_kabel_schraegbank': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'latziehen_gestreckt_einarmig': {Muscle.lats: 1.0},
    'latziehen_geraet_untergriff': {Muscle.lats: 1.0, Muscle.biceps: 0.5},
    'latziehen_untergriff': {Muscle.lats: 1.0, Muscle.biceps: 0.5},
    'klimmzug_untergriff': {Muscle.lats: 1.0, Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'klimmzug_eng': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.forearms: 0.5},
    'latziehen_eng': {Muscle.lats: 1.0, Muscle.biceps: 0.5},
    'latziehen_geraet': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5},
    'latziehen_nacken': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5},
    'pullover_geraet': {Muscle.lats: 1.0, Muscle.chest: 0.5},
    'rudern_kurzhanteln_untergriff': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_langhantel_untergriff': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5, Muscle.lowerBack: 0.5},
    'rudern_langhantel_untergriff_schraegbank': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_kabel_einarmig_sitzend': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_kabel_einarmig': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_geraet': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_geraet_breit': {Muscle.lats: 1.0, Muscle.rearDelts: 0.5, Muscle.traps: 0.5},
    'rudern_kabel_breit': {Muscle.lats: 1.0, Muscle.rearDelts: 0.5, Muscle.traps: 0.5},
    'rudern_kettlebell_einarmig': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_landmine_einarmig': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_landmine': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'liegestuetz_rudern_ball': {Muscle.lats: 1.0, Muscle.abs: 0.5, Muscle.biceps: 0.5},
    'liegestuetz_rudern_kettlebell': {Muscle.lats: 1.0, Muscle.abs: 0.5, Muscle.biceps: 0.5},
    'liegestuetz_rudern': {Muscle.lats: 1.0, Muscle.abs: 0.5, Muscle.biceps: 0.5},
    'rudern_langhantel_liegend': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_langhantel_schraegbank': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_t_stange': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5, Muscle.lowerBack: 0.5},
    'rudern_t_stange_liegend': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_multipresse': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_kurzhanteln': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_kurzhanteln_schraegbank': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rueckenstrecker_geraet': {Muscle.lowerBack: 1.0, Muscle.glutes: 0.5, Muscle.hamstrings: 0.5},
    'rueckenstrecker_ball': {Muscle.lowerBack: 1.0, Muscle.glutes: 0.5, Muscle.hamstrings: 0.5},
    'superman': {Muscle.lowerBack: 1.0, Muscle.glutes: 0.5},
    'zercher_rueckenstrecker': {Muscle.lowerBack: 1.0, Muscle.glutes: 0.5, Muscle.hamstrings: 0.5},
    'jefferson_curl': {Muscle.lowerBack: 1.0, Muscle.hamstrings: 0.5},
    'jefferson_curl_kurzhanteln': {Muscle.lowerBack: 1.0, Muscle.hamstrings: 0.5},
    'jefferson_curl_langhantel': {Muscle.lowerBack: 1.0, Muscle.hamstrings: 0.5},
    'kreuzheben_hex': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.forearms: 0.5},
    'kreuzheben_multipresse': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.quads: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.forearms: 0.5},
    'kreuzheben_kurzhanteln': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.quads: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.forearms: 0.5},
    'zercher_kreuzheben': {Muscle.glutes: 1.0, Muscle.quads: 0.5, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5, Muscle.abs: 0.5},
    'kreuzheben_gestreckt': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5, Muscle.lowerBack: 0.5},
    'kreuzheben_gestreckt_kurzhanteln': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5, Muscle.lowerBack: 0.5},
    'sumo_kreuzheben': {Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.quads: 0.5, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5},
    'rumaenisches_kreuzheben_kettlebell': {Muscle.hamstrings: 1.0, Muscle.glutes: 1.0, Muscle.lowerBack: 0.5},
    'rumaenisches_kreuzheben_kurzhanteln': {Muscle.hamstrings: 1.0, Muscle.glutes: 1.0, Muscle.lowerBack: 0.5},
    'swing_kurzhantel': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5},
    'swing_kettlebell_einarmig': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5},
    'reissen': {Muscle.glutes: 1.0, Muscle.quads: 0.5, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.frontDelts: 0.5},
    'reissen_kettlebell_einarmig': {Muscle.glutes: 1.0, Muscle.quads: 0.5, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.frontDelts: 0.5},
    'reissen_kurzhantel_einarmig': {Muscle.glutes: 1.0, Muscle.quads: 0.5, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5, Muscle.traps: 0.5, Muscle.frontDelts: 0.5},
    'burpees': {Muscle.quads: 1.0, Muscle.glutes: 0.5, Muscle.chest: 0.5, Muscle.abs: 0.5},
    'shrugs_geraet': {Muscle.traps: 1.0},
    'shrugs_multipresse': {Muscle.traps: 1.0},
    'shrugs_hex': {Muscle.traps: 1.0},
    'shrugs_kurzhanteln': {Muscle.traps: 1.0},
    'aufrechtes_rudern_sz': {Muscle.sideDelts: 1.0, Muscle.traps: 0.5},
    'aufrechtes_rudern_kabel': {Muscle.sideDelts: 1.0, Muscle.traps: 0.5},
    'aufrechtes_rudern_kettlebell': {Muscle.sideDelts: 1.0, Muscle.traps: 0.5},
    'aufrechtes_rudern_kurzhanteln': {Muscle.sideDelts: 1.0, Muscle.traps: 0.5},
    'aufrechtes_rudern_einarmig': {Muscle.sideDelts: 1.0, Muscle.traps: 0.5},
    // Ergänzung vom 23.12.2026
    'liegestuetze_knie': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'liegestuetze_breit': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'liegestuetze_explosiv': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'liegestuetze_archer': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5, Muscle.obliques: 0.5},
    'liegestuetze_schlinge': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5, Muscle.abs: 0.5},
    'floor_press': {Muscle.chest: 1.0, Muscle.triceps: 1.0, Muscle.frontDelts: 0.5},
    'floor_press_kurzhanteln': {Muscle.chest: 1.0, Muscle.triceps: 1.0, Muscle.frontDelts: 0.5},
    'hex_press': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'svend_press': {Muscle.chest: 1.0, Muscle.frontDelts: 0.5},
    'dips_brust': {Muscle.chest: 1.0, Muscle.triceps: 1.0, Muscle.frontDelts: 0.5},
    'brustpresse_band': {Muscle.chest: 1.0, Muscle.triceps: 0.5, Muscle.frontDelts: 0.5},
    'klimmzug_neutral': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5, Muscle.forearms: 0.5},
    'klimmzug_geraet': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5},
    'klimmzug_band': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5, Muscle.forearms: 0.5},
    'schulterblatt_klimmzug': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.forearms: 0.5},
    'muscle_up': {Muscle.lats: 1.0, Muscle.chest: 0.5, Muscle.triceps: 1.0, Muscle.biceps: 0.5, Muscle.frontDelts: 0.5},
    'rack_pull': {Muscle.lowerBack: 1.0, Muscle.traps: 1.0, Muscle.glutes: 0.5, Muscle.hamstrings: 0.5, Muscle.forearms: 0.5},
    'pendlay_rudern': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5, Muscle.lowerBack: 0.5},
    'meadows_rudern': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_schlinge': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'rudern_band': {Muscle.lats: 1.0, Muscle.traps: 0.5, Muscle.rearDelts: 0.5, Muscle.biceps: 0.5},
    'latziehen_band': {Muscle.lats: 1.0, Muscle.biceps: 0.5, Muscle.rearDelts: 0.5},
    'push_press': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5, Muscle.quads: 0.5, Muscle.glutes: 0.5},
    'push_press_kurzhanteln': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5, Muscle.quads: 0.5, Muscle.glutes: 0.5},
    'z_press': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5, Muscle.abs: 0.5},
    'schulterdruecken_band': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'seitheben_band': {Muscle.sideDelts: 1.0},
    'seitheben_geraet': {Muscle.sideDelts: 1.0},
    'y_heben': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5, Muscle.sideDelts: 0.5},
    'band_pull_apart': {Muscle.rearDelts: 1.0, Muscle.traps: 0.5},
    'pike_liegestuetze': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 0.5},
    'handstand_liegestuetze': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.triceps: 1.0, Muscle.abs: 0.5},
    'aussenrotation_band': {Muscle.rearDelts: 1.0},
    'innenrotation_band': {Muscle.frontDelts: 1.0, Muscle.chest: 0.5},
    'aussenrotation_liegend': {Muscle.rearDelts: 1.0},
    'cuban_press': {Muscle.sideDelts: 1.0, Muscle.rearDelts: 1.0, Muscle.frontDelts: 0.5, Muscle.traps: 0.5},
    'curl_band': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'drag_curl': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'hammer_curl_ueberkreuz': {Muscle.biceps: 1.0, Muscle.forearms: 0.5},
    'trizeps_band': {Muscle.triceps: 1.0},
    'trizeps_band_ueberkopf': {Muscle.triceps: 1.0},
    'jm_press': {Muscle.triceps: 1.0, Muscle.chest: 0.5, Muscle.frontDelts: 0.5},
    'tate_press': {Muscle.triceps: 1.0},
    'aushaengen': {Muscle.forearms: 1.0, Muscle.lats: 0.5},
    'plate_pinch': {Muscle.forearms: 1.0},
    'wrist_roller': {Muscle.forearms: 1.0, Muscle.frontDelts: 0.5},
    'ausfallschritt_rueckwaerts': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'ausfallschritt_rueckwaerts_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'ausfallschritt_gehend': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'ausfallschritt_gehend_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.forearms: 0.5},
    'split_squat': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'split_squat_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'knicks_ausfallschritt': {Muscle.glutes: 1.0, Muscle.quads: 1.0, Muscle.adductors: 0.5},
    'step_ups_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 1.0},
    'box_jumps': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.calves: 0.5},
    'squat_jumps': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.calves: 0.5},
    'cossack_squat': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 1.0},
    'rdl_einbeinig_kurzhanteln': {Muscle.hamstrings: 1.0, Muscle.glutes: 1.0, Muscle.lowerBack: 0.5},
    'rdl_einbeinig_kettlebell': {Muscle.hamstrings: 1.0, Muscle.glutes: 1.0, Muscle.lowerBack: 0.5},
    'hueftstoss_einbeinig': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'beckenheben_einbeinig': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5},
    'kabel_pull_through': {Muscle.glutes: 1.0, Muscle.hamstrings: 1.0, Muscle.lowerBack: 0.5},
    'glute_ham_raise': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5, Muscle.calves: 0.5},
    'reverse_hyper': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.lowerBack: 0.5},
    'tibialis_raise': {Muscle.calves: 0.5},
    'clamshell_band': {Muscle.glutes: 1.0},
    'seitgang_band': {Muscle.glutes: 1.0, Muscle.quads: 0.5},
    'copenhagen_plank': {Muscle.adductors: 1.0, Muscle.obliques: 0.5},
    'beinbeugen_ball': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5},
    'beinbeugen_gleitend': {Muscle.hamstrings: 1.0, Muscle.glutes: 0.5},
    'hueftbeuger_kabel': {Muscle.quads: 1.0, Muscle.abs: 0.5},
    'overhead_squat': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.sideDelts: 0.5, Muscle.abs: 0.5},
    'safety_bar_kniebeuge': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.lowerBack: 0.5},
    'kniebeuge_pause': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5, Muscle.lowerBack: 0.5},
    'kniebeuge_band': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.adductors: 0.5},
    'kreuzheben_defizit': {Muscle.glutes: 1.0, Muscle.hamstrings: 1.0, Muscle.lowerBack: 0.5, Muscle.quads: 0.5, Muscle.forearms: 0.5},
    'thruster': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.frontDelts: 1.0, Muscle.triceps: 0.5},
    'thruster_kurzhanteln': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.frontDelts: 1.0, Muscle.triceps: 0.5},
    'wall_ball': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.frontDelts: 0.5},
    'umsetzen': {Muscle.glutes: 1.0, Muscle.quads: 1.0, Muscle.hamstrings: 0.5, Muscle.traps: 0.5, Muscle.lowerBack: 0.5},
    'stossen': {Muscle.glutes: 1.0, Muscle.quads: 1.0, Muscle.hamstrings: 0.5, Muscle.traps: 0.5, Muscle.frontDelts: 1.0, Muscle.triceps: 0.5},
    'umsetzen_kurzhanteln': {Muscle.glutes: 1.0, Muscle.quads: 1.0, Muscle.hamstrings: 0.5, Muscle.traps: 0.5},
    'umsetzen_kettlebell': {Muscle.glutes: 1.0, Muscle.hamstrings: 0.5, Muscle.quads: 0.5, Muscle.traps: 0.5, Muscle.forearms: 0.5},
    'umsetzen_druecken_kettlebell': {Muscle.glutes: 1.0, Muscle.frontDelts: 1.0, Muscle.triceps: 0.5, Muscle.hamstrings: 0.5, Muscle.quads: 0.5},
    'schlitten_schieben': {Muscle.quads: 1.0, Muscle.glutes: 1.0, Muscle.calves: 0.5, Muscle.frontDelts: 0.5},
    'schlitten_ziehen': {Muscle.quads: 1.0, Muscle.calves: 0.5, Muscle.glutes: 0.5},
    'battle_ropes': {Muscle.frontDelts: 1.0, Muscle.sideDelts: 0.5, Muscle.forearms: 0.5, Muscle.abs: 0.5},
    'seilspringen': {Muscle.calves: 1.0, Muscle.quads: 0.5, Muscle.forearms: 0.5},
    'turkish_getup': {Muscle.abs: 1.0, Muscle.obliques: 1.0, Muscle.frontDelts: 0.5, Muscle.glutes: 0.5, Muscle.quads: 0.5},
    'hollow_hold': {Muscle.abs: 1.0},
    'bird_dog': {Muscle.abs: 1.0, Muscle.lowerBack: 1.0, Muscle.glutes: 0.5},
    'toes_to_bar': {Muscle.abs: 1.0, Muscle.obliques: 0.5, Muscle.forearms: 0.5, Muscle.lats: 0.5},
    'knieheben_haengend': {Muscle.abs: 1.0, Muscle.obliques: 0.5, Muscle.forearms: 0.5},
    'knieheben_stuetz': {Muscle.abs: 1.0, Muscle.obliques: 0.5},
    'reverse_crunch': {Muscle.abs: 1.0},
    'v_ups': {Muscle.abs: 1.0},
    'l_sit': {Muscle.abs: 1.0, Muscle.quads: 0.5, Muscle.triceps: 0.5},
    'dragon_flag': {Muscle.abs: 1.0, Muscle.obliques: 0.5, Muscle.lats: 0.5},
    'woodchopper_hoch': {Muscle.obliques: 1.0, Muscle.abs: 0.5, Muscle.lats: 0.5},
    'woodchopper_tief': {Muscle.obliques: 1.0, Muscle.abs: 0.5, Muscle.frontDelts: 0.5},
    'seitstuetz_hueftheben': {Muscle.obliques: 1.0, Muscle.abs: 0.5, Muscle.glutes: 0.5},
    'plank_schultertippen': {Muscle.abs: 1.0, Muscle.obliques: 0.5, Muscle.frontDelts: 0.5},
    'koffertragen': {Muscle.obliques: 1.0, Muscle.forearms: 1.0, Muscle.traps: 0.5, Muscle.glutes: 0.5},
    'ueberkopf_tragen': {Muscle.abs: 1.0, Muscle.obliques: 1.0, Muscle.frontDelts: 0.5, Muscle.traps: 0.5},
    'baerengang': {Muscle.abs: 1.0, Muscle.frontDelts: 0.5, Muscle.quads: 0.5},
  };
  // dart format on

  /// Hauptmuskel je Muskelgruppe (für eigene und unbekannte Übungen).
  static const Map<MuscleGroup, Muscle> main = {
    MuscleGroup.chest: Muscle.chest,
    MuscleGroup.back: Muscle.lats,
    MuscleGroup.shoulders: Muscle.sideDelts,
    MuscleGroup.biceps: Muscle.biceps,
    MuscleGroup.triceps: Muscle.triceps,
    MuscleGroup.legs: Muscle.quads,
    MuscleGroup.core: Muscle.abs,
    MuscleGroup.forearms: Muscle.forearms,
  };

  /// Beanspruchung einer Übung; eigene Übungen über Muskelgruppe und mitarbeitende Gruppen.
  static Map<Muscle, double> involvement(
    String exerciseID, {
    required MuscleGroup group,
    List<ExerciseInfo> custom = const [],
  }) {
    if (table[exerciseID] case final known?) return known;
    final result = <Muscle, double>{};
    final info = ExerciseLibrary.info(exerciseID, custom: custom);
    if (main[info?.group ?? group] case final muscle?) result[muscle] = primary;
    for (final other in info?.secondary ?? const <MuscleGroup>[]) {
      if (main[other] case final muscle? when result[muscle] == null) result[muscle] = secondary;
    }
    return result;
  }
}

/// Erholungsstand eines Muskels.
enum MuscleRecovery {
  /// Nennenswert belastet in den letzten 48 h: vermutlich noch in der Erholung.
  recovering,

  /// Bereit.
  ready,

  /// Länger als `neglectedDays` ohne nennenswerte Belastung (oder noch nie).
  neglected;

  String get label => switch (this) {
    recovering => tr('vermutlich noch in der Erholung'),
    ready => 'bereit',
    neglected => tr('länger nicht trainiert'),
  };
}

/// Stand eines Muskels.
final class MuscleStatus {
  const MuscleStatus({
    required this.muscle,
    required this.weeklySets,
    required this.averageWeeklySets,
    required this.lastLoaded,
    required this.recovery,
    this.hasSets = false,
  });

  final Muscle muscle;

  /// Effektive Sätze der letzten 7 Tage.
  final double weeklySets;

  /// Effektive Sätze der letzten 28 Tage, je Woche gemittelt.
  final double averageWeeklySets;

  /// Letzte nennenswerte Belastung.
  final DateTime? lastLoaded;
  final MuscleRecovery recovery;
  final bool hasSets;

  String get id => muscle.rawValue;

  /// Unter dem, was als ausreichend gilt.
  bool get isLow => weeklySets < MuscleLoad.weeklyEnough;

  @override
  String toString() => 'MuscleStatus($muscle, $weeklySets, $averageWeeklySets, $recovery)';
}

/// Muskelbeanspruchung aus Arbeitssätzen: Hauptmuskel zählt einen Satz voll, mitarbeitende Muskeln halb. Ein Satz
/// zählt je Muskel genau einmal (keine Doppelzählung über Gruppen). Sätze weit weg vom Versagen (RIR 4 oder mehr)
/// und Drop-Sätze zählen halb, Aufwärmsätze nicht. Grundlage: Sätze je Muskel und Woche (Schoenfeld et al. 2017,
/// Pelland et al. 2025); die Gewichte 1/0,5 und die Regenerationsgrenzen sind Praxiswerte, keine Messung von
/// Ermüdung.
abstract final class MuscleLoad {
  /// Unter dieser Menge (Sätze je Muskel) gilt eine Einheit nicht als nennenswerte Belastung.
  static const meaningfulSets = 2.0;

  /// So lange nach nennenswerter Belastung gilt ein Muskel als „vermutlich noch in der Erholung“.
  static const recoveryHours = 48.0;

  /// Ab so vielen Tagen ohne nennenswerte Belastung: „länger nicht trainiert“.
  static const neglectedDays = 10;

  /// Ab so vielen Sätzen pro Woche gilt ein Muskel als ausreichend trainiert – wie `MuscleVolume.goodLower`.
  static const weeklyEnough = MuscleVolume.goodLower * 1.0;

  /// Volle Farbe in der Wochen-Heatmap.
  static const weeklyFull = 10.0;

  /// Wie stark ein Satz zählt.
  static double setFactor(LoggedSet set) {
    if (set.kind == SetKind.warmup || set.reps <= 0) return 0;
    if (set.kind == SetKind.drop) return 0.5;
    if (set.rir case final rir? when rir >= 4) return 0.5;
    return 1;
  }

  /// Effektive Sätze je Muskel einer Einheit (nur abgehakte Sätze).
  static Map<Muscle, double> session(GymSession session, {List<ExerciseInfo> custom = const []}) {
    final result = <Muscle, double>{};
    for (final exercise in session.exercises) {
      final sets = exercise.sets.where((set) => set.done).fold(0.0, (sum, set) => sum + setFactor(set));
      if (sets <= 0) continue;
      final involvement = MuscleMap.involvement(exercise.exerciseID, group: exercise.group, custom: custom);
      for (final MapEntry(key: muscle, value: share) in involvement.entries) {
        result[muscle] = (result[muscle] ?? 0) + sets * share;
      }
    }
    return result;
  }

  /// Geplante Sätze je Muskel einer Routine (eine Einheit).
  static Map<Muscle, double> routine(Routine routine, {List<ExerciseInfo> custom = const []}) {
    final result = <Muscle, double>{};
    for (final item in routine.items) {
      final group = ExerciseLibrary.info(item.exerciseID, custom: custom)?.group ?? MuscleGroup.other;
      for (final MapEntry(key: muscle, value: share) in MuscleMap.involvement(
        item.exerciseID,
        group: group,
        custom: custom,
      ).entries) {
        result[muscle] = (result[muscle] ?? 0) + item.sets * share;
      }
    }
    return result;
  }

  /// Stand je Muskel zu [now]: Wochensätze, Mittel über 4 Wochen, letzte Belastung, Regeneration.
  static List<MuscleStatus> status({
    required List<GymSession> sessions,
    required DateTime now,
    List<ExerciseInfo> custom = const [],
  }) {
    final week = now.subtract(const Duration(days: 7));
    final month = now.subtract(const Duration(days: 28));
    final weekly = <Muscle, double>{};
    final monthly = <Muscle, double>{};
    final last = <Muscle, DateTime>{};
    final touched = <Muscle>{};
    for (final item in sessions) {
      if (item.start.isAfter(now)) continue;
      final load = session(item, custom: custom);
      for (final MapEntry(key: muscle, value: sets) in load.entries) {
        if (sets > 0) touched.add(muscle);
        if (!item.start.isBefore(week)) weekly[muscle] = (weekly[muscle] ?? 0) + sets;
        if (!item.start.isBefore(month)) monthly[muscle] = (monthly[muscle] ?? 0) + sets;
        final finished = item.end ?? item.start;
        final previous = last[muscle];
        if (sets >= meaningfulSets && (previous == null || previous.isBefore(finished))) last[muscle] = finished;
      }
    }
    return [
      for (final muscle in Muscle.values)
        () {
          final lastLoaded = last[muscle];
          final hours = lastLoaded == null ? null : now.difference(lastLoaded).inMicroseconds / 1e6 / 3600;
          final MuscleRecovery recovery;
          if (hours != null && hours < recoveryHours) {
            recovery = MuscleRecovery.recovering;
          } else if (hours != null && hours < neglectedDays * 24) {
            recovery = MuscleRecovery.ready;
          } else {
            recovery = MuscleRecovery.neglected;
          }
          return MuscleStatus(
            muscle: muscle,
            weeklySets: ((weekly[muscle] ?? 0) * 10).roundToDouble() / 10,
            averageWeeklySets: ((monthly[muscle] ?? 0) / 4 * 10).roundToDouble() / 10,
            lastLoaded: lastLoaded,
            recovery: recovery,
            hasSets: touched.contains(muscle),
          );
        }(),
    ];
  }

  /// Farbstufe 0…1 für die Heatmap: 0 = nichts, 1 = viel (ab [full] Sätzen).
  static double intensity(double sets, {required double full}) {
    if (full <= 0) return 0;
    return math.min(math.max(sets / full, 0), 1);
  }
}
