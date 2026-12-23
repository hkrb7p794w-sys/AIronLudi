import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../gym/exercise_catalog.dart';
import '../gym/exercise_library.dart';
import '../gym/gym_session.dart';

/// FIT-Grundtypen (Nummer, Größe in Byte).
enum FitBaseType {
  enumeration(0x00, 1),
  uint8(0x02, 1),
  uint16(0x84, 2),
  uint32(0x86, 4),

  /// Vorzeichenbehaftet (Zweierkomplement), z. B. Koordinaten in Halbkreisen.
  sint32(0x85, 4),
  uint32z(0x8C, 4),

  /// Nullterminierter UTF-8-Text; die Größe steht am Feld ([FitField.text]).
  string(0x07, 1);

  const FitBaseType(this.rawValue, this.size);

  final int rawValue;
  final int size;
}

/// Ein Feld einer Datennachricht.
final class FitField {
  const FitField(this.number, this.type, this.value) : bytes = null;

  /// Textfeld mit fester Größe [size] (Byte inklusive Nullterminator); längere Texte werden an einer
  /// Zeichengrenze gekürzt.
  FitField.text(this.number, String text, {int size = 64})
    : type = FitBaseType.string,
      value = 0,
      bytes = _textBytes(text, size);

  final int number;
  final FitBaseType type;

  /// Wert als 32-Bit-Zahl (negative Werte im Zweierkomplement, nur bei [FitBaseType.sint32]).
  final int value;

  /// Rohbytes bei Textfeldern.
  final List<int>? bytes;

  int get size => bytes?.length ?? type.size;

  static List<int> _textBytes(String text, int size) {
    final result = <int>[];
    for (final rune in text.runes) {
      final encoded = utf8.encode(String.fromCharCode(rune));
      if (result.length + encoded.length > size - 1) break;
      result.addAll(encoded);
    }
    return [...result, ...List.filled(size - result.length, 0)];
  }
}

/// Schreibt FIT-Dateien (Protokoll 2.0, Little Endian) – hier für Krafttrainings, die zurück nach Garmin Connect
/// gehen. Feldnummern und Typen laut FIT-SDK-Profil 21.x (`@garmin/fitsdk`, Datei `profile.js`).
final class FitEncoder {
  /// Sekunden zwischen 1970-01-01 und dem FIT-Bezugszeitpunkt 1989-12-31 00:00:00 UTC.
  static const epochOffset = 631065600;

  static int timestamp(DateTime date) =>
      math.max(0.0, date.millisecondsSinceEpoch / 1000 - epochOffset).round() & 0xFFFFFFFF;

  /// Zeitpunkt zu einem FIT-Zeitstempel (UTC).
  static DateTime date(double timestamp) =>
      DateTime.fromMillisecondsSinceEpoch(((timestamp + epochOffset) * 1000).round(), isUtc: true);

  final List<int> _body = [];

  /// Definitionen je lokaler Nummer (globale Nummer und Feldaufbau), damit gleiche Nachrichten sie wiederverwenden.
  final Map<int, ({int global, String layout})> _definitions = {};

  /// Fügt eine Datennachricht hinzu; die Definition wird bei Bedarf vorher geschrieben.
  void add({required int global, required List<FitField> fields}) {
    final layout = fields.map((field) => '${field.number}:${field.type.rawValue}:${field.size}').join(',');
    int? local;
    for (final MapEntry(:key, :value) in _definitions.entries) {
      if (value.global == global && value.layout == layout) {
        local = key;
        break;
      }
    }
    if (local == null) {
      local = _definitions.length % 16;
      _definitions[local] = (global: global, layout: layout);
      _body
        ..add(0x40 | local)
        ..addAll([0, 0]) // reserviert, Little Endian
        ..addAll([global & 0xFF, (global >> 8) & 0xFF])
        ..add(fields.length);
      for (final field in fields) {
        _body.addAll([field.number, field.size, field.type.rawValue]);
      }
    }
    _body.add(local);
    for (final field in fields) {
      if (field.bytes case final bytes?) {
        _body.addAll(bytes);
        continue;
      }
      for (var index = 0; index < field.type.size; index++) {
        _body.add((field.value >> (8 * index)) & 0xFF);
      }
    }
  }

  /// Fertige Datei mit Kopf und Prüfsummen.
  Uint8List data() {
    final size = _body.length;
    final header = <int>[
      14,
      0x20,
      2132 & 0xFF, 2132 >> 8, // Profilversion 21.32
      size & 0xFF, (size >> 8) & 0xFF, (size >> 16) & 0xFF, (size >> 24) & 0xFF,
      ...ascii.encode('.FIT'),
    ];
    final headerCRC = crc(header);
    header.addAll([headerCRC & 0xFF, headerCRC >> 8]);
    final fileCRC = crc(_body);
    return Uint8List.fromList([...header, ..._body, fileCRC & 0xFF, fileCRC >> 8]);
  }

  /// CRC-16 des FIT-Protokolls.
  static int crc(List<int> bytes) {
    const table = [
      0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401, //
      0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400,
    ];
    var crc = 0;
    for (final byte in bytes) {
      var tmp = table[crc & 0xF];
      crc = (crc >> 4) & 0x0FFF;
      crc = crc ^ tmp ^ table[byte & 0xF];
      tmp = table[crc & 0xF];
      crc = (crc >> 4) & 0x0FFF;
      crc = crc ^ tmp ^ table[(byte >> 4) & 0xF];
    }
    return crc;
  }
}

