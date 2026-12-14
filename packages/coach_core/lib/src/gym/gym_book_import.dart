import 'dart:convert';
import 'dart:math' as math;

import '../calendar/calendar_day.dart';
import 'exercise_catalog.dart';
import 'exercise_library.dart';
import 'gym_session.dart';

/// Eine Zeile aus `ZEXERCISELOG`.
final class GymBookLogRow {
  const GymBookLogRow({
    required this.day,
    required this.secondsOfDay,
    required this.exercise,
    this.region,
    this.muscles,
    this.equipment,
    required this.frequency,
    this.frequencyUnit = 'x',
    required this.quantity,
    this.quantityUnit = 'kg',
    this.skipped = false,
    this.workout,
  });

  final String day;
  final double secondsOfDay;
  final String exercise;

  /// z. B. `020.chest`
  final String? region;

  /// z. B. `041.armFlexors|040.armExtensors`
  final String? muscles;

  /// z. B. `070.cableMachine`
  final String? equipment;
  final double? frequency;

  /// `x` Wiederholungen, `s` Sekunden, `m` Distanz
  final String? frequencyUnit;
  final double? quantity;
  final String? quantityUnit;
  final bool skipped;
  final String? workout;
}

/// Ergebnis eines Imports.
final class GymBookResult {
  const GymBookResult({required this.sessions, required this.newCustom, required this.ignoredRows});

  final List<GymSession> sessions;

  /// Neue eigene Übungen für GymBook-Übungen ohne Gegenstück in der Bibliothek.
  final List<ExerciseInfo> newCustom;

  /// Zeilen, die nicht übernommen wurden (ausgelassen, Ausdauer, ohne Wiederholungen).
  final int ignoredRows;
}

