import 'dart:math' as math;

import '../l10n/l10n.dart';
import '../nutrition/meal.dart' show newUuid;
import '../units/units.dart';
import '../util/german_format.dart';
import 'exercise_library.dart';
import 'gym_session.dart';
import 'gym_tools.dart';

/// Änderungen an der laufenden Einheit, die im Gym oft vorkommen: Gerät belegt (später, ersetzen), Supersätze,
/// Aufwärmsätze, Gewicht für Folgesätze. Ändern die übergebene Einheit (wie `inout` in Swift).
abstract final class WorkoutEdits {
  static int _index(GymSession session, String exerciseID) =>
      session.exercises.indexWhere((exercise) => exercise.id == exerciseID);

  /// Übung ans Ende schieben („später“, z. B. Gerät belegt).
  static void moveToEnd(String exerciseID, GymSession session) {
    final index = _index(session, exerciseID);
    if (index < 0) return;
    session.exercises.add(session.exercises.removeAt(index));
  }

  /// Wie `move(fromOffsets:toOffset:)` in SwiftUI.
  static void move({required Set<int> fromOffsets, required int toOffset, required GymSession session}) {
    final sorted = fromOffsets.toList()..sort();
    final valid = sorted.where((index) => index >= 0 && index < session.exercises.length).toList();
    final moving = [for (final index in valid) session.exercises[index]];
    final before = fromOffsets.where((index) => index < toOffset).length;
    for (final index in valid.reversed) {
      session.exercises.removeAt(index);
    }
    final target = math.min(math.max(toOffset - before, 0), session.exercises.length);
    session.exercises.insertAll(target, moving);
  }

  /// Übung mit der nächsten zum Supersatz verbinden; ist sie schon in einem, wird sie herausgelöst.
  static void toggleSuperset(String exerciseID, GymSession session) {
    final index = _index(session, exerciseID);
    if (index < 0) return;
    final exercises = session.exercises;
    if (exercises[index].supersetID case final group?) {
      exercises[index].supersetID = null;
      final rest = [
        for (var other = 0; other < exercises.length; other++)
          if (exercises[other].supersetID == group) other,
      ];
      if (rest.length == 1) exercises[rest.first].supersetID = null;
      return;
    }
    final next = index + 1;
    if (next >= exercises.length) return;
    final group = exercises[next].supersetID ?? newUuid();
    exercises[index].supersetID = group;
    exercises[next].supersetID = group;
  }

  /// Übung tauschen. Ohne erledigte Sätze wird sie ersetzt (Satzzahl und Wiederholungen bleiben); sonst behält die
  /// alte Übung ihre erledigten Sätze und die neue übernimmt die offenen.
  static void replace(
    String exerciseID, {
    required ExerciseInfo info,
    required double weightKg,
    required GymSession session,
  }) {
    final index = _index(session, exerciseID);
    if (index < 0) return;
    final old = session.exercises[index];
    final open = old.sets.where((set) => !set.done).toList();
    final source = open.isEmpty ? [LoggedSet(reps: info.upperReps, weightKg: 0, done: false)] : open;
    final sets = [
      for (final set in source)
        LoggedSet(reps: set.reps > 0 ? set.reps : info.upperReps, weightKg: weightKg, done: false, kind: set.kind),
    ];
    final replacement = LoggedExercise(
      exerciseID: info.id,
      name: info.name,
      group: info.group,
      sets: sets,
      restSeconds: old.restSeconds,
      supersetID: old.supersetID,
    );
    if (old.sets.any((set) => set.done)) {
      old.sets = old.sets.where((set) => set.done).toList();
      session.exercises.insert(index + 1, replacement);
    } else {
      session.exercises[index] = replacement;
    }
  }

  /// Alternativen für dieselbe Muskelgruppe mit vorhandener Ausstattung; gleiche Art (Grund-/Isolationsübung) zuerst.
  static List<ExerciseInfo> alternatives(
    String exerciseID, {
    List<ExerciseInfo> custom = const [],
    required Set<Equipment> equipment,
  }) {
    final current = ExerciseLibrary.info(exerciseID, custom: custom);
    if (current == null) return [];
    int rank(ExerciseInfo candidate) => candidate.compound == current.compound ? 0 : 1;
    return [...ExerciseLibrary.all, ...custom]
        .where(
          (candidate) =>
              candidate.id != exerciseID &&
              candidate.group == current.group &&
              candidate.equipment.any((item) => equipment.contains(item) || item == Equipment.bodyweight),
        )
        .toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.name.compareTo(b.name);
      });
  }

  /// Aufwärmsätze vor die Arbeitssätze setzen (nur, solange die Übung noch nicht begonnen ist).
  static void insertWarmUp(List<WarmUpStep> steps, {required String exerciseID, required GymSession session}) {
    final index = _index(session, exerciseID);
    if (index < 0 || steps.isEmpty) return;
    final exercise = session.exercises[index];
    if (exercise.sets.any((set) => set.done)) return;
    exercise.sets
      ..removeWhere((set) => set.kind == SetKind.warmup)
      ..insertAll(0, [
        for (final step in steps)
          LoggedSet(reps: step.reps, weightKg: step.weightKg, done: false, kind: SetKind.warmup),
      ]);
  }

  /// Gewicht genau dieses Satzes setzen. Andere Sätze bleiben unverändert – jeder Satz ist einzeln bearbeitbar
  /// (Wunsch aus dem Gerätetest: das frühere Mitziehen der Folgesätze überschrieb gewollte Werte).
  static void setWeight(
    double weight, {
    required int set,
    required String exerciseID,
    bool allowsNegative = false,
    required GymSession session,
  }) {
    final index = _index(session, exerciseID);
    if (index < 0) return;
    final sets = session.exercises[index].sets;
    if (set < 0 || set >= sets.length) return;
    sets[set].weightKg = allowsNegative ? math.max(weight, -200) : math.max(weight, 0);
  }

  /// Übung überspringen bzw. wieder aufnehmen. Erledigte Sätze bleiben; offene werden beim Speichern verworfen.
  static void setSkipped(bool skipped, {required String exerciseID, required GymSession session}) {
    final index = _index(session, exerciseID);
    if (index < 0) return;
    session.exercises[index].skipped = skipped;
  }
}