/// Krafttraining als FIT-Aktivität für Garmin Connect: je Satz Übung (Kategorie und Unterart aus dem FIT-Profil),
/// Wiederholungen und Gewicht, dazwischen Pausen. Garmin zeigt die Einheit danach wie eine Uhr-Aufzeichnung.
abstract final class StrengthFitExport {
  static Uint8List fit(GymSession session, {DateTime? end}) {
    final start = session.start;
    final candidate = end ?? session.end ?? start.add(const Duration(hours: 1));
    final minimum = start.add(const Duration(minutes: 1));
    final finish = candidate.isAfter(minimum) ? candidate : minimum;
    final sets = [
      for (final exercise in session.exercises)
        for (final set in exercise.doneSets) (exercise, set),
    ];
    final encoder = FitEncoder();
    final startStamp = FitEncoder.timestamp(start);
    final endStamp = FitEncoder.timestamp(finish);
    final total = (endStamp - startStamp).toDouble();
    int u32(double value) => value.toInt() & 0xFFFFFFFF;

    encoder
      ..add(
        global: 0,
        fields: [
          const FitField(0, FitBaseType.enumeration, 4), // Typ: Aktivität
          const FitField(1, FitBaseType.uint16, 255), // Hersteller: development
          const FitField(2, FitBaseType.uint16, 1),
          const FitField(3, FitBaseType.uint32z, 20261027),
          FitField(4, FitBaseType.uint32, startStamp),
        ],
      )
      ..add(
        global: 21,
        fields: [
          FitField(253, FitBaseType.uint32, startStamp),
          const FitField(0, FitBaseType.enumeration, 0),
          const FitField(1, FitBaseType.enumeration, 0),
        ],
      );

    bool isTime(LoggedExercise exercise) =>
        ExerciseLibrary.info(exercise.exerciseID)?.tracking == ExerciseTracking.time;
    // Dauer je Satz: gezeitete Sätze mit ihrer Zeit, sonst 3 s je Wiederholung (mind. 20 s); der Rest sind Pausen.
    final active = [
      for (final (exercise, set) in sets) isTime(exercise) ? set.reps.toDouble() : math.max(set.reps * 3.0, 20.0),
    ];
    final pause = sets.isEmpty
        ? 0.0
        : math.max(0.0, (total - active.fold(0.0, (sum, value) => sum + value)) / sets.length);
    var clock = startStamp.toDouble();
    var index = 0;
    for (var offset = 0; offset < sets.length; offset++) {
      final (exercise, set) = sets[offset];
      final mapping = GarminExerciseMapping.code(exercise.exerciseID, name: exercise.name, group: exercise.group);
      final duration = active[offset];
      encoder.add(
        global: 225,
        fields: [
          FitField(254, FitBaseType.uint32, u32(clock + duration)),
          FitField(0, FitBaseType.uint32, u32(duration * 1000)),
          const FitField(5, FitBaseType.uint8, 1), // aktiver Satz
          FitField(6, FitBaseType.uint32, u32(clock)),
          FitField(7, FitBaseType.uint16, mapping.category),
          FitField(8, FitBaseType.uint16, mapping.subtype ?? 0xFFFF),
          FitField(10, FitBaseType.uint16, index),
          if (!isTime(exercise)) FitField(3, FitBaseType.uint16, math.max(set.reps, 0)),
          if (set.weightKg > 0) FitField(4, FitBaseType.uint16, (set.weightKg * 16).round()),
        ],
      );
      clock += duration;
      index += 1;
      if (offset < sets.length - 1 && pause > 0) {
        encoder.add(
          global: 225,
          fields: [
            FitField(254, FitBaseType.uint32, u32(clock + pause)),
            FitField(0, FitBaseType.uint32, u32(pause * 1000)),
            const FitField(5, FitBaseType.uint8, 0), // Pause
            FitField(6, FitBaseType.uint32, u32(clock)),
            const FitField(7, FitBaseType.uint16, 0xFFFF),
            const FitField(8, FitBaseType.uint16, 0xFFFF),
            FitField(10, FitBaseType.uint16, index),
          ],
        );
        clock += pause;
        index += 1;
      }
    }

    final elapsed = u32(total * 1000);
    final zoneOffset = finish.toLocal().timeZoneOffset.inSeconds;
    encoder
      ..add(
        global: 21,
        fields: [
          FitField(253, FitBaseType.uint32, endStamp),
          const FitField(0, FitBaseType.enumeration, 0),
          const FitField(1, FitBaseType.enumeration, 4),
        ],
      )
      ..add(
        global: 19,
        fields: [
          FitField(253, FitBaseType.uint32, endStamp),
          const FitField(0, FitBaseType.enumeration, 9),
          const FitField(1, FitBaseType.enumeration, 1),
          FitField(2, FitBaseType.uint32, startStamp),
          FitField(7, FitBaseType.uint32, elapsed),
          FitField(8, FitBaseType.uint32, elapsed),
        ],
      )
      ..add(
        global: 18,
        fields: [
          FitField(253, FitBaseType.uint32, endStamp),
          const FitField(0, FitBaseType.enumeration, 8),
          const FitField(1, FitBaseType.enumeration, 1),
          FitField(2, FitBaseType.uint32, startStamp),
          const FitField(5, FitBaseType.enumeration, 10),
          const FitField(6, FitBaseType.enumeration, 20),
          FitField(7, FitBaseType.uint32, elapsed),
          FitField(8, FitBaseType.uint32, elapsed),
          const FitField(25, FitBaseType.uint16, 0),
          const FitField(26, FitBaseType.uint16, 1),
        ],
      )
      ..add(
        global: 34,
        fields: [
          FitField(253, FitBaseType.uint32, endStamp),
          FitField(0, FitBaseType.uint32, elapsed),
          const FitField(1, FitBaseType.uint16, 1),
          const FitField(2, FitBaseType.enumeration, 0),
          const FitField(3, FitBaseType.enumeration, 26),
          const FitField(4, FitBaseType.enumeration, 1),
          FitField(5, FitBaseType.uint32, (endStamp + zoneOffset) & 0xFFFFFFFF),
        ],
      );
    return encoder.data();
  }
}

/// Kategorie und Unterart im Übungskatalog von Garmin.
final class GarminExerciseCode {
  const GarminExerciseCode(this.category, this.subtype);

  final int category;
  final int? subtype;

  @override
  bool operator ==(Object other) =>
      other is GarminExerciseCode && other.category == category && other.subtype == subtype;

  @override
  int get hashCode => Object.hash(category, subtype);

  @override
  String toString() => 'GarminExerciseCode($category, $subtype)';
}

/// Zuordnung der Übungen zu Garmins Übungskatalog (FIT `exercise_category` und `*_exercise_name`).
abstract final class GarminExerciseMapping {
  // Kategorien laut FIT-Profil.
  static const benchPress = 0, calfRaise = 1, cardio = 2, carry = 3, chop = 4, core = 5, crunch = 6, curl = 7;
  static const deadlift = 8, flye = 9, hipRaise = 10, hipStability = 11, hipSwing = 12;
  static const hyperextension = 13, lateralRaise = 14, legCurl = 15, legRaise = 16;
  static const lunge = 17, olympicLift = 18, plank = 19, plyo = 20, pullUp = 21, pushUp = 22, row = 23;
  static const shoulderPress = 24, shoulderStability = 25, shrug = 26, sitUp = 27, squat = 28, totalBody = 29;
  static const tricepsExtension = 30;
  static const banded = 37;
  static const unknown = 65534;