/// Verlauf aus einem GymBook-Backup („GymBook-Backup-….database“, SQLite/Core Data) übernehmen. Die App liest die
/// Zeilen aus `ZEXERCISELOG` (verbunden mit `ZEXERCISE` und `ZWORKOUT`); hier werden sie zu Einheiten.
///
/// Felder im Backup (GymBook 7.1.9): `ZDAY` = Tag (`yyyy-MM-dd`), `ZTIME` = Sekunden seit Mitternacht,
/// `ZFREQUENCYVALUE` = Wiederholungen bzw. Sekunden (`ZFREQUENCYUNIT` `x` bzw. `s`), `ZQUANTITYVALUE` = Gewicht in
/// `ZQUANTITYUNIT` (kg), `ZSKIPPED` = ausgelassen. Ausdauer-Einträge (`m`, km) gehören nicht ins Gym-Protokoll.
abstract final class GymBookImport {
  /// GymBook-Übungen mit gleichem Bewegungsablauf in der Bibliothek. Varianten mit anderem Gerät (Multipresse,
  /// Maschine statt Langhantel) sind eigene Übungen, weil die Gewichte nicht vergleichbar sind; GymBook-Übungen ohne
  /// Eintrag werden beim Import eigene Übungen. Die Bibliothekssuche findet die Übungen auch unter diesen Namen.
  static const Map<String, String> mapping = {
    'Dips am Barren': 'dips_barren',
    'Einarmiges Seitwärtsheben am Tiefen Kabel': 'seitheben_kabel',
    'Curls in Hammerhaltung am Kabel': 'hammer_curl_kabel',
    'Lat-Ziehen mit Breitem Griff': 'latziehen',
    'Bankdrücken mit Langhantel': 'bankdruecken',
    'Armstrecken am Kabel': 'trizeps_pushdown',
    'Enges Rudern am Kabel Sitzend': 'rudern_kabel',
    'Schrägbankdrücken mit Langhantel': 'schraegbankdruecken',
    'Armstrecken am Tiefen Kabel auf Schrägbank': 'trizeps_kabel_schraegbank',
    'Beinstrecken': 'beinstrecken',
    'Fersenheben am Gerät Stehend': 'wadenheben',
    'Crunches am Gerät': 'crunch_geraet',
    'Beinbeugen Sitzend': 'beinbeugen',
    'Beinpressen Sitzend': 'beinpresse',
    'Curls am Kabel liegend': 'kabel_curl_liegend',
    'Flyings am Hohen Kabel': 'fliegende_kabel_hoch',
    'Einarmiges Lat-Ziehen': 'latziehen_einarmig',
    'Oberkörperheben': 'rueckenstrecker',
    'Face-Pulls am Kabel Sitzend': 'face_pull',
    'Crunches am Kabel Kniend': 'crunch_kabel',
    'Reverse-Flyings am Hohen Kabel': 'reverse_fly_kabel',
    'Pallof-Press am Kabel': 'pallof',
    'Planks': 'plank',
    'Pull-Over am Kabel Sitzend': 'kabel_pullover',
    'Bulgarische Split-Kniebeugen mit Kurzhanteln': 'bulgarische_kniebeuge',
    'Rumänisches Kreuzheben mit Langhantel': 'rumaenisches_kreuzheben',
    'Beinheben am Gerät': 'beinheben',
    'Abwechselnde Curls in Hammerhaltung': 'hammer_curl',
    'Curls mit SZ-Stange': 'bizeps_curl',
    // Schulterübungen aus der GymBook-Liste (14.12.2026); „abwechselnd“ wie beidarmig.
    'Abwechselndes Vorwärtsheben mit Kurzhanteln': 'frontheben',
    'Vorwärtsheben mit Kurzhanteln': 'frontheben',
    'Vorwärtsheben am Kabel': 'frontheben_kabel',
    'Einarmiges Vorwärtsheben am Kabel': 'frontheben_kabel_einarmig',
    'Einarmiges Vorwärtsheben am Kabel in Hammerhaltung': 'frontheben_kabel_einarmig_hammer',
    'Vorwärtsheben mit Einer Kurzhantel': 'frontheben_eine_kurzhantel',
    'Vorwärtsheben mit Kurzhanteln Sitzend': 'frontheben_sitzend',
    'Abwechselndes Vorwärtsheben mit Kurzhanteln in Hammerhaltung': 'frontheben_hammer',
    'Einarmiges Vorwärtsheben mit Kurzhantel in Hammerhaltung': 'frontheben_einarmig_hammer',
    'Vorwärtsheben mit Langhantel': 'frontheben_langhantel',
    'Vorwärtsheben mit Langhantel Sitzend': 'frontheben_langhantel_sitzend',
    'Innenrotation am Kabel Stehend': 'innenrotation_kabel',
    'Aussenrotation am Kabel Stehend': 'aussenrotation_kabel',
    'Hochstemmen der Kurzhanteln mit Drehung': 'arnold_press',
    'Hochstemmen der Kurzhanteln mit Drehung Stehend': 'arnold_press_stehend',
    'Einarmiges Hochstemmen der Kurzhantel mit Drehung': 'arnold_press_einarmig',
    'Hochstemmen der Kurzhanteln': 'kurzhantel_schulterdruecken',
    'Hochstemmen der Kurzhanteln Stehend': 'kurzhantel_schulterdruecken',
    'Einarmiges Hochstemmen der Kurzhantel': 'schulterdruecken_einarmig',
    'Einarmiges Hochstemmen der Kurzhantel Stehend': 'schulterdruecken_einarmig_stehend',
    'Einarmiges Hochstemmen mit Kugelhantel': 'schulterdruecken_kettlebell_einarmig',
    'Einarmiges Hochstemmen mit Landmine Kniend': 'schulterdruecken_landmine_einarmig_kniend',
    'Einarmiges Hochstemmen mit Landmine Stehend': 'schulterdruecken_landmine_einarmig',
    'Hochstemmen mit Landmine Kniend': 'schulterdruecken_landmine_kniend',
    'Hochstemmen mit Landmine Stehend': 'schulterdruecken_landmine',
    'Hochstemmen am Gerät': 'schulterdruecken_geraet',
    'Hochstemmen an Multipresse Vorn': 'schulterdruecken_multipresse',
    'Hochstemmen an Multipresse Vorn Stehend': 'schulterdruecken_multipresse_stehend',
    'Hochstemmen an Multipresse Hinten': 'nackendruecken_multipresse',
    'Hochstemmen an Multipresse Hinten Stehend': 'nackendruecken_multipresse_stehend',
    'Hochstemmen der Langhantel Vorn': 'schulterdruecken_sitzend',
    'Hochstemmen der Langhantel Vorn Stehend': 'schulterdruecken',
    'Hochstemmen der Langhantel Hinten': 'nackendruecken',
    'Seitwärtsheben mit Kurzhanteln': 'seitheben',
    'Seitwärtsheben mit Kurzhanteln Sitzend': 'seitheben_sitzend',
    'Seitwärtsheben mit Kugelhanteln': 'seitheben_kettlebell',
    'Seitwärtsheben mit Landmine': 'seitheben_landmine',
    'Seitwärtsheben mit Kurzhanteln Gebeugt': 'reverse_fly',
    'Abwechselndes Seitwärtsheben mit Kurzhanteln Gebeugt': 'reverse_fly',
    'Seitwärtsheben am Kabel Gebeugt': 'reverse_fly_kabel_gebeugt',
    'Seitwärtsheben mit Kurzhanteln Liegend': 'reverse_fly_liegend',
    'Reverse-Flyings am Gerät': 'reverse_fly_geraet',
    // Beinübungen aus der GymBook-Liste (14.12.2026, zweiter Teil).
    'Einbeiniges Beinstrecken': 'beinstrecken_einbeinig',
    'Einbeiniges Beinstrecken am Kabel': 'beinstrecken_kabel_einbeinig',
    'Beinpressen': 'beinpresse_45',
    'Einbeiniges Beinpressen': 'beinpresse_45_einbeinig',
    'Einbeiniges Beinpressen Sitzend': 'beinpresse_einbeinig',
    'Sissy-Kniebeugen': 'sissy_squat',
    'Sissy-Kniebeugen Kniend': 'sissy_squat_kniend',
    'Sissy-Kniebeugen mit Platte': 'sissy_squat_scheibe',
    'Kniebeugen mit Langhantel mit Breitem Stand': 'kniebeuge_breit',
    'Sumo Kniebeugen mit Gürtel am Gerät': 'belt_squat',
    'Halbe Burpees': 'halbe_burpees',
    'Sternsprünge': 'sternspruenge',
    'Adduktoren am Gerät': 'adduktoren_geraet',
    'Adduktoren am Kabel': 'adduktoren_kabel',
    'Good Mornings an Multipresse': 'good_morning_multipresse',
    'Good Mornings mit Langhantel': 'good_morning',
    'Good Mornings mit Langhantel Sitzend': 'good_morning_sitzend',
    'Beinbeugen Liegend': 'beinbeugen_liegend',
    'Beinbeugen Stehend': 'beinbeugen_stehend',
    'Beinbeugen am Kabel Stehend': 'beinbeugen_kabel',
    'Einbeinige Beinbeugen Liegend': 'beinbeugen_liegend_einbeinig',
    'Einbeinige Beinbeugen Sitzend': 'beinbeugen_einbeinig',
    'Nordische Beinbeugen': 'nordic_curl',
    'Einbeiniges Fersenheben Stehend': 'wadenheben_einbeinig',
    'Einbeiniges Fersenheben an Multipresse Stehend': 'wadenheben_multipresse_einbeinig',
    'Einbeiniges Fersenheben mit Kurzhantel Stehend': 'wadenheben_kurzhantel_einbeinig',
    'Fersenheben Stehend': 'wadenheben_koerpergewicht',
    'Fersenheben am Gerät Gebeugt': 'wadenheben_gebeugt',
    'Fersenheben am Gerät Sitzend': 'wadenheben_sitzend',
    'Fersenheben an Multipresse Stehend': 'wadenheben_multipresse',
    'Fersenheben mit Kurzhanteln Sitzend': 'wadenheben_kurzhantel_sitzend',
    'Fersenheben mit Langhantel Sitzend': 'wadenheben_langhantel_sitzend',
    'Fersenheben mit Langhantel Stehend': 'wadenheben_langhantel',
    'Wadenpressen': 'wadenpresse',
    // Gesäß und Kniebeugen aus der GymBook-Liste (14.12.2026, dritter Teil).
    'Hüftheben mit Langhantel': 'hueftstoss',
    'Ausfallschritte mit Kurzhanteln': 'ausfallschritt',
    'Goblet-Kniebeugen mit Kurzhantel': 'goblet_squat',
    'Kniebeugen mit Langhantel': 'kniebeuge',
    'Abduktion des Beins Liegend': 'abduktoren_liegend',
    'Abduktion des Beins am Gerät Sitzend': 'abduktoren_geraet',
    'Abduktion des Beins am Gerät Stehend': 'abduktoren_geraet_stehend',
    'Abduktion des Beins am Kabel': 'abduktoren_kabel',
    'Hüftheben': 'hueftstoss_koerpergewicht',
    'Hüftheben am Ball': 'hueftstoss_ball',
    'Hüftheben am Gerät': 'hueftstoss_geraet',
    'Hüftheben an Multipresse': 'hueftstoss_multipresse',
    'Hüftheben mit Kurzhanteln': 'hueftstoss_kurzhantel',
    'Beckenheben': 'beckenheben',
    'Beckenheben an der Bank': 'beckenheben_bank',
    'Beckenheben mit Kurzhantel': 'beckenheben_kurzhantel',
    'Beckenheben mit Langhantel': 'beckenheben_langhantel',
    'Beckenheben mit Langhantel an der Bank': 'beckenheben_langhantel_bank',
    'Hüftstrecken': 'hueftstrecken',
    'Hüftstrecken am Gerät': 'hueftstrecken_geraet',
    'Hüftstrecken am Kabel': 'hueftstrecken_kabel',
    'Hüftstrecken an der Bank': 'hueftstrecken_bank',
    'Hüftstrecken mit Gebeugtem Knie': 'hueftstrecken_gebeugt',
    'Reverse-Flutter-Kicks an der Bank': 'reverse_flutter_kicks',
    'Seitliche Ausfallschritte': 'seitliche_ausfallschritte',
    'Step-Ups': 'step_ups',
    'Ausfallschritte': 'ausfallschritt_koerpergewicht',
    'Ausfallschritte mit Kugelhanteln': 'ausfallschritt_kettlebell',
    'Ausfallschritte mit Langhantel': 'ausfallschritt_langhantel',
    'Kniebeugen mit Einer Kurzhantel': 'kniebeuge_eine_kurzhantel',
    'Goblet-Kniebeugen mit Kugelhantel': 'goblet_squat_kettlebell',
    'Kniebeugen': 'kniebeuge_koerpergewicht',
    'Kniebeugen an Multipresse': 'kniebeuge_multipresse',
    'Kniebeugen mit Kurzhanteln': 'kniebeuge_kurzhanteln',
    'Kniebeugen mit Kurzhanteln Vorn': 'frontkniebeuge_kurzhanteln',
    'Kniebeugen mit Kurzhanteln an der Bank': 'kniebeuge_kurzhanteln_bank',
    'Kniebeugen mit Langhantel Vorn': 'frontkniebeuge',
    'Kniebeugen mit Langhantel an der Bank': 'kniebeuge_bank',
    'Zercher-Kniebeugen am Kabel': 'zercher_kabel',
    'Zercher-Kniebeugen an Multipresse': 'zercher_multipresse',
    'Zercher-Kniebeugen mit Langhantel': 'zercher',
    'Pistolenkniebeugen': 'pistol_squat',
    'Pistolenkniebeugen mit Kugelhantel': 'pistol_squat_kettlebell',
    'Bulgarische Split-Kniebeugen': 'bulgarische_kniebeuge_koerpergewicht',
    'Bulgarische Split-Kniebeugen mit Gürtel am Gerät': 'bulgarische_kniebeuge_guertel',
    'Bulgarische Split-Kniebeugen mit Langhantel': 'bulgarische_kniebeuge_langhantel',
    'Bulgarische Zercher-Split-Kniebeugen mit Langhantel': 'bulgarische_zercher',
    'Hackenschmidt-Kniebeugen am Gerät': 'hackenschmidt',
    'Hackenschmidt-Kniebeugen mit Landmine': 'hackenschmidt_landmine',
    'Kniebeugen mit Gürtel am Gerät': 'kniebeuge_guertel',
    'Pendel-Kniebeugen am Gerät': 'pendel_kniebeuge',
    'Wandsitz': 'wandsitz',
    // Bauch, Unterarme, Arme, Rücken, Brust und Schultern aus der GymBook-Liste (14.12.2026, vierter Teil);
    // „Abwechselnde …“ wie beidarmig.
    'Rumpfdrehung am Kabel': 'rotation',
    'Beinheben im Hang': 'beinheben',
    'Crunches': 'crunch',
    'Dead Bugs': 'dead_bug',
    'Handgelenk-Curls mit Kurzhanteln': 'handgelenk_curl',
    'Curls mit Kurzhanteln': 'kurzhantel_curl',
    'Abwechselnde Curls mit Kurzhanteln': 'kurzhantel_curl',
    'Curls mit Langhantel': 'bizeps_curl',
    'Armstrecken mit Einer Kurzhantel Stehend': 'trizepsstrecken',
    'Bankdrücken am Gerät Sitzend': 'brustpresse',
    'Bankdrücken mit Kurzhanteln': 'kurzhantel_bankdruecken',
    'Schrägbankdrücken mit Kurzhanteln': 'kurzhantel_schraegbankdruecken',
    'Liegestützen': 'liegestuetze',
    'Flyings mit Kurzhanteln': 'fliegende',
    'Lat-Ziehen': 'latziehen',
    'Lat-Ziehen mit Gestreckten Armen': 'kabel_pullover',
    'Klimmzüge': 'klimmzug',
    'Einarmiges Rudern mit Kurzhantel': 'rudern_kurzhantel',
    'Rudern mit Langhantel': 'rudern_langhantel',
    'Kreuzheben mit Langhantel': 'kreuzheben',
    'Schwingen mit Kugelhantel': 'kettlebell_swing',
    'Seitliche Planks': 'seitstuetz',
    'Schulterheben mit Langhantel': 'shrugs',
    'Face-Pulls am Kabel': 'face_pull',
    'Hochziehen mit Langhantel': 'aufrechtes_rudern',
    'Rumpfdrehung am Gerät': 'rumpfdrehung_geraet',
    'Rumpfdrehung mit Landmine': 'rumpfdrehung_landmine',
    'Russische Drehungen': 'russische_drehungen',
    'Russische Drehungen mit Kugelhantel': 'russische_drehungen_kettlebell',
    'Russische Drehungen mit Kurzhantel': 'russische_drehungen_kurzhantel',
    'Rumpfdrehung mit Langhantel': 'rumpfdrehung_langhantel',
    'Rumpfdrehung am Kabel Sitzend': 'rumpfdrehung_kabel_sitzend',
    'Seitliches Oberkörperbeugen am Kabel': 'seitbeugen_kabel',
    'Seitliches Oberkörperbeugen mit Kurzhantel': 'seitbeugen_kurzhantel',
    'Pallof-Press am Kabel Liegend': 'pallof_liegend',
    'Pallof-Press am Kabel Kniend': 'pallof_kniend',
    'Bergsteiger': 'bergsteiger',
    'Rollen mit Ab-Roller': 'ab_roller',
    'Rollen mit Kurzhanteln': 'rollout_kurzhanteln',
    'Rollen mit Langhantel': 'rollout_langhantel',
    'Rollen mit SZ-Stange': 'rollout_sz',
    'Crunches mit Drehung': 'crunch_drehung',
    'Fahrrad-Crunches': 'fahrrad_crunch',
    'Sit-Ups': 'situp',
    'Sit-Ups auf Schrägbank': 'situp_schraegbank',
    'Sit-Ups mit Drehung': 'situp_drehung',
    'Sit-Ups mit Drehung auf Schrägbank': 'situp_drehung_schraegbank',
    'Flutter-Kicks': 'flutter_kicks',
    'Crunches am Kabel Sitzend': 'crunch_kabel_sitzend',
    'Beinheben': 'beinheben_liegend',
    'Beinheben auf Schrägbank': 'beinheben_schraegbank',
    'Crunches am Ball': 'crunch_ball',
    'Dead Bugs mit Ball': 'dead_bug_ball',
    'Handgelenk-Curls mit Langhantel': 'handgelenk_curl_langhantel',
    'Handgelenk-Curls am Kabel': 'handgelenk_curl_kabel',
    'Handgelenk-Curls mit Kugelhanteln': 'handgelenk_curl_kettlebell',
    'Handgelenk-Curls am Kabel mit Obergriff': 'handgelenkstrecken_kabel',
    'Handgelenk-Curls mit Kurzhanteln mit Obergriff': 'handgelenkstrecken_kurzhanteln',
    'Handgelenk-Curls mit Langhantel mit Obergriff': 'handgelenkstrecken_langhantel',
    'Curls mit Langhantel mit Obergriff': 'reverse_curl',
    'Preacher-Curls am Kabel mit Obergriff': 'reverse_preacher_kabel',
    'Preacher-Curls mit Kurzhanteln mit Obergriff': 'reverse_preacher_kurzhanteln',
    'Preacher-Curls mit Langhantel mit Obergriff': 'reverse_preacher_langhantel',
    'Preacher-Curls mit SZ-Stange mit Obergriff': 'reverse_preacher_sz',
    'Spider-Curls mit Kurzhanteln mit Obergriff': 'reverse_spider_kurzhanteln',
    "Farmer's Walk mit Hex-Stange": 'farmers_walk_hex',
    "Farmer's Walk mit Kugelhanteln": 'farmers_walk_kettlebell',
    "Farmer's Walk mit Kurzhanteln": 'farmers_walk_kurzhanteln',
    'Zottman-Curls': 'zottman_curl',
    'Zottman-Curls Sitzend': 'zottman_curl_sitzend',
    'Zottman-Preacher-Curls': 'zottman_preacher',
    'Einarmige Zottman-Preacher-Curls Stehend': 'zottman_preacher_einarmig',
    'Curls mit Kurzhanteln mit Drehung': 'curl_drehung',
    'Abwechselnde Curls mit Kurzhanteln mit Drehung': 'curl_drehung',
    'Curls mit Kurzhanteln mit Drehung auf Schrägbank': 'curl_drehung_schraegbank',
    'Abwechselnde Curls mit Kurzhanteln mit Drehung auf Schrägbank': 'curl_drehung_schraegbank',
    'Curls mit Kurzhanteln Sitzend': 'curl_sitzend',
    'Curls mit Kurzhanteln auf Schrägbank': 'curl_schraegbank',
    'Abwechselnde Curls mit Kurzhanteln auf Schrägbank': 'curl_schraegbank',
    'Curls in Hammerhaltung auf Schrägbank': 'hammer_curl_schraegbank',
    'Abwechselnde Curls in Hammerhaltung auf Schrägbank': 'hammer_curl_schraegbank',
    'Curls am Gerät': 'curl_geraet',
    'Abwechselnde Curls am Gerät': 'curl_geraet',
    'Curls am Hohen Kabel': 'curl_kabel_hoch',
    'Einarmige Curls am Hohen Kabel': 'curl_kabel_hoch_einarmig',
    'Einarmige Curls am Tiefen Kabel': 'curl_kabel_tief_einarmig',
    'Curls am Tiefen Kabel Mit Rücken Zum Rack': 'curl_kabel_ruecken',
    'Curls mit Langhantel mit Breitem Griff': 'curl_langhantel_breit',
    'Curls mit SZ-Stange mit Breitem Griff': 'curl_sz_breit',
    'Preacher-Curls am Gerät': 'preacher_geraet',
    'Preacher-Curls am Kabel': 'preacher_kabel',
    'Preacher-Curls in Hammerhaltung': 'preacher_hammer',
    'Abwechselnde Preacher-Curls in Hammerhaltung': 'preacher_hammer',
    'Preacher-Curls mit Kurzhanteln': 'preacher_kurzhanteln',
    'Abwechselnde Preacher-Curls mit Kurzhanteln': 'preacher_kurzhanteln',
    'Preacher-Curls mit Langhantel': 'preacher_langhantel',
    'Preacher-Curls mit SZ-Stange': 'preacher_sz',
    'Einarmige Preacher-Curls am Gerät': 'preacher_einarmig_geraet',
    'Einarmige Preacher-Curls mit Kurzhantel Stehend': 'preacher_einarmig_stehend',
    'Spider-Curls in Hammerhaltung': 'spider_hammer',
    'Spider-Curls mit Kurzhanteln': 'spider_kurzhanteln',
    'Spider-Curls mit Langhantel': 'spider_langhantel',
    'Spider-Curls mit SZ-Stange': 'spider_sz',
    'Konzentrations-Curls': 'konzentrations_curl',
    'Konzentrations-Curls am Kabel': 'konzentrations_curl_kabel',
    'Konzentrations-Curls mit Kugelhantel': 'konzentrations_curl_kettlebell',
    'Armstrecken am Gerät': 'trizeps_geraet',
    'Armstrecken am Hohen Kabel Sitzend': 'trizeps_kabel_hoch_sitzend',
    'Armstrecken am Hohen Kabel Stehend': 'trizeps_kabel_hoch',
    'Armstrecken am Hohen Kabel in Hammerhaltung Stehend': 'trizeps_kabel_hoch_hammer',
    'Armstrecken am Kabel in Hammerhaltung': 'trizeps_kabel_hammer',
    'Armstrecken am Tiefen Kabel Liegend': 'trizeps_kabel_tief_liegend',
    'Armstrecken am Tiefen Kabel Stehend': 'trizeps_kabel_tief',
    'Armstrecken am Tiefen Kabel in Hammerhaltung Liegend': 'trizeps_kabel_tief_hammer_liegend',
    'Armstrecken am Tiefen Kabel in Hammerhaltung Stehend': 'trizeps_kabel_tief_hammer',
    'Armstrecken am Tiefen Kabel in Hammerhaltung auf Schrägbank': 'trizeps_kabel_tief_hammer_schraegbank',
    'Armstrecken mit Einer Kurzhantel Sitzend': 'trizeps_kurzhantel_sitzend',
    'Armstrecken mit Kurzhanteln Liegend': 'trizeps_kurzhanteln_liegend',
    'Armstrecken mit Langhantel Liegend': 'trizeps_langhantel_liegend',
    'Armstrecken mit SZ-Stange Liegend': 'trizeps_sz_liegend',
    'Armstrecken mit SZ-Stange Sitzend': 'trizeps_sz_sitzend',
    'Armstrecken mit SZ-Stange auf Schrägbank': 'trizeps_sz_schraegbank',
    'Einarmige Trizeps-Kickbacks Gebeugt': 'kickback_gebeugt_einarmig',
    'Einarmige Trizeps-Kickbacks am Kabel Gebeugt': 'kickback_kabel_gebeugt_einarmig',
    'Einarmiges Armstrecken am Hohen Kabel Stehend': 'trizeps_kabel_hoch_einarmig',
    'Einarmiges Armstrecken am Kabel in Hammerhaltung': 'trizeps_kabel_hammer_einarmig',
    'Einarmiges Armstrecken mit Kurzhantel Sitzend': 'trizeps_kurzhantel_einarmig_sitzend',
    'Einarmiges Armstrecken mit Kurzhantel Stehend': 'trizeps_kurzhantel_einarmig',
    'Trizeps-Kickbacks': 'kickback',
    'Trizeps-Kickbacks am Kabel': 'kickback_kabel',
    'Trizeps-Kickbacks am Kabel Gebeugt': 'kickback_kabel_gebeugt',
    'Überkreuz-Armstrecken am Tiefen Kabel Stehend': 'trizeps_kabel_ueberkreuz',
    'Armstrecken am Kabel mit Untergriff': 'trizeps_untergriff',
    'Einarmiges Armstrecken am Kabel mit Untergriff': 'trizeps_untergriff_einarmig',
    'Dips an der Bank': 'dips_bank',
    'Dips am Ball': 'dips_ball',
    'Dips am Gerät': 'dips_geraet',
    'Bankdrücken mit Langhantel mit Engem Griff': 'bankdruecken_eng',
    'Bankdrücken mit Kurzhanteln mit Engem Griff': 'kurzhantel_bankdruecken_eng',
    'Schrägbankdrücken mit Kurzhanteln mit Engem Griff': 'kurzhantel_schraegbankdruecken_eng',
    'Liegestützen mit Engem Griff': 'liegestuetze_eng',
    'Schrägliegestützen mit Engem Griff': 'schraegliegestuetze_eng',
    'Liegestützen mit Drehung': 'liegestuetze_drehung',
    'Negativ-Liegestützen': 'negativ_liegestuetze',
    'Negativ-Liegestützen am Ball': 'negativ_liegestuetze_ball',
    'Schrägliegestützen': 'schraegliegestuetze',
    'Schrägliegestützen am Ball': 'schraegliegestuetze_ball',
    'Pull-Over mit Kurzhantel': 'pullover_kurzhantel',
    'Pull-Over mit Kurzhantel am Ball': 'pullover_kurzhantel_ball',
    'Pull-Over mit Langhantel': 'pullover_langhantel',
    'Negativ-Bankdrücken am Kabel': 'negativ_bankdruecken_kabel',
    'Negativ-Bankdrücken an Multipresse': 'negativ_bankdruecken_multipresse',
    'Negativ-Bankdrücken mit Kurzhanteln': 'negativ_bankdruecken_kurzhanteln',
    'Negativ-Bankdrücken mit Langhantel': 'negativ_bankdruecken',
    'Schrägbankdrücken an Multipresse': 'schraegbankdruecken_multipresse',
    'Schrägbankdrücken am Kabel': 'schraegbankdruecken_kabel',
    'Schrägbankdrücken am Gerät': 'schraegbankdruecken_geraet',
    'Bankdrücken am Gerät': 'bankdruecken_geraet',
    'Bankdrücken am Kabel Sitzend': 'bankdruecken_kabel_sitzend',
    'Bankdrücken am Kabel': 'bankdruecken_kabel',
    'Bankdrücken an Multipresse': 'bankdruecken_multipresse',
    'Bankdrücken mit Langhantel mit Breitem Griff': 'bankdruecken_breit',
    'Flyings am Tiefen Kabel': 'fliegende_kabel_tief',
    'Flyings mit Kurzhanteln auf Schrägbank': 'fliegende_schraegbank',
    'Negativ-Flyings mit Kurzhanteln': 'fliegende_negativ',
    'Flyings am Gerät': 'fliegende_geraet',
    'Flyings am Kabel': 'fliegende_kabel',
    'Flyings am Kabel auf Schrägbank': 'fliegende_kabel_schraegbank',
    'Einarmiges Lat-Ziehen mit Gestrecktem Arm': 'latziehen_gestreckt_einarmig',
    'Lat-Ziehen am Gerät mit Untergriff': 'latziehen_geraet_untergriff',
    'Lat-Ziehen mit Untergriff': 'latziehen_untergriff',
    'Supinierte Klimmzüge': 'klimmzug_untergriff',
    'Klimmzüge mit Engem Griff': 'klimmzug_eng',
    'Lat-Ziehen mit Engem Griff': 'latziehen_eng',
    'Lat-Ziehen am Gerät': 'latziehen_geraet',
    'Lat-Ziehen zum Nacken mit Breitem Griff': 'latziehen_nacken',
    'Pull-Over am Gerät': 'pullover_geraet',
    'Rudern mit Kurzhanteln mit Untergriff': 'rudern_kurzhanteln_untergriff',
    'Rudern mit Langhantel mit Untergriff': 'rudern_langhantel_untergriff',
    'Rudern mit Langhantel mit Untergriff auf Schrägbank': 'rudern_langhantel_untergriff_schraegbank',
    'Einarmiges Rudern am Kabel Sitzend': 'rudern_kabel_einarmig_sitzend',
    'Einarmiges Rudern am Kabel': 'rudern_kabel_einarmig',
    'Rudern am Gerät Sitzend': 'rudern_geraet',
    'Rudern am Gerät mit Breitem Griff Sitzend': 'rudern_geraet_breit',
    'Rudern am Kabel mit Breitem Griff Sitzend': 'rudern_kabel_breit',
    'Einarmiges Rudern mit Kugelhantel': 'rudern_kettlebell_einarmig',
    'Einarmiges Rudern mit Landmine': 'rudern_landmine_einarmig',
    'Rudern mit Landmine': 'rudern_landmine',
    'Einarmiges Liegestütz-Rudern mit Kurzhantel am Ball': 'liegestuetz_rudern_ball',
    'Liegestütz-Rudern mit Kugelhanteln': 'liegestuetz_rudern_kettlebell',
    'Liegestütz-Rudern mit Kurzhanteln': 'liegestuetz_rudern',
    'Rudern mit Langhantel Liegend': 'rudern_langhantel_liegend',
    'Rudern mit Langhantel auf Schrägbank': 'rudern_langhantel_schraegbank',
    'Rudern mit T-Stange': 'rudern_t_stange',
    'Rudern mit T-Stange Liegend': 'rudern_t_stange_liegend',
    'Rudern an Multipresse': 'rudern_multipresse',
    'Rudern mit Kurzhanteln': 'rudern_kurzhanteln',
    'Rudern mit Kurzhanteln auf Schrägbank': 'rudern_kurzhanteln_schraegbank',
    'Oberkörperheben am Gerät': 'rueckenstrecker_geraet',
    'Oberkörperheben am Ball': 'rueckenstrecker_ball',
    'Supermans': 'superman',
    'Zercher-Oberkörperheben mit Langhantel': 'zercher_rueckenstrecker',
    'Jefferson-Curls': 'jefferson_curl',
    'Jefferson-Curls mit Kurzhanteln': 'jefferson_curl_kurzhanteln',
    'Jefferson-Curls mit Langhantel': 'jefferson_curl_langhantel',
    'Kreuzheben mit Hex-Stange': 'kreuzheben_hex',
    'Kreuzheben an Multipresse': 'kreuzheben_multipresse',
    'Kreuzheben mit Kurzhanteln': 'kreuzheben_kurzhanteln',
    'Zercher-Kreuzheben mit Langhantel': 'zercher_kreuzheben',
    'Kreuzheben mit Langhantel mit Gestreckten Beinen': 'kreuzheben_gestreckt',
    'Kreuzheben mit Kurzhanteln mit Gestreckten Beinen': 'kreuzheben_gestreckt_kurzhanteln',
    'Sumo Kreuzheben mit Langhantel': 'sumo_kreuzheben',
    'Rumänisches Kreuzheben mit Kugelhanteln': 'rumaenisches_kreuzheben_kettlebell',
    'Rumänisches Kreuzheben mit Kurzhanteln': 'rumaenisches_kreuzheben_kurzhanteln',
    'Schwingen mit Kurzhantel': 'swing_kurzhantel',
    'Einarmiges Schwingen mit Kugelhantel': 'swing_kettlebell_einarmig',
    'Reissen mit Langhantel': 'reissen',
    'Einarmiges Reissen mit Kugelhantel': 'reissen_kettlebell_einarmig',
    'Einarmiges Reissen mit Kurzhantel': 'reissen_kurzhantel_einarmig',
    'Burpees': 'burpees',
    'Schulterheben am Gerät': 'shrugs_geraet',
    'Schulterheben an Multipresse': 'shrugs_multipresse',
    'Schulterheben mit Hex-Stange': 'shrugs_hex',
    'Schulterheben mit Kurzhanteln': 'shrugs_kurzhanteln',
    'Hochziehen mit SZ-Stange': 'aufrechtes_rudern_sz',
    'Hochziehen am Kabel': 'aufrechtes_rudern_kabel',
    'Hochziehen mit Kugelhantel': 'aufrechtes_rudern_kettlebell',
    'Hochziehen mit Kurzhanteln': 'aufrechtes_rudern_kurzhanteln',
    'Einarmiges Hochziehen mit Kurzhantel': 'aufrechtes_rudern_einarmig',
  };