/// Rückfrage bei unplausiblen Eingaben (625 statt 62,5 kg), damit Diagramme und Progression nicht kippen.
abstract final class SetCheck {
  static String? warning({
    required double weightKg,
    required int reps,
    required bool isTime,
    required double? previousBestKg,
  }) {
    if (weightKg > 350) return tr('{0} kg ist ungewöhnlich viel. Stimmt das?', [GermanFormat.number(weightKg)]);
    if (previousBestKg != null && previousBestKg > 0 && weightKg > previousBestKg * 1.5 + 10) {
      return tr(
        '{0} kg liegt weit über deinem bisherigen Höchstgewicht '
        '({1} kg). Stimmt das?',
        [GermanFormat.number(weightKg), GermanFormat.number(previousBestKg)],
      );
    }
    if (isTime && reps > 600) return tr('{0} Sekunden sind ungewöhnlich lang. Stimmt das?', [reps]);
    if (!isTime && reps > 50) return tr('{0} Wiederholungen sind ungewöhnlich viele. Stimmt das?', [reps]);
    return null;
  }
}

/// Pausenlänge: bei schweren Grundübungen und kaum Reserve (RIR 0–1) 30 s länger. Längere Pausen zwischen
/// schweren Sätzen erhalten Leistung und Kraftzuwachs (Schoenfeld et al. 2016, Grgic et al. 2017).
abstract final class RestAdvisor {
  static const extraSeconds = 30;
  static const maximumSeconds = 300;

  static int seconds({required int base, required bool compound, required int? rir}) {
    if (!compound || rir == null || rir > 1) return base;
    return math.min(base + extraSeconds, math.max(base, maximumSeconds));
  }
}