  // dart format off
  static const Map<String, GarminExerciseCode> table = {
    'bankdruecken': GarminExerciseCode(benchPress, 1),
    'kurzhantel_bankdruecken': GarminExerciseCode(benchPress, 6),
    'schraegbankdruecken': GarminExerciseCode(benchPress, 8),
    'kurzhantel_schraegbankdruecken': GarminExerciseCode(benchPress, 9),
    'brustpresse': GarminExerciseCode(banded, 5),
    'fliegende': GarminExerciseCode(flye, 2),
    'fliegende_kabel_hoch': GarminExerciseCode(flye, 0),
    'liegestuetze': GarminExerciseCode(pushUp, 77),
    'klimmzug': GarminExerciseCode(pullUp, 38),
    'latziehen': GarminExerciseCode(pullUp, 25),
    'latziehen_einarmig': GarminExerciseCode(pullUp, 13),
    'kabel_pullover': GarminExerciseCode(pullUp, 19),
    'rudern_langhantel': GarminExerciseCode(row, 46),
    'rudern_kurzhantel': GarminExerciseCode(row, 2),
    'rudern_kabel': GarminExerciseCode(row, 18),
    'rudern_koerpergewicht': GarminExerciseCode(row, 35),
    'face_pull': GarminExerciseCode(row, 5),
    'rueckenstrecker': GarminExerciseCode(hyperextension, null),
    'schulterdruecken': GarminExerciseCode(shoulderPress, 14),
    'kurzhantel_schulterdruecken': GarminExerciseCode(shoulderPress, 17),
    'seitheben': GarminExerciseCode(lateralRaise, 34),
    'seitheben_kabel': GarminExerciseCode(lateralRaise, 14),
    'frontheben': GarminExerciseCode(lateralRaise, 10),
    'reverse_fly': GarminExerciseCode(flye, 11),
    'reverse_fly_kabel': GarminExerciseCode(flye, 6),
    'aufrechtes_rudern': GarminExerciseCode(shrug, 24),
    'shrugs': GarminExerciseCode(shrug, 1),
    'bizeps_curl': GarminExerciseCode(curl, 3),
    'kurzhantel_curl': GarminExerciseCode(curl, null),
    'hammer_curl': GarminExerciseCode(curl, 16),
    'hammer_curl_kabel': GarminExerciseCode(curl, 9),
    'kabel_curl_liegend': GarminExerciseCode(curl, 8),
    'trizeps_pushdown': GarminExerciseCode(tricepsExtension, 39),
    'trizepsstrecken': GarminExerciseCode(tricepsExtension, 15),
    'trizeps_kabel_schraegbank': GarminExerciseCode(tricepsExtension, 5),
    'dips': GarminExerciseCode(tricepsExtension, 2),
    'dips_barren': GarminExerciseCode(tricepsExtension, 40),
    'kniebeuge': GarminExerciseCode(squat, 6),
    'goblet_squat': GarminExerciseCode(squat, 37),
    'beinpresse': GarminExerciseCode(squat, 0),
    'ausfallschritt': GarminExerciseCode(lunge, 21),
    'bulgarische_kniebeuge': GarminExerciseCode(lunge, null),
    'rumaenisches_kreuzheben': GarminExerciseCode(deadlift, 23),
    'kreuzheben': GarminExerciseCode(deadlift, 0),
    'hueftstoss': GarminExerciseCode(hipRaise, null),
    'kettlebell_swing': GarminExerciseCode(hipRaise, 23),
    'beinstrecken': GarminExerciseCode(banded, 29),
    'beinbeugen': GarminExerciseCode(legCurl, 0),
    'wadenheben': GarminExerciseCode(calfRaise, 18),
    'plank': GarminExerciseCode(plank, 43),
    'seitstuetz': GarminExerciseCode(plank, 66),
    'dead_bug': GarminExerciseCode(hipStability, 1),
    'crunch': GarminExerciseCode(crunch, 83),
    'crunch_geraet': GarminExerciseCode(crunch, 79),
    'crunch_kabel': GarminExerciseCode(crunch, 1),
    'beinheben': GarminExerciseCode(legRaise, 1),
    'pallof': GarminExerciseCode(core, null),
    'rotation': GarminExerciseCode(core, 46),
    'frontheben_kabel': GarminExerciseCode(lateralRaise, 5),
    'frontheben_kabel_einarmig': GarminExerciseCode(lateralRaise, 5),
    'frontheben_kabel_einarmig_hammer': GarminExerciseCode(lateralRaise, 5),
    'frontheben_eine_kurzhantel': GarminExerciseCode(lateralRaise, 10),
    'frontheben_sitzend': GarminExerciseCode(lateralRaise, 10),
    'frontheben_hammer': GarminExerciseCode(lateralRaise, 10),
    'frontheben_einarmig_hammer': GarminExerciseCode(lateralRaise, 10),
    'frontheben_langhantel': GarminExerciseCode(lateralRaise, 10),
    'frontheben_langhantel_sitzend': GarminExerciseCode(lateralRaise, 10),
    'innenrotation_kabel': GarminExerciseCode(shoulderStability, 33),
    'aussenrotation_kabel': GarminExerciseCode(shoulderStability, 4),
    'arnold_press': GarminExerciseCode(shoulderPress, 1),
    'arnold_press_stehend': GarminExerciseCode(shoulderPress, 1),
    'arnold_press_einarmig': GarminExerciseCode(shoulderPress, 1),
    'schulterdruecken_einarmig': GarminExerciseCode(shoulderPress, 18),
    'schulterdruecken_einarmig_stehend': GarminExerciseCode(shoulderPress, 18),
    'schulterdruecken_kettlebell_einarmig': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_landmine_einarmig_kniend': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_landmine_einarmig': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_landmine_kniend': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_landmine': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_geraet': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_multipresse': GarminExerciseCode(shoulderPress, 20),
    'schulterdruecken_multipresse_stehend': GarminExerciseCode(shoulderPress, 20),
    'nackendruecken_multipresse': GarminExerciseCode(shoulderPress, 20),
    'nackendruecken_multipresse_stehend': GarminExerciseCode(shoulderPress, 20),
    'schulterdruecken_sitzend': GarminExerciseCode(shoulderPress, 16),
    'nackendruecken': GarminExerciseCode(shoulderPress, 16),
    'seitheben_sitzend': GarminExerciseCode(lateralRaise, 24),
    'seitheben_kettlebell': GarminExerciseCode(lateralRaise, null),
    'seitheben_landmine': GarminExerciseCode(lateralRaise, null),
    'reverse_fly_kabel_gebeugt': GarminExerciseCode(lateralRaise, 3),
    'reverse_fly_liegend': GarminExerciseCode(flye, 10),
    'reverse_fly_geraet': GarminExerciseCode(flye, null),
    'beinstrecken_einbeinig': GarminExerciseCode(banded, 29),
    'beinstrecken_kabel_einbeinig': GarminExerciseCode(banded, 29),
    'beinpresse_45': GarminExerciseCode(squat, 0),
    'beinpresse_45_einbeinig': GarminExerciseCode(squat, 0),
    'beinpresse_einbeinig': GarminExerciseCode(squat, 0),
    'sissy_squat': GarminExerciseCode(squat, null),
    'sissy_squat_kniend': GarminExerciseCode(squat, null),
    'sissy_squat_scheibe': GarminExerciseCode(squat, null),
    'kniebeuge_breit': GarminExerciseCode(squat, 84),
    'belt_squat': GarminExerciseCode(squat, 69),
    'halbe_burpees': GarminExerciseCode(totalBody, 7),
    'sternspruenge': GarminExerciseCode(plyo, 36),
    'adduktoren_geraet': GarminExerciseCode(hipStability, null),
    'adduktoren_kabel': GarminExerciseCode(hipStability, 26),
    'good_morning_multipresse': GarminExerciseCode(legCurl, 2),
    'good_morning': GarminExerciseCode(legCurl, 2),
    'good_morning_sitzend': GarminExerciseCode(legCurl, 3),
    'beinbeugen_liegend': GarminExerciseCode(legCurl, 0),
    'beinbeugen_stehend': GarminExerciseCode(legCurl, 0),
    'beinbeugen_kabel': GarminExerciseCode(legCurl, 0),
    'beinbeugen_liegend_einbeinig': GarminExerciseCode(legCurl, 0),
    'beinbeugen_einbeinig': GarminExerciseCode(legCurl, 0),
    'nordic_curl': GarminExerciseCode(legCurl, null),
    'wadenheben_einbeinig': GarminExerciseCode(calfRaise, 15),
    'wadenheben_multipresse_einbeinig': GarminExerciseCode(calfRaise, 15),
    'wadenheben_kurzhantel_einbeinig': GarminExerciseCode(calfRaise, 16),
    'wadenheben_koerpergewicht': GarminExerciseCode(calfRaise, 18),
    'wadenheben_gebeugt': GarminExerciseCode(calfRaise, 5),
    'wadenheben_sitzend': GarminExerciseCode(calfRaise, 7),
    'wadenheben_multipresse': GarminExerciseCode(calfRaise, 19),
    'wadenheben_kurzhantel_sitzend': GarminExerciseCode(calfRaise, 7),
    'wadenheben_langhantel_sitzend': GarminExerciseCode(calfRaise, 7),
    'wadenheben_langhantel': GarminExerciseCode(calfRaise, 17),
    'wadenpresse': GarminExerciseCode(calfRaise, null),
    'abduktoren_liegend': GarminExerciseCode(hipStability, 21),
    'abduktoren_geraet': GarminExerciseCode(hipStability, null),
    'abduktoren_geraet_stehend': GarminExerciseCode(hipStability, null),
    'abduktoren_kabel': GarminExerciseCode(hipStability, 27),
    'hueftstoss_koerpergewicht': GarminExerciseCode(hipRaise, null),
    'hueftstoss_ball': GarminExerciseCode(hipRaise, 17),
    'hueftstoss_geraet': GarminExerciseCode(hipRaise, null),
    'hueftstoss_multipresse': GarminExerciseCode(hipRaise, null),
    'hueftstoss_kurzhantel': GarminExerciseCode(hipRaise, null),
    'beckenheben': GarminExerciseCode(hipRaise, 11),
    'beckenheben_bank': GarminExerciseCode(hipRaise, 11),
    'beckenheben_kurzhantel': GarminExerciseCode(hipRaise, 12),
    'beckenheben_langhantel': GarminExerciseCode(hipRaise, 0),
    'beckenheben_langhantel_bank': GarminExerciseCode(hipRaise, 12),
    'hueftstrecken': GarminExerciseCode(hipStability, 19),
    'hueftstrecken_geraet': GarminExerciseCode(hipStability, null),
    'hueftstrecken_kabel': GarminExerciseCode(hipStability, 31),
    'hueftstrecken_bank': GarminExerciseCode(hipStability, 19),
    'hueftstrecken_gebeugt': GarminExerciseCode(hipStability, 17),
    'reverse_flutter_kicks': GarminExerciseCode(hipRaise, 28),
    'seitliche_ausfallschritte': GarminExerciseCode(lunge, 61),
    'step_ups': GarminExerciseCode(squat, 66),
    'ausfallschritt_koerpergewicht': GarminExerciseCode(lunge, 32),
    'ausfallschritt_kettlebell': GarminExerciseCode(lunge, 33),
    'ausfallschritt_langhantel': GarminExerciseCode(lunge, 10),
    'kniebeuge_eine_kurzhantel': GarminExerciseCode(squat, 62),
    'goblet_squat_kettlebell': GarminExerciseCode(squat, 37),
    'kniebeuge_koerpergewicht': GarminExerciseCode(squat, 100),
    'kniebeuge_multipresse': GarminExerciseCode(squat, null),
    'kniebeuge_kurzhanteln': GarminExerciseCode(squat, 29),
    'frontkniebeuge_kurzhanteln': GarminExerciseCode(squat, 27),
    'kniebeuge_kurzhanteln_bank': GarminExerciseCode(squat, 29),
    'frontkniebeuge': GarminExerciseCode(squat, 8),
    'kniebeuge_bank': GarminExerciseCode(squat, 7),
    'zercher_kabel': GarminExerciseCode(squat, 86),
    'zercher_multipresse': GarminExerciseCode(squat, 86),
    'zercher': GarminExerciseCode(squat, 86),
    'pistol_squat': GarminExerciseCode(squat, 47),
    'pistol_squat_kettlebell': GarminExerciseCode(squat, 48),
    'bulgarische_kniebeuge_koerpergewicht': GarminExerciseCode(lunge, null),
    'bulgarische_kniebeuge_guertel': GarminExerciseCode(lunge, null),
    'bulgarische_kniebeuge_langhantel': GarminExerciseCode(lunge, 7),
    'bulgarische_zercher': GarminExerciseCode(lunge, 7),
    'hackenschmidt': GarminExerciseCode(squat, null),
    'hackenschmidt_landmine': GarminExerciseCode(squat, null),
    'kniebeuge_guertel': GarminExerciseCode(squat, null),
    'pendel_kniebeuge': GarminExerciseCode(squat, null),
    'wandsitz': GarminExerciseCode(squat, 20),
    'rumpfdrehung_geraet': GarminExerciseCode(core, null),
    'rumpfdrehung_landmine': GarminExerciseCode(core, null),
    'russische_drehungen': GarminExerciseCode(core, 46),
    'russische_drehungen_kettlebell': GarminExerciseCode(core, 46),
    'russische_drehungen_kurzhantel': GarminExerciseCode(core, 46),
    'rumpfdrehung_langhantel': GarminExerciseCode(core, 5),
    'rumpfdrehung_kabel_sitzend': GarminExerciseCode(core, null),
    'seitbeugen_kabel': GarminExerciseCode(core, 7),
    'seitbeugen_kurzhantel': GarminExerciseCode(core, 9),
    'pallof_liegend': GarminExerciseCode(core, 6),
    'pallof_kniend': GarminExerciseCode(core, 6),
    'bergsteiger': GarminExerciseCode(plank, 34),
    'ab_roller': GarminExerciseCode(core, 18),
    'rollout_kurzhanteln': GarminExerciseCode(core, null),
    'rollout_langhantel': GarminExerciseCode(core, 3),
    'rollout_sz': GarminExerciseCode(core, 3),
    'crunch_drehung': GarminExerciseCode(crunch, 11),
    'fahrrad_crunch': GarminExerciseCode(crunch, 0),
    'situp': GarminExerciseCode(sitUp, 37),
    'situp_schraegbank': GarminExerciseCode(sitUp, 37),
    'situp_drehung': GarminExerciseCode(sitUp, 0),
    'situp_drehung_schraegbank': GarminExerciseCode(sitUp, 0),
    'flutter_kicks': GarminExerciseCode(crunch, 13),
    'crunch_kabel_sitzend': GarminExerciseCode(crunch, 1),
    'beinheben_liegend': GarminExerciseCode(legRaise, 8),
    'beinheben_schraegbank': GarminExerciseCode(legRaise, null),
    'crunch_ball': GarminExerciseCode(crunch, 68),
    'dead_bug_ball': GarminExerciseCode(hipStability, 1),
    'handgelenk_curl_langhantel': GarminExerciseCode(curl, 5),
    'handgelenk_curl_kabel': GarminExerciseCode(curl, null),
    'handgelenk_curl_kettlebell': GarminExerciseCode(curl, null),
    'handgelenkstrecken_kabel': GarminExerciseCode(curl, 30),
    'handgelenkstrecken_kurzhanteln': GarminExerciseCode(curl, 17),
    'handgelenkstrecken_langhantel': GarminExerciseCode(curl, 4),
    'reverse_curl': GarminExerciseCode(curl, 31),
    'reverse_preacher_kabel': GarminExerciseCode(curl, null),
    'reverse_preacher_kurzhanteln': GarminExerciseCode(curl, null),
    'reverse_preacher_langhantel': GarminExerciseCode(curl, null),
    'reverse_preacher_sz': GarminExerciseCode(curl, null),
    'reverse_spider_kurzhanteln': GarminExerciseCode(curl, null),
    'farmers_walk_hex': GarminExerciseCode(carry, 1),
    'farmers_walk_kettlebell': GarminExerciseCode(carry, 1),
    'farmers_walk_kurzhanteln': GarminExerciseCode(carry, 1),
    'zottman_curl': GarminExerciseCode(curl, 45),
    'zottman_curl_sitzend': GarminExerciseCode(curl, 45),
    'zottman_preacher': GarminExerciseCode(curl, null),
    'zottman_preacher_einarmig': GarminExerciseCode(curl, null),
    'curl_drehung': GarminExerciseCode(curl, 42),
    'curl_drehung_schraegbank': GarminExerciseCode(curl, 22),
    'curl_sitzend': GarminExerciseCode(curl, 33),
    'curl_schraegbank': GarminExerciseCode(curl, 22),
    'hammer_curl_schraegbank': GarminExerciseCode(curl, null),
    'curl_geraet': GarminExerciseCode(curl, null),
    'curl_kabel_hoch': GarminExerciseCode(curl, null),
    'curl_kabel_hoch_einarmig': GarminExerciseCode(curl, null),
    'curl_kabel_tief_einarmig': GarminExerciseCode(curl, 8),
    'curl_kabel_ruecken': GarminExerciseCode(curl, 7),
    'curl_langhantel_breit': GarminExerciseCode(curl, 3),
    'curl_sz_breit': GarminExerciseCode(curl, 43),
    'preacher_geraet': GarminExerciseCode(curl, null),
    'preacher_kabel': GarminExerciseCode(curl, 28),
    'preacher_hammer': GarminExerciseCode(curl, null),
    'preacher_kurzhanteln': GarminExerciseCode(curl, null),
    'preacher_langhantel': GarminExerciseCode(curl, null),
    'preacher_sz': GarminExerciseCode(curl, 19),
    'preacher_einarmig_geraet': GarminExerciseCode(curl, 26),
    'preacher_einarmig_stehend': GarminExerciseCode(curl, 26),
    'spider_hammer': GarminExerciseCode(curl, null),
    'spider_kurzhanteln': GarminExerciseCode(curl, null),
    'spider_langhantel': GarminExerciseCode(curl, null),
    'spider_sz': GarminExerciseCode(curl, null),
    'konzentrations_curl': GarminExerciseCode(curl, 44),
    'konzentrations_curl_kabel': GarminExerciseCode(curl, 44),
    'konzentrations_curl_kettlebell': GarminExerciseCode(curl, 44),
    'trizeps_geraet': GarminExerciseCode(tricepsExtension, null),
    'trizeps_kabel_hoch_sitzend': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kabel_hoch': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kabel_hoch_hammer': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kabel_hammer': GarminExerciseCode(tricepsExtension, 19),
    'trizeps_kabel_tief_liegend': GarminExerciseCode(tricepsExtension, 4),
    'trizeps_kabel_tief': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kabel_tief_hammer_liegend': GarminExerciseCode(tricepsExtension, 4),
    'trizeps_kabel_tief_hammer': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kabel_tief_hammer_schraegbank': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kurzhantel_sitzend': GarminExerciseCode(tricepsExtension, 25),
    'trizeps_kurzhanteln_liegend': GarminExerciseCode(tricepsExtension, 7),
    'trizeps_langhantel_liegend': GarminExerciseCode(tricepsExtension, null),
    'trizeps_sz_liegend': GarminExerciseCode(tricepsExtension, 13),
    'trizeps_sz_sitzend': GarminExerciseCode(tricepsExtension, 22),
    'trizeps_sz_schraegbank': GarminExerciseCode(tricepsExtension, 11),
    'kickback_gebeugt_einarmig': GarminExerciseCode(tricepsExtension, 6),
    'kickback_kabel_gebeugt_einarmig': GarminExerciseCode(tricepsExtension, 3),
    'trizeps_kabel_hoch_einarmig': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_kabel_hammer_einarmig': GarminExerciseCode(tricepsExtension, 39),
    'trizeps_kurzhantel_einarmig_sitzend': GarminExerciseCode(tricepsExtension, 23),
    'trizeps_kurzhantel_einarmig': GarminExerciseCode(tricepsExtension, 24),
    'kickback': GarminExerciseCode(tricepsExtension, 6),
    'kickback_kabel': GarminExerciseCode(tricepsExtension, 3),
    'kickback_kabel_gebeugt': GarminExerciseCode(tricepsExtension, 3),
    'trizeps_kabel_ueberkreuz': GarminExerciseCode(tricepsExtension, 5),
    'trizeps_untergriff': GarminExerciseCode(tricepsExtension, 18),
    'trizeps_untergriff_einarmig': GarminExerciseCode(tricepsExtension, 18),
    'dips_bank': GarminExerciseCode(tricepsExtension, 0),
    'dips_ball': GarminExerciseCode(tricepsExtension, 0),
    'dips_geraet': GarminExerciseCode(tricepsExtension, null),
    'bankdruecken_eng': GarminExerciseCode(benchPress, 4),
    'kurzhantel_bankdruecken_eng': GarminExerciseCode(benchPress, 13),
    'kurzhantel_schraegbankdruecken_eng': GarminExerciseCode(benchPress, 14),
    'liegestuetze_eng': GarminExerciseCode(pushUp, 11),
    'schraegliegestuetze_eng': GarminExerciseCode(pushUp, 27),
    'liegestuetze_drehung': GarminExerciseCode(pushUp, 65),
    'negativ_liegestuetze': GarminExerciseCode(pushUp, 13),
    'negativ_liegestuetze_ball': GarminExerciseCode(pushUp, 45),
    'schraegliegestuetze': GarminExerciseCode(pushUp, 27),
    'schraegliegestuetze_ball': GarminExerciseCode(pushUp, 61),
    'pullover_kurzhantel': GarminExerciseCode(pullUp, null),
    'pullover_kurzhantel_ball': GarminExerciseCode(pullUp, null),
    'pullover_langhantel': GarminExerciseCode(pullUp, null),
    'negativ_bankdruecken_kabel': GarminExerciseCode(benchPress, null),
    'negativ_bankdruecken_multipresse': GarminExerciseCode(benchPress, null),
    'negativ_bankdruecken_kurzhanteln': GarminExerciseCode(benchPress, 5),
    'negativ_bankdruecken': GarminExerciseCode(benchPress, null),
    'schraegbankdruecken_multipresse': GarminExerciseCode(benchPress, 10),
    'schraegbankdruecken_kabel': GarminExerciseCode(benchPress, null),
    'schraegbankdruecken_geraet': GarminExerciseCode(benchPress, null),
    'bankdruecken_geraet': GarminExerciseCode(benchPress, null),
    'bankdruecken_kabel_sitzend': GarminExerciseCode(benchPress, null),
    'bankdruecken_kabel': GarminExerciseCode(benchPress, null),
    'bankdruecken_multipresse': GarminExerciseCode(benchPress, 22),
    'bankdruecken_breit': GarminExerciseCode(benchPress, 25),
    'fliegende_kabel_tief': GarminExerciseCode(flye, 0),
    'fliegende_schraegbank': GarminExerciseCode(flye, 3),
    'fliegende_negativ': GarminExerciseCode(flye, 1),
    'fliegende_geraet': GarminExerciseCode(flye, null),
    'fliegende_kabel': GarminExerciseCode(flye, 0),
    'fliegende_kabel_schraegbank': GarminExerciseCode(flye, null),
    'latziehen_gestreckt_einarmig': GarminExerciseCode(pullUp, 20),
    'latziehen_geraet_untergriff': GarminExerciseCode(pullUp, 18),
    'latziehen_untergriff': GarminExerciseCode(pullUp, 18),
    'klimmzug_untergriff': GarminExerciseCode(pullUp, 39),
    'klimmzug_eng': GarminExerciseCode(pullUp, null),
    'latziehen_eng': GarminExerciseCode(pullUp, 5),
    'latziehen_geraet': GarminExerciseCode(pullUp, 13),
    'latziehen_nacken': GarminExerciseCode(pullUp, null),
    'pullover_geraet': GarminExerciseCode(pullUp, null),
    'rudern_kurzhanteln_untergriff': GarminExerciseCode(row, null),
    'rudern_langhantel_untergriff': GarminExerciseCode(row, 16),
    'rudern_langhantel_untergriff_schraegbank': GarminExerciseCode(row, null),
    'rudern_kabel_einarmig_sitzend': GarminExerciseCode(row, 20),
    'rudern_kabel_einarmig': GarminExerciseCode(row, 20),
    'rudern_geraet': GarminExerciseCode(row, null),
    'rudern_geraet_breit': GarminExerciseCode(row, null),
    'rudern_kabel_breit': GarminExerciseCode(row, 33),
    'rudern_kettlebell_einarmig': GarminExerciseCode(row, 9),
    'rudern_landmine_einarmig': GarminExerciseCode(row, 13),
    'rudern_landmine': GarminExerciseCode(row, 28),
    'liegestuetz_rudern_ball': GarminExerciseCode(row, null),
    'liegestuetz_rudern_kettlebell': GarminExerciseCode(row, 15),
    'liegestuetz_rudern': GarminExerciseCode(row, 15),
    'rudern_langhantel_liegend': GarminExerciseCode(row, null),
    'rudern_langhantel_schraegbank': GarminExerciseCode(row, null),
    'rudern_t_stange': GarminExerciseCode(row, 28),
    'rudern_t_stange_liegend': GarminExerciseCode(row, 28),
    'rudern_multipresse': GarminExerciseCode(row, null),
    'rudern_kurzhanteln': GarminExerciseCode(row, 47),
    'rudern_kurzhanteln_schraegbank': GarminExerciseCode(row, 40),
    'rueckenstrecker_geraet': GarminExerciseCode(hyperextension, null),
    'rueckenstrecker_ball': GarminExerciseCode(hyperextension, 31),
    'superman': GarminExerciseCode(hyperextension, 29),
    'zercher_rueckenstrecker': GarminExerciseCode(hyperextension, null),
    'jefferson_curl': GarminExerciseCode(hyperextension, null),
    'jefferson_curl_kurzhanteln': GarminExerciseCode(hyperextension, null),
    'jefferson_curl_langhantel': GarminExerciseCode(hyperextension, null),
    'kreuzheben_hex': GarminExerciseCode(deadlift, 17),
    'kreuzheben_multipresse': GarminExerciseCode(deadlift, null),
    'kreuzheben_kurzhanteln': GarminExerciseCode(deadlift, 2),
    'zercher_kreuzheben': GarminExerciseCode(deadlift, null),
    'kreuzheben_gestreckt': GarminExerciseCode(deadlift, 1),
    'kreuzheben_gestreckt_kurzhanteln': GarminExerciseCode(deadlift, 4),
    'sumo_kreuzheben': GarminExerciseCode(deadlift, 15),
    'rumaenisches_kreuzheben_kettlebell': GarminExerciseCode(deadlift, 23),
    'rumaenisches_kreuzheben_kurzhanteln': GarminExerciseCode(deadlift, 23),
    'swing_kurzhantel': GarminExerciseCode(hipSwing, null),
    'swing_kettlebell_einarmig': GarminExerciseCode(hipSwing, 0),
    'reissen': GarminExerciseCode(olympicLift, 9),
    'reissen_kettlebell_einarmig': GarminExerciseCode(olympicLift, 18),
    'reissen_kurzhantel_einarmig': GarminExerciseCode(olympicLift, 16),
    'burpees': GarminExerciseCode(totalBody, 0),
    'shrugs_geraet': GarminExerciseCode(shrug, null),
    'shrugs_multipresse': GarminExerciseCode(shrug, null),
    'shrugs_hex': GarminExerciseCode(shrug, null),
    'shrugs_kurzhanteln': GarminExerciseCode(shrug, 5),
    'aufrechtes_rudern_sz': GarminExerciseCode(shrug, 2),
    'aufrechtes_rudern_kabel': GarminExerciseCode(shrug, 24),
    'aufrechtes_rudern_kettlebell': GarminExerciseCode(shrug, 24),
    'aufrechtes_rudern_kurzhanteln': GarminExerciseCode(shrug, 6),
    'aufrechtes_rudern_einarmig': GarminExerciseCode(shrug, 6),
    // Ergänzung vom 23.12.2026
    'liegestuetze_knie': GarminExerciseCode(pushUp, 33),
    'liegestuetze_breit': GarminExerciseCode(pushUp, 69),
    'liegestuetze_explosiv': GarminExerciseCode(pushUp, 19),
    'liegestuetze_archer': GarminExerciseCode(pushUp, null),
    'liegestuetze_schlinge': GarminExerciseCode(pushUp, 59),
    'floor_press': GarminExerciseCode(benchPress, 3),
    'floor_press_kurzhanteln': GarminExerciseCode(benchPress, 7),
    'hex_press': GarminExerciseCode(benchPress, null),
    'svend_press': GarminExerciseCode(benchPress, null),
    'dips_brust': GarminExerciseCode(tricepsExtension, null),
    'brustpresse_band': GarminExerciseCode(pushUp, 0),
    'klimmzug_neutral': GarminExerciseCode(pullUp, 43),
    'klimmzug_geraet': GarminExerciseCode(pullUp, 42),
    'klimmzug_band': GarminExerciseCode(pullUp, 42),
    'schulterblatt_klimmzug': GarminExerciseCode(pullUp, null),
    'muscle_up': GarminExerciseCode(lateralRaise, 13),
    'rack_pull': GarminExerciseCode(deadlift, 7),
    'pendlay_rudern': GarminExerciseCode(row, 45),
    'meadows_rudern': GarminExerciseCode(row, 28),
    'rudern_schlinge': GarminExerciseCode(row, 26),
    'rudern_band': GarminExerciseCode(row, null),
    'latziehen_band': GarminExerciseCode(pullUp, 11),
    'push_press': GarminExerciseCode(shoulderPress, 3),
    'push_press_kurzhanteln': GarminExerciseCode(shoulderPress, 8),
    'z_press': GarminExerciseCode(shoulderPress, null),
    'schulterdruecken_band': GarminExerciseCode(shoulderPress, null),
    'seitheben_band': GarminExerciseCode(lateralRaise, null),
    'seitheben_geraet': GarminExerciseCode(lateralRaise, null),
    'y_heben': GarminExerciseCode(shoulderStability, 20),
    'band_pull_apart': GarminExerciseCode(shoulderStability, null),
    'pike_liegestuetze': GarminExerciseCode(pushUp, 84),
    'handstand_liegestuetze': GarminExerciseCode(pushUp, 25),
    'aussenrotation_band': GarminExerciseCode(shoulderStability, 1),
    'innenrotation_band': GarminExerciseCode(shoulderStability, 2),
    'aussenrotation_liegend': GarminExerciseCode(shoulderStability, 22),
    'cuban_press': GarminExerciseCode(shoulderPress, null),
    'curl_band': GarminExerciseCode(curl, null),
    'drag_curl': GarminExerciseCode(curl, null),
    'hammer_curl_ueberkreuz': GarminExerciseCode(curl, 12),
    'trizeps_band': GarminExerciseCode(tricepsExtension, null),
    'trizeps_band_ueberkopf': GarminExerciseCode(tricepsExtension, null),
    'jm_press': GarminExerciseCode(tricepsExtension, null),
    'tate_press': GarminExerciseCode(tricepsExtension, null),
    'aushaengen': GarminExerciseCode(carry, null),
    'plate_pinch': GarminExerciseCode(carry, null),
    'wrist_roller': GarminExerciseCode(curl, null),
    'ausfallschritt_rueckwaerts': GarminExerciseCode(lunge, null),
    'ausfallschritt_rueckwaerts_kurzhanteln': GarminExerciseCode(lunge, 82),
    'ausfallschritt_gehend': GarminExerciseCode(lunge, 78),
    'ausfallschritt_gehend_kurzhanteln': GarminExerciseCode(lunge, 77),
    'split_squat': GarminExerciseCode(lunge, null),
    'split_squat_kurzhanteln': GarminExerciseCode(squat, 28),
    'knicks_ausfallschritt': GarminExerciseCode(lunge, null),
    'step_ups_kurzhanteln': GarminExerciseCode(squat, 32),
    'box_jumps': GarminExerciseCode(plyo, 33),
    'squat_jumps': GarminExerciseCode(plyo, 3),
    'cossack_squat': GarminExerciseCode(lunge, null),
    'rdl_einbeinig_kurzhanteln': GarminExerciseCode(deadlift, 14),
    'rdl_einbeinig_kettlebell': GarminExerciseCode(deadlift, null),
    'hueftstoss_einbeinig': GarminExerciseCode(hipRaise, 30),
    'beckenheben_einbeinig': GarminExerciseCode(hipRaise, 30),
    'kabel_pull_through': GarminExerciseCode(hipRaise, null),
    'glute_ham_raise': GarminExerciseCode(legCurl, null),
    'reverse_hyper': GarminExerciseCode(hyperextension, null),
    'tibialis_raise': GarminExerciseCode(calfRaise, null),
    'clamshell_band': GarminExerciseCode(hipRaise, 44),
    'seitgang_band': GarminExerciseCode(hipStability, 11),
    'copenhagen_plank': GarminExerciseCode(plank, null),
    'beinbeugen_ball': GarminExerciseCode(legCurl, 10),
    'beinbeugen_gleitend': GarminExerciseCode(legCurl, 6),
    'hueftbeuger_kabel': GarminExerciseCode(legRaise, null),
    'overhead_squat': GarminExerciseCode(squat, 44),
    'safety_bar_kniebeuge': GarminExerciseCode(squat, null),
    'kniebeuge_pause': GarminExerciseCode(squat, null),
    'kniebeuge_band': GarminExerciseCode(squat, 63),
    'kreuzheben_defizit': GarminExerciseCode(deadlift, null),
    'thruster': GarminExerciseCode(squat, 79),
    'thruster_kurzhanteln': GarminExerciseCode(squat, 101),
    'wall_ball': GarminExerciseCode(squat, 83),
    'umsetzen': GarminExerciseCode(olympicLift, 2),
    'stossen': GarminExerciseCode(olympicLift, 5),
    'umsetzen_kurzhanteln': GarminExerciseCode(olympicLift, 12),
    'umsetzen_kettlebell': GarminExerciseCode(olympicLift, null),
    'umsetzen_druecken_kettlebell': GarminExerciseCode(olympicLift, 27),
    'schlitten_schieben': GarminExerciseCode(totalBody, null),
    'schlitten_ziehen': GarminExerciseCode(totalBody, null),
    'battle_ropes': GarminExerciseCode(totalBody, null),
    'seilspringen': GarminExerciseCode(cardio, 6),
    'turkish_getup': GarminExerciseCode(core, 89),
    'hollow_hold': GarminExerciseCode(core, null),
    'bird_dog': GarminExerciseCode(hipStability, 16),
    'toes_to_bar': GarminExerciseCode(crunch, 81),
    'knieheben_haengend': GarminExerciseCode(legRaise, 0),
    'knieheben_stuetz': GarminExerciseCode(legRaise, null),
    'reverse_crunch': GarminExerciseCode(crunch, 46),
    'v_ups': GarminExerciseCode(sitUp, 31),
    'l_sit': GarminExerciseCode(core, 88),
    'dragon_flag': GarminExerciseCode(core, null),
    'woodchopper_hoch': GarminExerciseCode(chop, 2),
    'woodchopper_tief': GarminExerciseCode(chop, 1),
    'seitstuetz_hueftheben': GarminExerciseCode(plank, 70),
    'plank_schultertippen': GarminExerciseCode(plank, 94),
    'koffertragen': GarminExerciseCode(carry, null),
    'ueberkopf_tragen': GarminExerciseCode(carry, 4),
    'baerengang': GarminExerciseCode(plank, 4),
  };
  // dart format on