  /// [mapping] ohne Rücksicht auf Groß- und Kleinschreibung („Sitzend“ in der Liste, „sitzend“ im Backup).
  static final Map<String, String> _mappingFolded = {
    for (final MapEntry(:key, :value) in mapping.entries) key.toLowerCase(): value,
  };

  /// Bibliotheks-ID zum GymBook-Namen oder `null`, wenn die Übung keine Entsprechung hat.
  static String? libraryID(String gymBookName) =>
      mapping[gymBookName] ?? _mappingFolded[gymBookName.trim().toLowerCase()];

  /// Stabile ID je Tag und Routine, damit ein zweiter Import nichts doppelt anlegt.
  static String workoutKey({required String day, required String? workout}) => 'gymbook:$day:${workout ?? ''}';

  /// [midnight]: Mitternacht eines Tages in der gewünschten Zeitzone (Standard: Zeitzone des Geräts).
  static GymBookResult sessions(
    List<GymBookLogRow> rows, {
    required List<ExerciseInfo> custom,
    DateTime Function(CalendarDay day)? midnight,
  }) {
    final midnightOf = midnight ?? (day) => DateTime(day.year, day.month, day.day);
    final known = [...custom];
    final newCustom = <ExerciseInfo>[];
    var ignored = 0;
    final groups = <String, List<GymBookLogRow>>{};
    for (final row in rows) {
      final unit = row.frequencyUnit ?? 'x';
      final value = row.frequency;
      if (row.skipped ||
          !(unit == 'x' || unit == 's') ||
          value == null ||
          value <= 0 ||
          CalendarDay.tryParse(row.day) == null) {
        ignored += 1;
        continue;
      }
      groups.putIfAbsent(workoutKey(day: row.day, workout: row.workout), () => []).add(row);
    }

    final sessions = <GymSession>[];
    for (final MapEntry(:key, value: group) in groups.entries) {
      final sorted = [...group]..sort((a, b) => a.secondsOfDay.compareTo(b.secondsOfDay));
      final first = sorted.first;
      final day = CalendarDay.tryParse(first.day);
      if (day == null) continue;
      final start0 = midnightOf(day);
      final exercises = <LoggedExercise>[];
      for (final row in sorted) {
        final info = exerciseInfo(row, custom: known, newCustom: newCustom);
        final set = LoggedSet(reps: (row.frequency ?? 0).round(), weightKg: math.max(row.quantity ?? 0, 0));
        final index = exercises.lastIndexWhere((exercise) => exercise.exerciseID == info.id);
        if (index >= 0) {
          exercises[index].sets.add(set);
        } else {
          exercises.add(
            LoggedExercise(
              exerciseID: info.id,
              name: info.name,
              group: info.group,
              sets: [set],
              restSeconds: info.compound ? 120 : 90,
            ),
          );
        }
      }
      Duration seconds(double value) => Duration(microseconds: (value * 1e6).round());
      sessions.add(
        GymSession(
          id: stableID(key),
          workoutKey: key,
          title: first.workout?.trim() ?? 'GymBook',
          start: start0.add(seconds(first.secondsOfDay)),
          end: start0.add(seconds(sorted.last.secondsOfDay + 60)),
          exercises: exercises,
        ),
      );
    }
    sessions.sort((a, b) => a.start.compareTo(b.start));
    return GymBookResult(sessions: sessions, newCustom: newCustom, ignoredRows: ignored);
  }