/// Anzeige-Hilfen je Übung: Gewicht je Hantel, Wiederholungen je Seite, Zusatz- oder Hilfsgewicht.
abstract final class ExerciseUnits {
  /// Einseitige Übungen: Wiederholungen gelten je Seite.
  static const Set<String> unilateral = {
    'latziehen_einarmig',
    'rudern_kurzhantel',
    'ausfallschritt',
    'bulgarische_kniebeuge',
    'seitstuetz',
    'seitheben_kabel',
    'pallof',
    'frontheben_kabel_einarmig',
    'frontheben_kabel_einarmig_hammer',
    'frontheben_einarmig_hammer',
    'innenrotation_kabel',
    'aussenrotation_kabel',
    'arnold_press_einarmig',
    'schulterdruecken_einarmig',
    'schulterdruecken_einarmig_stehend',
    'schulterdruecken_kettlebell_einarmig',
    'schulterdruecken_landmine_einarmig_kniend',
    'schulterdruecken_landmine_einarmig',
    'seitheben_landmine',
    'beinstrecken_einbeinig',
    'beinstrecken_kabel_einbeinig',
    'beinpresse_45_einbeinig',
    'beinpresse_einbeinig',
    'adduktoren_kabel',
    'beinbeugen_stehend',
    'beinbeugen_kabel',
    'beinbeugen_liegend_einbeinig',
    'beinbeugen_einbeinig',
    'wadenheben_einbeinig',
    'wadenheben_multipresse_einbeinig',
    'wadenheben_kurzhantel_einbeinig',
    'abduktoren_liegend',
    'abduktoren_geraet_stehend',
    'abduktoren_kabel',
    'hueftstrecken',
    'hueftstrecken_geraet',
    'hueftstrecken_kabel',
    'hueftstrecken_bank',
    'hueftstrecken_gebeugt',
    'seitliche_ausfallschritte',
    'step_ups',
    'ausfallschritt_koerpergewicht',
    'ausfallschritt_kettlebell',
    'ausfallschritt_langhantel',
    'pistol_squat',
    'pistol_squat_kettlebell',
    'bulgarische_kniebeuge_koerpergewicht',
    'bulgarische_kniebeuge_guertel',
    'bulgarische_kniebeuge_langhantel',
    'bulgarische_zercher',
    'rumpfdrehung_geraet',
    'rumpfdrehung_landmine',
    'russische_drehungen',
    'russische_drehungen_kettlebell',
    'russische_drehungen_kurzhantel',
    'rumpfdrehung_langhantel',
    'rumpfdrehung_kabel_sitzend',
    'seitbeugen_kabel',
    'seitbeugen_kurzhantel',
    'pallof_liegend',
    'pallof_kniend',
    'bergsteiger',
    'crunch_drehung',
    'fahrrad_crunch',
    'situp_drehung',
    'situp_drehung_schraegbank',
    'zottman_preacher_einarmig',
    'curl_kabel_hoch_einarmig',
    'curl_kabel_tief_einarmig',
    'curl_kabel_ruecken',
    'preacher_einarmig_geraet',
    'preacher_einarmig_stehend',
    'konzentrations_curl',
    'konzentrations_curl_kabel',
    'konzentrations_curl_kettlebell',
    'kickback_gebeugt_einarmig',
    'kickback_kabel_gebeugt_einarmig',
    'trizeps_kabel_hoch_einarmig',
    'trizeps_kabel_hammer_einarmig',
    'trizeps_kurzhantel_einarmig_sitzend',
    'trizeps_kurzhantel_einarmig',
    'kickback',
    'kickback_kabel',
    'trizeps_untergriff_einarmig',
    'latziehen_gestreckt_einarmig',
    'rudern_kabel_einarmig_sitzend',
    'rudern_kabel_einarmig',
    'rudern_kettlebell_einarmig',
    'rudern_landmine_einarmig',
    'liegestuetz_rudern_ball',
    'liegestuetz_rudern_kettlebell',
    'liegestuetz_rudern',
    'swing_kettlebell_einarmig',
    'reissen_kettlebell_einarmig',
    'reissen_kurzhantel_einarmig',
    'aufrechtes_rudern_einarmig',
    // Ergänzung vom 23.12.2026
    'liegestuetze_archer',
    'meadows_rudern',
    'aussenrotation_band',
    'innenrotation_band',
    'aussenrotation_liegend',
    'hammer_curl_ueberkreuz',
    'ausfallschritt_rueckwaerts',
    'ausfallschritt_rueckwaerts_kurzhanteln',
    'ausfallschritt_gehend',
    'ausfallschritt_gehend_kurzhanteln',
    'split_squat',
    'split_squat_kurzhanteln',
    'knicks_ausfallschritt',
    'step_ups_kurzhanteln',
    'cossack_squat',
    'rdl_einbeinig_kurzhanteln',
    'rdl_einbeinig_kettlebell',
    'hueftstoss_einbeinig',
    'beckenheben_einbeinig',
    'clamshell_band',
    'seitgang_band',
    'copenhagen_plank',
    'hueftbeuger_kabel',
    'umsetzen_kettlebell',
    'umsetzen_druecken_kettlebell',
    'turkish_getup',
    'bird_dog',
    'woodchopper_hoch',
    'woodchopper_tief',
    'seitstuetz_hueftheben',
    'plank_schultertippen',
    'koffertragen',
    'ueberkopf_tragen',
  };

  static bool isUnilateral(String exerciseID) => unilateral.contains(exerciseID);

  /// Körpergewichtsübungen: positives Gewicht = Zusatz, negatives = Unterstützung.
  static bool allowsAssistance(ExerciseInfo? info) {
    if (info == null || info.equipment.isEmpty) return false;
    return info.equipment.first == Equipment.bodyweight || info.equipment.first == Equipment.pullupBar;
  }

  static bool isPerDumbbell(ExerciseInfo? info) =>
      info != null && info.equipment.isNotEmpty && info.equipment.first == Equipment.dumbbell;

  /// „62,5 kg“, „20 kg je Hantel“, „+10 kg Zusatz“, „20 kg Hilfe“, „Körpergewicht“.
  static ({String value, String unit}) weightText(double weight, {required ExerciseInfo? info}) {
    if (weight == 0) return (value: tr('Körpergewicht'), unit: '');
    if (allowsAssistance(info)) {
      return weight > 0
          ? (value: '+${weightNumber(weight)}', unit: _unit(tr('kg Zusatz')))
          : (value: weightNumber(-weight), unit: _unit(tr('kg Hilfe')));
    }
    return (value: weightNumber(weight), unit: _unit(isPerDumbbell(info) ? tr('kg je Hantel') : 'kg'));
  }

  static String weightNumber(double kilograms) =>
      Units.isImperial ? GermanFormat.decimal(Units.fromKilograms(kilograms)) : GermanFormat.number(kilograms);

  /// „lb per dumbbell“ statt „kg per dumbbell“.
  static String _unit(String text) => text.replaceFirst(RegExp(r'\bkg\b'), Units.weightUnit);

  static String get assistanceUnit => _unit(tr('kg Hilfe'));

  static String repsUnit(String exerciseID, {required bool isTime}) {
    final base = isTime ? 's' : tr('Wdh.');
    return isUnilateral(exerciseID) ? tr('{0} je Seite', [base]) : base;
  }
}