  /// Unbekannte oder eigene Übungen (`eigen_…`, auch aus dem GymBook-Import) erst über den Namen
  /// („Schulterdrücken Maschine“ → Schulterdrücken), dann über die Muskelgruppe einer passenden Kategorie zuordnen.
  /// Name und Gruppe stehen an jeder geloggten Übung – auch wenn die eigene Übung inzwischen gelöscht ist.
  static GarminExerciseCode code(String exerciseID, {String name = '', MuscleGroup? group}) {
    if (table[exerciseID] case final code?) return code;
    if (libraryID(name) case final key?) {
      if (table[key] case final code?) return code;
    }
    return switch (ExerciseLibrary.info(exerciseID)?.group ?? group) {
      MuscleGroup.chest => const GarminExerciseCode(benchPress, null),
      MuscleGroup.back => const GarminExerciseCode(row, null),
      MuscleGroup.shoulders => const GarminExerciseCode(shoulderPress, null),
      MuscleGroup.biceps || MuscleGroup.forearms => const GarminExerciseCode(curl, null),
      MuscleGroup.triceps => const GarminExerciseCode(tricepsExtension, null),
      MuscleGroup.legs => const GarminExerciseCode(squat, null),
      MuscleGroup.core => const GarminExerciseCode(core, null),
      _ => const GarminExerciseCode(unknown, null),
    };
  }