  /// Übung zur Zeile; neue eigene Übungen landen in [custom] und [newCustom].
  static ExerciseInfo exerciseInfo(
    GymBookLogRow row, {
    required List<ExerciseInfo> custom,
    required List<ExerciseInfo> newCustom,
  }) {
    if (libraryID(row.exercise) case final id?) {
      if (ExerciseLibrary.info(id) case final info?) return info;
    }
    final tracking = row.frequencyUnit == 's' ? ExerciseTracking.time : ExerciseTracking.weightReps;
    final made = ExerciseInfo.custom(
      name: row.exercise,
      group: group(region: row.region, muscles: row.muscles),
      equipment: equipment(row.equipment),
      tracking: tracking,
    );
    for (final item in custom) {
      if (item.id == made.id) return item;
    }
    custom.add(made);
    newCustom.add(made);
    return made;
  }

  static MuscleGroup group({required String? region, required String? muscles}) {
    final area = region ?? '';
    final parts = muscles ?? '';
    if (area.endsWith('arms')) {
      return parts.contains('armFlexors') && !parts.contains('armExtensors') ? MuscleGroup.biceps : MuscleGroup.triceps;
    }
    if (area.endsWith('chest')) return MuscleGroup.chest;
    if (area.endsWith('back')) return MuscleGroup.back;
    if (area.endsWith('shoulders')) return MuscleGroup.shoulders;
    if (area.endsWith('abdomen')) return MuscleGroup.core;
    if (area.endsWith('legs') || area.endsWith('buttocks')) return MuscleGroup.legs;
    return MuscleGroup.other;
  }