  /// Stichwörter im Namen → Übung der Bibliothek. Genauere zuerst (Schrägbank vor Bank, Hammer-Curl vor Curl).
  // dart format off
  static const List<({List<String> words, String id})> keywords = [
    (words: ['dips'], id: 'dips'),
    (words: ['schraegbankdr', 'schraegbank dr', 'incline bench', 'incline press'], id: 'schraegbankdruecken'),
    (words: ['bankdr', 'bench press'], id: 'bankdruecken'),
    (words: ['brustpresse', 'chest press', 'chestpress'], id: 'brustpresse'),
    (words: ['butterfly reverse', 'reverse butterfly', 'reverse fly', 'reverse flys', 'rear delt'], id: 'reverse_fly'),
    (words: ['butterfly', 'fliegende', 'flys', 'flye', 'cable cross', 'kabelzug brust'], id: 'fliegende'),
    (words: ['liegestue', 'push up', 'pushup', 'push-up'], id: 'liegestuetze'),
    (words: ['face pull', 'facepull'], id: 'face_pull'),
    (words: ['latzug', 'latzieh', 'lat pull', 'pulldown'], id: 'latziehen'),
    (words: ['klimmz', 'pull up', 'pullup', 'chin up', 'chinup'], id: 'klimmzug'),
    (words: ['pullover'], id: 'kabel_pullover'),
    (words: ['aufrechtes rudern', 'upright row'], id: 'aufrechtes_rudern'),
    (words: ['rudern', 'row'], id: 'rudern_kabel'),
    (words: ['schulterdr', 'shoulder press', 'overhead press', 'military', 'nackendr'], id: 'schulterdruecken'),
    (words: ['seitheb', 'lateral raise', 'seitlich'], id: 'seitheben'),
    (words: ['frontheb', 'front raise'], id: 'frontheben'),
    (words: ['shrug', 'schulterheb'], id: 'shrugs'),
    (words: ['beinbeug', 'leg curl', 'beincurl'], id: 'beinbeugen'),
    (words: ['beinstreck', 'leg extension'], id: 'beinstrecken'),
    (words: ['hammer'], id: 'hammer_curl'),
    (words: ['handgelenk', 'wrist'], id: 'handgelenk_curl'),
    (words: ['trizeps', 'triceps', 'pushdown', 'french press', 'skull'], id: 'trizeps_pushdown'),
    (words: ['curl', 'bizeps', 'biceps'], id: 'bizeps_curl'),
    (words: ['beinpresse', 'leg press'], id: 'beinpresse'),
    (words: ['bulgar', 'split squat'], id: 'bulgarische_kniebeuge'),
    (words: ['ausfall', 'lunge'], id: 'ausfallschritt'),
    (words: ['goblet'], id: 'goblet_squat'),
    (words: ['kniebeug', 'squat', 'hackenschmidt'], id: 'kniebeuge'),
    (words: ['rumaen', 'romanian', 'rdl', 'gestreckt'], id: 'rumaenisches_kreuzheben'),
    (words: ['kreuzheb', 'deadlift'], id: 'kreuzheben'),
    (words: ['hip thrust', 'hueftstoss', 'hueftheb', 'glute bridge', 'beckenheb'], id: 'hueftstoss'),
    (words: ['kettlebell swing'], id: 'kettlebell_swing'),
    (words: ['waden', 'calf'], id: 'wadenheben'),
    (words: ['rueckenstreck', 'hyperext', 'back extension'], id: 'rueckenstrecker'),
    (words: ['seitstuetz', 'side plank'], id: 'seitstuetz'),
    (words: ['plank', 'unterarmstuetz'], id: 'plank'),
    (words: ['beinheb', 'leg raise', 'knee raise', 'knieheb'], id: 'beinheben'),
    (words: ['crunch', 'bauchpresse', 'sit up', 'situp'], id: 'crunch'),
    (words: ['russian twist', 'rotation', 'woodchop', 'holzhack'], id: 'rotation'),
  ];
  // dart format on

  /// Übung der Bibliothek zu einem frei eingegebenen Namen; `null`, wenn kein Stichwort passt. Stichwörter gelten am
  /// Wortanfang („Kabelrudern“ passt nicht auf „row“ in „Arrow“, aber auch nicht auf „rudern“).
  static String? libraryID(String name) {
    final text = ' ${ExerciseCatalog.slug(name).replaceAll('_', ' ')} ';
    if (text.length <= 2) return null;
    for (final entry in keywords) {
      if (entry.words.any((word) => text.contains(' $word'))) return entry.id;
    }
    return null;
  }
}