  static Equipment equipment(String? text) {
    final value = text ?? '';
    if (value.contains('cable')) return Equipment.cable;
    if (value.contains('Machine') || value.contains('smith')) return Equipment.machine;
    if (value.contains('barbell') || value.contains('ezBar')) return Equipment.barbell;
    if (value.contains('dumbbell')) return Equipment.dumbbell;
    if (value.contains('kettlebell')) return Equipment.kettlebell;
    return Equipment.bodyweight;
  }

  /// UUID aus dem Schlüssel (FNV-1a, 64 Bit mit Überlauf wie `&*` in Swift), damit dieselbe Einheit immer dieselbe
  /// ID bekommt – gleiche Werte wie die Swift-App.
  static String stableID(String key) {
    // Dart-Ganzzahlen auf iOS/Android sind 64 Bit und laufen wie `UInt64` mit `&*` über.
    var first = 0xcbf29ce484222325;
    var second = 0x84222325cbf29ce4;
    const prime = 0x00000100000001b3;
    for (final byte in utf8.encode(key)) {
      first = (first ^ byte) * prime;
      second = (second ^ byte) * prime + 1;
    }
    final bytes = List<int>.filled(16, 0);
    for (var index = 0; index < 8; index++) {
      bytes[index] = (first >>> (index * 8)) & 0xFF;
      bytes[index + 8] = (second >>> (index * 8)) & 0xFF;
    }
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    final hex = [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join().toUpperCase();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }
}
