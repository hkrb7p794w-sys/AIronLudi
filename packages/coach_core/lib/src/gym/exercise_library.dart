import 'dart:math' as math;

import '../util/enum_codec.dart';
import '../util/int_range.dart';
import 'exercise_catalog.dart';
import 'gym_book_import.dart';

/// Geräte, mit denen eine Übung ausgeführt wird.
enum Equipment implements RawEnum {
  barbell,
  dumbbell,
  machine,
  cable,
  kettlebell,
  band,
  pullupBar,
  bench,
  bodyweight;

  @override
  String get rawValue => name;

  String get id => rawValue;

  String get label => switch (this) {
    barbell => 'Langhantel',
    dumbbell => 'Kurzhanteln',
    machine => 'Maschinen',
    cable => 'Kabelzug',
    kettlebell => 'Kettlebell',
    band => 'Widerstandsband',
    pullupBar => 'Klimmzugstange',
    bench => 'Hantelbank',
    bodyweight => 'Körpergewicht',
  };

  /// Typische Ausstattungen für die Auswahl im Profil.
  static final Set<Equipment> gym = values.toSet();
  static const Set<Equipment> homeDumbbells = {dumbbell, bench, band, bodyweight};
  static const Set<Equipment> none = {bodyweight, band};

  static Equipment? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

/// Wie eine Übung erfasst wird.
enum ExerciseTracking implements RawEnum {
  /// Gewicht × Wiederholungen.
  weightReps,

  /// Nur Wiederholungen (Körpergewicht, optional mit Zusatzgewicht).
  reps,

  /// Haltezeit in Sekunden (im Feld „Wiederholungen“).
  time;

  @override
  String get rawValue => name;

  static ExerciseTracking? fromRaw(Object? raw) => enumFromRaw(values, raw);
}

/// Eine Übung der Bibliothek: Muskeln, Geräte, Anleitung und Regeln für die Progression.
final class ExerciseInfo {
  ExerciseInfo({
    required this.id,
    required this.name,
    required this.group,
    this.secondary = const [],
    required this.equipment,
    this.tracking = ExerciseTracking.weightReps,
    required this.compound,
    required this.lowerReps,
    required int upperReps,
    this.step = 2.5,
    this.percent = 2.5,
    this.instructions = const [],
    this.isCustom = false,
  }) : upperReps = math.max(upperReps, lowerReps);

  /// Eigene Übung des Nutzers.
  factory ExerciseInfo.custom({
    required String name,
    required MuscleGroup group,
    required Equipment equipment,
    required ExerciseTracking tracking,
  }) {
    final trimmed = name.trim();
    final isTime = tracking == ExerciseTracking.time;
    return ExerciseInfo(
      id: 'eigen_${ExerciseCatalog.slug(trimmed)}',
      name: trimmed,
      group: group,
      equipment: [equipment],
      tracking: tracking,
      compound: false,
      lowerReps: isTime ? 20 : 8,
      upperReps: isTime ? 60 : 12,
      step: equipment == Equipment.dumbbell ? 1 : 2.5,
      isCustom: true,
    );
  }

  final String id;
  String name;
  MuscleGroup group;
  List<MuscleGroup> secondary;

  /// Eines davon genügt (z. B. Fliegende mit Kurzhanteln oder am Kabel).
  List<Equipment> equipment;
  ExerciseTracking tracking;
  bool compound;
  int lowerReps;
  int upperReps;

  /// Kleinster Gewichtssprung in kg.
  double step;

  /// Angestrebte Steigerung in Prozent.
  double percent;
  List<String> instructions;

  /// Selbst angelegt.
  bool isCustom;

  IntRange get repRange => IntRange(lowerReps, upperReps);

  /// Mit der vorhandenen Ausstattung machbar.
  bool isAvailable(Set<Equipment> available) =>
      equipment.isEmpty || equipment.contains(Equipment.bodyweight) || equipment.any(available.contains);

  /// Regel für die Doppelprogression (`GymProgression`).
  ExerciseRule get rule => ExerciseRule(
    id: id,
    name: name,
    group: group,
    pattern: '',
    reps: repRange,
    compound: compound,
    step: step,
    percent: percent,
    bodyweightReps: tracking == ExerciseTracking.reps ? true : (tracking == ExerciseTracking.time ? false : null),
  );

  ExerciseInfo copy() => ExerciseInfo(
    id: id,
    name: name,
    group: group,
    secondary: [...secondary],
    equipment: [...equipment],
    tracking: tracking,
    compound: compound,
    lowerReps: lowerReps,
    upperReps: upperReps,
    step: step,
    percent: percent,
    instructions: [...instructions],
    isCustom: isCustom,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'group': group.rawValue,
    'secondary': [for (final item in secondary) item.rawValue],
    'equipment': [for (final item in equipment) item.rawValue],
    'tracking': tracking.rawValue,
    'compound': compound,
    'lowerReps': lowerReps,
    'upperReps': upperReps,
    'step': step,
    'percent': percent,
    'instructions': instructions,
    'isCustom': isCustom,
  };

  /// Wie das synthetisierte `Decodable`: alle Felder sind Pflicht, ein unbekannter Wert macht den Eintrag ungültig.
  static ExerciseInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final group = MuscleGroup.fromRaw(json['group']);
    final secondary = enumListStrict(MuscleGroup.values, json['secondary']);
    final equipment = enumListStrict(Equipment.values, json['equipment']);
    final tracking = ExerciseTracking.fromRaw(json['tracking']);
    final instructions = json['instructions'];
    final (id, name, compound) = (json['id'], json['name'], json['compound']);
    final (lower, upper) = (json['lowerReps'], json['upperReps']);
    final (step, percent, isCustom) = (jsonDouble(json['step']), jsonDouble(json['percent']), json['isCustom']);
    if (id is! String ||
        name is! String ||
        group == null ||
        secondary == null ||
        equipment == null ||
        tracking == null ||
        compound is! bool ||
        lower is! int ||
        upper is! int ||
        step == null ||
        percent == null ||
        instructions is! List ||
        !instructions.every((item) => item is String) ||
        isCustom is! bool) {
      return null;
    }
    // Wie der Swift-Decoder (memberwise ohne Initialisierer-Logik): Obergrenze wird beim Lesen nicht korrigiert.
    return ExerciseInfo(
      id: id,
      name: name,
      group: group,
      secondary: secondary,
      equipment: equipment,
      tracking: tracking,
      compound: compound,
      lowerReps: lower,
      upperReps: upper,
      step: step,
      percent: percent,
      instructions: instructions.cast<String>(),
      isCustom: isCustom,
    )..upperReps = upper;
  }

  @override
  bool operator ==(Object other) =>
      other is ExerciseInfo &&
      other.id == id &&
      other.name == name &&
      other.group == group &&
      _listEquals(other.secondary, secondary) &&
      _listEquals(other.equipment, equipment) &&
      other.tracking == tracking &&
      other.compound == compound &&
      other.lowerReps == lowerReps &&
      other.upperReps == upperReps &&
      other.step == step &&
      other.percent == percent &&
      _listEquals(other.instructions, instructions) &&
      other.isCustom == isCustom;

  @override
  int get hashCode => Object.hash(id, name, group, tracking, compound, lowerReps, upperReps, step, percent, isCustom);

  @override
  String toString() => 'ExerciseInfo($id)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

/// Übungsbibliothek mit kurzer Technikanleitung. Übungen aus dem Garmin-Katalog (`ExerciseCatalog`) behalten ihre
/// IDs, damit Verlauf und Progression aus Garmin-Importen weiter zusammenpassen.
abstract final class ExerciseLibrary {
  // dart format off
  static final List<ExerciseInfo> all = List.unmodifiable([
    // Brust
    _item('bankdruecken', 'Bankdrücken', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.barbell], 6, 10, compound: true, ['Auf der Bank liegen, Füße fest am Boden, Schulterblätter zusammen und nach unten ziehen.', 'Stange kontrolliert zur unteren Brust senken, Ellbogen etwa 45–70° vom Körper.', 'Gerade nach oben drücken, ohne das Gesäß von der Bank zu heben.']),
    _item('kurzhantel_bankdruecken', 'Kurzhantel-Bankdrücken', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.dumbbell], 6, 10, compound: true, ['Hanteln auf Brusthöhe, Handflächen zeigen Richtung Füße.', 'Hanteln über der Brust zusammenführen, ohne sie anzuschlagen.', 'Langsam senken, bis eine leichte Dehnung in der Brust spürbar ist.']),
    _item('schraegbankdruecken', 'Schrägbankdrücken', MuscleGroup.chest, [MuscleGroup.shoulders, MuscleGroup.triceps], [Equipment.barbell], 6, 10, compound: true, ['Bank auf etwa 30° stellen.', 'Stange zur oberen Brust senken, Schulterblätter bleiben zurückgezogen.', 'Kontrolliert nach oben drücken.']),
    _item('kurzhantel_schraegbankdruecken', 'Kurzhantel-Schrägbankdrücken', MuscleGroup.chest, [MuscleGroup.shoulders, MuscleGroup.triceps], [Equipment.dumbbell], 6, 10, compound: true, ['Bank auf etwa 30° stellen, Hanteln neben der oberen Brust.', 'Über der Brust zusammendrücken, Ellbogen leicht angewinkelt lassen.', 'Langsam und kontrolliert senken.']),
    _item('brustpresse', 'Brustpresse', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.machine], 8, 12, compound: true, step: 5, ['Sitz so einstellen, dass die Griffe auf Höhe der mittleren Brust sind.', 'Nach vorn drücken, ohne die Ellbogen ganz durchzustrecken.', 'Langsam zurückführen, Rücken bleibt an der Lehne.']),
    _item('fliegende', 'Fliegende (Brust)', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.dumbbell, Equipment.cable, Equipment.machine], 10, 15, compound: false, step: 1.25, ['Arme leicht gebeugt, Ellbogen bleiben während der Bewegung im gleichen Winkel.', 'In einem weiten Bogen öffnen, bis die Brust gedehnt ist.', 'Im selben Bogen zusammenführen und die Brust anspannen.']),
    _item('liegestuetze', 'Liegestütze', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders, MuscleGroup.core], [Equipment.bodyweight], 8, 20, tracking: ExerciseTracking.reps, compound: true, ['Hände etwas breiter als schulterbreit, Körper bildet eine gerade Linie.', 'Brust bis knapp über den Boden senken, Ellbogen etwa 45° vom Körper.', 'Kräftig hochdrücken. Leichter: Hände erhöht auf einer Bank.']),
    // Rücken
    _item('klimmzug', 'Klimmzug', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.pullupBar], 5, 10, tracking: ExerciseTracking.reps, compound: true, ['Stange etwas breiter als schulterbreit greifen, aus dem Hang starten.', 'Schulterblätter nach unten ziehen und das Kinn über die Stange ziehen.', 'Kontrolliert ganz absenken. Leichter: mit Widerstandsband.']),
    _item('latziehen', 'Latziehen', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable, Equipment.machine], 6, 10, compound: true, ['Oberschenkel unter dem Polster fixieren, Stange breit greifen.', 'Stange zur oberen Brust ziehen, Ellbogen nach unten und hinten.', 'Langsam nach oben führen, bis die Arme gestreckt sind.']),
    _item('latziehen_einarmig', 'Latziehen einarmig', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable], 8, 12, compound: false, ['Griff mit einer Hand fassen, leicht zur Seite lehnen.', 'Ellbogen Richtung Hüfte ziehen.', 'Langsam strecken und die Dehnung im Rücken spüren.']),
    _item('rudern_langhantel', 'Langhantelrudern', MuscleGroup.back, [MuscleGroup.biceps, MuscleGroup.legs], [Equipment.barbell], 6, 10, compound: true, ['Hüfte beugen, Oberkörper etwa 45° nach vorn, Rücken gerade.', 'Stange zum Bauchnabel ziehen, Schulterblätter zusammen.', 'Kontrolliert senken, Rücken bleibt neutral.']),
    _item('rudern_kurzhantel', 'Kurzhantelrudern', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.dumbbell], 8, 12, compound: true, ['Eine Hand und ein Knie auf der Bank, Rücken gerade.', 'Hantel zur Hüfte ziehen, Ellbogen nah am Körper.', 'Langsam strecken, ohne den Oberkörper zu drehen.']),
    _item('rudern_kabel', 'Rudern am Kabel', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable, Equipment.machine], 6, 10, compound: true, ['Aufrecht sitzen, Knie leicht gebeugt.', 'Griff zum Bauch ziehen, Schulterblätter zusammen, Brust raus.', 'Arme kontrolliert strecken, ohne nach vorn zu kippen.']),
    _item('rudern_koerpergewicht', 'Rudern mit Körpergewicht', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.bodyweight, Equipment.barbell, Equipment.band], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Unter eine Stange (z. B. im Rack) legen und sie greifen, Körper gestreckt.', 'Brust zur Stange ziehen, Schulterblätter zusammen.', 'Langsam senken. Leichter: Füße näher, Körper aufrechter.']),
    _item('kabel_pullover', 'Kabel-Pullover', MuscleGroup.back, [], [Equipment.cable], 10, 15, compound: false, ['Vor dem Kabelzug stehen, Stange oder Seil mit gestreckten Armen fassen.', 'Mit fast gestreckten Armen im Bogen bis zu den Oberschenkeln ziehen.', 'Langsam zurück, bis die Arme über Kopfhöhe sind.']),
    _item('rueckenstrecker', 'Rückenstrecker (Hyperextension)', MuscleGroup.back, [MuscleGroup.legs], [Equipment.bench, Equipment.machine, Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: false, ['Hüfte am Polster, Füße fixiert, Rücken gerade.', 'Oberkörper aus der Hüfte senken.', 'Bis zur geraden Linie aufrichten, nicht ins Hohlkreuz gehen.']),
    // Schultern
    _item('schulterdruecken', 'Schulterdrücken', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.barbell], 6, 10, compound: true, ['Stehen, Stange auf Höhe der Schlüsselbeine, Bauch und Gesäß fest.', 'Stange senkrecht über den Kopf drücken, Kopf leicht zurück.', 'Kontrolliert zurück zur Startposition.']),
    _item('kurzhantel_schulterdruecken', 'Kurzhantel-Schulterdrücken', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.dumbbell], 6, 10, compound: true, ['Sitzend oder stehend, Hanteln auf Schulterhöhe.', 'Über den Kopf drücken, ohne die Hanteln anzuschlagen.', 'Langsam bis auf Schulterhöhe senken.']),
    _item('seitheben', 'Seitheben', MuscleGroup.shoulders, [], [Equipment.dumbbell, Equipment.cable, Equipment.band], 10, 15, compound: false, step: 1, ['Leicht nach vorn geneigt stehen, Arme minimal gebeugt.', 'Arme seitlich bis auf Schulterhöhe heben, Ellbogen führen.', 'Langsam senken, ohne Schwung.']),
    _item('frontheben', 'Frontheben', MuscleGroup.shoulders, [], [Equipment.dumbbell, Equipment.cable, Equipment.barbell], 8, 12, compound: false, step: 1, ['Aufrecht stehen, Gewicht vor den Oberschenkeln.', 'Mit fast gestreckten Armen bis auf Schulterhöhe heben.', 'Kontrolliert senken.']),
    _item('reverse_fly', 'Reverse Fly', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.dumbbell, Equipment.cable, Equipment.machine], 10, 15, compound: false, step: 1, ['Oberkörper nach vorn geneigt, Rücken gerade.', 'Arme seitlich nach hinten öffnen, Schulterblätter zusammen.', 'Langsam zurückführen.']),
    _item('face_pull', 'Face Pull', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.cable, Equipment.band], 10, 15, compound: false, ['Seil auf Augenhöhe, mit beiden Händen greifen.', 'Zum Gesicht ziehen, Hände auseinander, Ellbogen hoch.', 'Kurz halten, dann kontrolliert strecken.']),
    _item('aufrechtes_rudern', 'Aufrechtes Rudern', MuscleGroup.shoulders, [], [Equipment.barbell, Equipment.dumbbell, Equipment.cable], 8, 12, compound: false, ['Gewicht vor dem Körper, Griff etwa schulterbreit.', 'Ellbogen seitlich bis knapp unter Schulterhöhe ziehen.', 'Langsam senken; bei Schulterbeschwerden lieber Seitheben.']),
    _item('shrugs', 'Shrugs', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.barbell, Equipment.dumbbell], 8, 12, compound: false, ['Aufrecht stehen, Gewicht an gestreckten Armen.', 'Schultern senkrecht zu den Ohren ziehen.', 'Kurz halten und langsam senken.']),
    // Bizeps, Trizeps, Unterarme
    _item('bizeps_curl', 'Bizeps-Curl', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell, Equipment.cable], 8, 12, compound: false, ['Aufrecht stehen, Ellbogen am Körper.', 'Gewicht ohne Schwung zur Schulter beugen.', 'Langsam strecken, bis die Arme fast gerade sind.']),
    _item('kurzhantel_curl', 'Kurzhantel-Curl', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Hanteln seitlich, Handflächen nach vorn.', 'Abwechselnd oder gleichzeitig beugen, Ellbogen bleiben am Körper.', 'Kontrolliert senken.']),
    _item('hammer_curl', 'Hammer Curl', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell, Equipment.cable], 8, 12, compound: false, ['Handflächen zeigen zueinander.', 'Hanteln zur Schulter beugen, Ellbogen fest am Körper.', 'Langsam senken.']),
    _item('trizeps_pushdown', 'Trizeps-Pushdown', MuscleGroup.triceps, [], [Equipment.cable, Equipment.band], 8, 12, compound: false, ['Am Kabelzug stehen, Ellbogen fest an den Seiten.', 'Griff nach unten drücken, bis die Arme gestreckt sind.', 'Langsam bis etwa 90° zurück, Ellbogen bleiben ruhig.']),
    _item('trizepsstrecken', 'Trizepsstrecken', MuscleGroup.triceps, [], [Equipment.dumbbell, Equipment.cable, Equipment.barbell], 8, 12, compound: false, ['Gewicht über dem Kopf oder liegend über der Stirn halten.', 'Nur im Ellbogen beugen und das Gewicht hinter den Kopf senken.', 'Strecken, Oberarme bleiben ruhig.']),
    _item('dips', 'Dips', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.bodyweight], 6, 12, tracking: ExerciseTracking.reps, compound: true, ['An parallelen Holmen oder einer Bank abstützen.', 'Senken, bis die Oberarme etwa parallel zum Boden sind.', 'Kräftig hochdrücken. Bei Schulterbeschwerden auslassen.']),
    _item('handgelenk_curl', 'Handgelenk-Curl', MuscleGroup.forearms, [], [Equipment.dumbbell, Equipment.barbell], 10, 15, compound: false, step: 1, ['Unterarme auf den Oberschenkeln, Handgelenke über dem Knie.', 'Gewicht nur im Handgelenk anheben.', 'Langsam senken.']),
    // Beine
    _item('kniebeuge', 'Kniebeuge', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, ['Stange auf dem oberen Rücken, Füße etwa schulterbreit, Zehen leicht nach außen.', 'Hüfte nach hinten und unten, Knie folgen den Zehen, Rücken bleibt gerade.', 'So tief wie sauber möglich, dann kraftvoll aufstehen.']),
    _item('goblet_squat', 'Goblet Squat', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell, Equipment.kettlebell], 8, 12, compound: true, ['Hantel vor der Brust halten, Füße schulterbreit.', 'Tief in die Hocke gehen, Ellbogen zwischen den Knien.', 'Aufrecht aufstehen. Gut zum Lernen der Kniebeuge.']),
    _item('beinpresse', 'Beinpresse', MuscleGroup.legs, [], [Equipment.machine], 6, 12, compound: true, step: 5, ['Füße schulterbreit mittig auf der Platte.', 'Schlitten senken, bis die Knie etwa 90° gebeugt sind, Gesäß bleibt am Polster.', 'Drücken, ohne die Knie ganz durchzustrecken.']),
    _item('ausfallschritt', 'Ausfallschritte', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell, Equipment.bodyweight, Equipment.barbell], 8, 12, compound: true, ['Großer Schritt nach vorn, Oberkörper aufrecht.', 'Hinteres Knie Richtung Boden senken, vorderes Knie über dem Fuß.', 'Über die Ferse zurückdrücken; Seiten wechseln.']),
    _item('bulgarische_kniebeuge', 'Bulgarische Kniebeuge', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell, Equipment.bodyweight, Equipment.bench], 8, 12, compound: true, ['Hinterer Fuß auf der Bank, vorderer Fuß weit genug vorn.', 'Senkrecht nach unten gehen, bis der vordere Oberschenkel etwa waagerecht ist.', 'Über die vordere Ferse hochdrücken.']),
    _item('rumaenisches_kreuzheben', 'Rumänisches Kreuzheben', MuscleGroup.legs, [MuscleGroup.back], [Equipment.barbell, Equipment.dumbbell], 6, 10, compound: true, ['Gewicht vor den Oberschenkeln, Knie leicht gebeugt.', 'Hüfte weit nach hinten schieben, Gewicht nah an den Beinen, Rücken gerade.', 'Bei Dehnung der Oberschenkelrückseite die Hüfte nach vorn bringen.']),
    _item('kreuzheben', 'Kreuzheben', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.forearms], [Equipment.barbell], 5, 8, compound: true, step: 5, ['Füße hüftbreit, Stange über der Fußmitte, schulterbreit greifen.', 'Rücken gerade, Brust raus, Stange vom Boden drücken und nah am Körper führen.', 'Oben aufrecht stehen, kontrolliert ablegen.']),
    _item('hueftstoss', 'Hüftstoß', MuscleGroup.legs, [], [Equipment.barbell, Equipment.dumbbell, Equipment.machine, Equipment.bodyweight], 8, 12, compound: true, step: 5, ['Oberer Rücken an der Bank, Gewicht auf der Hüfte, Füße hüftbreit.', 'Hüfte hochdrücken, bis Oberkörper und Oberschenkel eine Linie bilden.', 'Gesäß oben anspannen, langsam senken.']),
    _item('beinstrecken', 'Beinstrecken', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, step: 2.5, percent: 5, ['Knie auf Höhe der Drehachse, Polster über den Knöcheln.', 'Beine strecken und kurz halten.', 'Langsam senken.']),
    _item('beinbeugen', 'Beinbeugen', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: false, step: 2.5, percent: 5, ['Polster knapp über den Fersen.', 'Beine gegen den Widerstand beugen.', 'Kontrolliert strecken.']),
    _item('wadenheben', 'Wadenheben', MuscleGroup.legs, [], [Equipment.machine, Equipment.dumbbell, Equipment.bodyweight], 10, 15, compound: false, ['Fußballen auf einer Kante, Fersen frei.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('kettlebell_swing', 'Kettlebell Swing', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.core], [Equipment.kettlebell], 10, 20, compound: true, step: 4, ['Kettlebell zwischen den Beinen nach hinten schwingen, Rücken gerade.', 'Hüfte explosiv nach vorn strecken, die Arme führen nur.', 'Kettlebell bis Brusthöhe schwingen lassen.']),
    // Rumpf
    _item('plank', 'Plank (Unterarmstütz)', MuscleGroup.core, [], [Equipment.bodyweight], 20, 60, tracking: ExerciseTracking.time, compound: false, ['Auf Unterarmen und Zehen, Körper bildet eine gerade Linie.', 'Bauch und Gesäß anspannen, Hüfte weder durchhängen noch hochstrecken.', 'Ruhig weiteratmen.']),
    _item('seitstuetz', 'Seitstütz', MuscleGroup.core, [], [Equipment.bodyweight], 20, 45, tracking: ExerciseTracking.time, compound: false, ['Auf einem Unterarm, Füße übereinander.', 'Hüfte heben, bis der Körper gerade ist.', 'Halten, dann Seite wechseln.']),
    _item('dead_bug', 'Dead Bug', MuscleGroup.core, [], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Arme nach oben, Beine im 90°-Winkel.', 'Gegengleich einen Arm und ein Bein strecken, unterer Rücken bleibt am Boden.', 'Zurück und Seite wechseln.']),
    _item('crunch', 'Crunch', MuscleGroup.core, [], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Knie gebeugt.', 'Oberkörper einrollen, bis die Schulterblätter abheben.', 'Langsam ablegen.']),
    _item('crunch_geraet', 'Crunch am Gerät', MuscleGroup.core, [], [Equipment.machine, Equipment.cable], 10, 15, compound: false, ['Am Gerät oder kniend am Kabel mit Seil.', 'Oberkörper einrollen, Bewegung aus dem Bauch.', 'Kontrolliert zurück.']),
    _item('beinheben', 'Beinheben', MuscleGroup.core, [], [Equipment.pullupBar, Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: false, ['Hängend oder liegend, Beine gestreckt oder angewinkelt.', 'Beine heben, ohne zu schwingen.', 'Langsam senken.']),
    _item('pallof', 'Pallof Press', MuscleGroup.core, [], [Equipment.cable, Equipment.band], 10, 15, compound: false, ['Seitlich zum Kabel stehen, Griff vor der Brust.', 'Arme nach vorn strecken und der Drehung widerstehen.', 'Kurz halten, zurück; Seite wechseln.']),
    _item('rotation', 'Rumpfrotation', MuscleGroup.core, [], [Equipment.cable, Equipment.band, Equipment.dumbbell], 10, 15, compound: false, ['Seitlich zum Kabel, Arme gestreckt.', 'Oberkörper kontrolliert drehen, Hüfte bleibt stabil.', 'Langsam zurück; Seite wechseln.']),
    // Varianten aus GymBook (Kabel- und Geräteübungen), damit Verlauf und Progression je Variante getrennt bleiben.
    _item('fliegende_kabel_hoch', 'Flyings am hohen Kabel', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Zwischen den Kabeltürmen stehen, Griffe von oben, Arme leicht gebeugt.', 'In einem Bogen vor dem Körper nach unten zusammenführen.', 'Kontrolliert öffnen, bis die Brust gedehnt ist.']),
    _item('reverse_fly_kabel', 'Reverse Flyings am hohen Kabel', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Kabel über Kreuz auf Schulterhöhe greifen.', 'Arme seitlich nach hinten öffnen, Schulterblätter zusammen.', 'Langsam zurückführen.']),
    _item('seitheben_kabel', 'Einarmiges Seitheben am tiefen Kabel', MuscleGroup.shoulders, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Seitlich zum Kabelzug stehen, Griff mit der äußeren Hand von unten.', 'Arm seitlich bis Schulterhöhe heben.', 'Langsam senken, ohne Schwung.']),
    _item('hammer_curl_kabel', 'Curls in Hammerhaltung am Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, ['Seil am tiefen Kabel, Handflächen zueinander.', 'Zur Schulter beugen, Ellbogen bleiben am Körper.', 'Langsam strecken.']),
    _item('kabel_curl_liegend', 'Curls am Kabel liegend', MuscleGroup.biceps, [], [Equipment.cable, Equipment.bench], 8, 12, compound: false, ['Rücklings vor dem Kabelzug liegen, Stange am tiefen Kabel.', 'Unterarme zur Schulter beugen, Oberarme bleiben am Boden.', 'Kontrolliert strecken.']),
    _item('trizeps_kabel_schraegbank', 'Armstrecken am tiefen Kabel auf Schrägbank', MuscleGroup.triceps, [], [Equipment.cable, Equipment.bench], 10, 15, compound: false, ['Auf der Schrägbank mit dem Rücken zum tiefen Kabel, Seil über dem Kopf.', 'Unterarme nach oben strecken, Ellbogen zeigen nach vorn.', 'Langsam beugen, bis der Trizeps gedehnt ist.']),
    _item('crunch_kabel', 'Crunches am Kabel kniend', MuscleGroup.core, [], [Equipment.cable], 10, 15, compound: false, ['Vor dem hohen Kabel knien, Seil neben dem Kopf halten.', 'Oberkörper einrollen, Ellbogen Richtung Knie.', 'Langsam aufrichten, Hüfte bleibt ruhig.']),
    _item('dips_barren', 'Dips am Barren', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.bodyweight, Equipment.machine], 6, 12, compound: true, ['Wie in GymBook mit Gewichtsangabe (Zusatzgewicht bzw. Unterstützung am Gerät).', 'Senken, bis die Oberarme etwa waagerecht sind.', 'Kräftig hochdrücken, Schultern bleiben unten.']),
    // Schulterübungen aus der GymBook-Liste (Wunsch vom 14.12.2026): je Gerät, Haltung und Griff eine eigene Übung.
    // Namen mit den Begriffen der App; die GymBook-Namen stehen in `GymBookImport.mapping` und finden sie in der Suche.
    // Frontheben
    _item('frontheben_kabel', 'Frontheben am Kabel', MuscleGroup.shoulders, [], [Equipment.cable], 8, 12, compound: false, ['Mit dem Rücken zum tiefen Kabel stehen, Stange oder Seil vor den Oberschenkeln greifen.', 'Mit fast gestreckten Armen nach vorn bis auf Schulterhöhe heben.', 'Langsam senken, ohne mit dem Oberkörper Schwung zu holen.']),
    _item('frontheben_kabel_einarmig', 'Einarmiges Frontheben am Kabel', MuscleGroup.shoulders, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum tiefen Kabel stehen, Griff in einer Hand, Handrücken zeigt nach vorn.', 'Arm fast gestreckt nach vorn bis auf Schulterhöhe heben.', 'Langsam senken; Seite wechseln.']),
    _item('frontheben_kabel_einarmig_hammer', 'Einarmiges Frontheben am Kabel in Hammerhaltung', MuscleGroup.shoulders, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum tiefen Kabel stehen, Griff in einer Hand, Daumen zeigt nach vorn.', 'Arm fast gestreckt bis auf Schulterhöhe heben, der Daumen zeigt dabei nach oben.', 'Langsam senken; Seite wechseln.']),
    _item('frontheben_eine_kurzhantel', 'Frontheben mit einer Kurzhantel', MuscleGroup.shoulders, [], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Eine Kurzhantel mit beiden Händen vor den Oberschenkeln halten.', 'Mit fast gestreckten Armen bis auf Schulterhöhe heben.', 'Kontrolliert senken, Rumpf bleibt fest.']),
    _item('frontheben_sitzend', 'Frontheben mit Kurzhanteln sitzend', MuscleGroup.shoulders, [], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Aufrecht auf einer Bank sitzen, Hanteln neben den Oberschenkeln.', 'Abwechselnd oder gleichzeitig mit fast gestreckten Armen bis auf Schulterhöhe heben.', 'Langsam senken, ohne sich zurückzulehnen.']),
    _item('frontheben_hammer', 'Frontheben in Hammerhaltung', MuscleGroup.shoulders, [], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Aufrecht stehen, Hanteln vor den Oberschenkeln, Handflächen zeigen zueinander.', 'Abwechselnd oder gleichzeitig bis auf Schulterhöhe heben, Daumen zeigen nach oben.', 'Langsam senken.']),
    _item('frontheben_einarmig_hammer', 'Einarmiges Frontheben in Hammerhaltung', MuscleGroup.shoulders, [], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Eine Hantel neben dem Oberschenkel, Daumen zeigt nach vorn, freie Hand an der Hüfte.', 'Arm fast gestreckt bis auf Schulterhöhe heben, ohne zur Seite zu kippen.', 'Langsam senken; Seite wechseln.']),
    _item('frontheben_langhantel', 'Frontheben mit Langhantel', MuscleGroup.shoulders, [], [Equipment.barbell], 8, 12, compound: false, ['Aufrecht stehen, Stange schulterbreit im Obergriff vor den Oberschenkeln.', 'Mit fast gestreckten Armen bis auf Schulterhöhe heben.', 'Kontrolliert senken, kein Schwung aus dem Rücken.']),
    _item('frontheben_langhantel_sitzend', 'Frontheben mit Langhantel sitzend', MuscleGroup.shoulders, [], [Equipment.barbell], 8, 12, compound: false, ['Am Ende einer Bank sitzen, Stange im Obergriff auf den Oberschenkeln.', 'Mit fast gestreckten Armen bis auf Schulterhöhe heben.', 'Langsam zurück zu den Oberschenkeln, Oberkörper bleibt aufrecht.']),
    // Rotatoren
    _item('innenrotation_kabel', 'Innenrotation am Kabel stehend', MuscleGroup.shoulders, [MuscleGroup.chest], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Seitlich zum Kabel stehen, Griff auf Ellbogenhöhe mit der Hand näher am Kabel, Ellbogen 90° gebeugt am Körper.', 'Unterarm wie eine Tür zum Bauch drehen, der Ellbogen bleibt an der Seite.', 'Langsam zurückdrehen; Seite wechseln. Ein leichtes Gewicht genügt.']),
    _item('aussenrotation_kabel', 'Außenrotation am Kabel stehend', MuscleGroup.shoulders, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Seitlich zum Kabel stehen, Griff auf Ellbogenhöhe mit der Hand weiter weg vom Kabel, Ellbogen 90° gebeugt am Körper.', 'Unterarm nach außen drehen, der Ellbogen bleibt an der Seite.', 'Langsam zurückdrehen; Seite wechseln. Ein leichtes Gewicht genügt.']),
    // Schulterdrücken
    _item('arnold_press', 'Arnold Press', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.dumbbell], 8, 12, compound: true, ['Auf einer Bank sitzen, Hanteln vor den Schultern, Handflächen zeigen zum Körper.', 'Beim Hochdrücken die Hände nach außen drehen, oben zeigen die Handflächen nach vorn.', 'Auf dem Weg nach unten zurückdrehen.']),
    _item('arnold_press_stehend', 'Arnold Press stehend', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.dumbbell], 8, 12, compound: true, ['Aufrecht stehen, Hanteln vor den Schultern, Handflächen zum Körper, Bauch und Gesäß fest.', 'Beim Hochdrücken die Hände nach außen drehen.', 'Auf dem Weg nach unten zurückdrehen, ohne ins Hohlkreuz zu gehen.']),
    _item('arnold_press_einarmig', 'Einarmige Arnold Press', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.dumbbell], 8, 12, compound: true, ['Aufrecht an der Lehne sitzen, eine Hantel vor der Schulter, Handfläche zum Körper.', 'Beim Hochdrücken die Hand nach außen drehen.', 'Zurückdrehen und senken; Seite wechseln.']),
    _item('schulterdruecken_einarmig', 'Einarmiges Kurzhantel-Schulterdrücken', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.dumbbell], 8, 12, compound: true, ['Aufrecht an der Lehne sitzen, eine Hantel auf Schulterhöhe.', 'Senkrecht über den Kopf drücken, der Rumpf bleibt gerade.', 'Langsam senken; Seite wechseln.']),
    _item('schulterdruecken_einarmig_stehend', 'Einarmiges Kurzhantel-Schulterdrücken stehend', MuscleGroup.shoulders, [MuscleGroup.triceps, MuscleGroup.core], [Equipment.dumbbell], 8, 12, compound: true, ['Aufrecht stehen, eine Hantel auf Schulterhöhe, freie Hand an der Hüfte.', 'Über den Kopf drücken, ohne zur Seite zu kippen.', 'Langsam senken; Seite wechseln.']),
    _item('schulterdruecken_kettlebell_einarmig', 'Einarmiges Kettlebell-Schulterdrücken', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.kettlebell], 8, 12, compound: true, step: 2, ['Auf einer Bank sitzen, Kettlebell auf Schulterhöhe, die Kugel liegt außen am Unterarm.', 'Senkrecht über den Kopf drücken, das Handgelenk bleibt gerade.', 'Langsam senken; Seite wechseln.']),
    _item('schulterdruecken_landmine_einarmig_kniend', 'Einarmiges Landmine-Schulterdrücken kniend', MuscleGroup.shoulders, [MuscleGroup.chest, MuscleGroup.triceps], [Equipment.barbell], 8, 12, compound: true, ['Stange in einer Landmine oder einer Ecke fixieren, im Halbknien davor, Stangenende vor der Schulter.', 'Stange schräg nach oben und vorn drücken, bis der Arm gestreckt ist.', 'Langsam zurück zur Schulter; Seite wechseln.']),
    _item('schulterdruecken_landmine_einarmig', 'Einarmiges Landmine-Schulterdrücken stehend', MuscleGroup.shoulders, [MuscleGroup.chest, MuscleGroup.triceps], [Equipment.barbell], 8, 12, compound: true, ['Stange in einer Landmine oder einer Ecke fixieren, versetzt stehen, Stangenende vor der Schulter.', 'Stange schräg nach oben und vorn drücken, der Rumpf bleibt fest.', 'Langsam zurück zur Schulter; Seite wechseln.']),
    _item('schulterdruecken_landmine_kniend', 'Landmine-Schulterdrücken kniend', MuscleGroup.shoulders, [MuscleGroup.chest, MuscleGroup.triceps], [Equipment.barbell], 8, 12, compound: true, ['Stange in einer Landmine oder einer Ecke fixieren, kniend davor, Stangenende mit beiden Händen vor der Brust.', 'Stange schräg nach oben und vorn drücken, bis die Arme gestreckt sind.', 'Langsam zurück zur Brust.']),
    _item('schulterdruecken_landmine', 'Landmine-Schulterdrücken stehend', MuscleGroup.shoulders, [MuscleGroup.chest, MuscleGroup.triceps], [Equipment.barbell], 8, 12, compound: true, ['Stange in einer Landmine oder einer Ecke fixieren, Stangenende mit beiden Händen vor der Brust.', 'Stange schräg nach oben und vorn drücken, Bauch und Gesäß fest.', 'Langsam zurück zur Brust.']),
    _item('schulterdruecken_geraet', 'Schulterdrücken am Gerät', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.machine], 8, 12, compound: true, ['Sitz so einstellen, dass die Griffe auf Schulterhöhe sind, Rücken an der Lehne.', 'Griffe nach oben drücken, ohne die Ellbogen ganz durchzustrecken.', 'Langsam zurück bis auf Schulterhöhe.']),
    _item('schulterdruecken_multipresse', 'Schulterdrücken an der Multipresse', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.machine], 6, 10, compound: true, ['Bank fast senkrecht unter die Multipresse stellen, die Stange läuft vor dem Gesicht.', 'Stange entriegeln und nach oben drücken, der Rücken bleibt an der Lehne.', 'Kontrolliert bis knapp über die Schlüsselbeine senken.']),
    _item('schulterdruecken_multipresse_stehend', 'Schulterdrücken an der Multipresse stehend', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.machine], 6, 10, compound: true, ['Unter der Multipresse stehen, Stange auf Höhe der Schlüsselbeine, Füße hüftbreit.', 'Stange entriegeln und senkrecht nach oben drücken, Bauch und Gesäß fest.', 'Kontrolliert zurück bis knapp über die Schlüsselbeine.']),
    _item('nackendruecken_multipresse', 'Nackendrücken an der Multipresse', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.machine], 6, 10, compound: true, ['Bank fast senkrecht unter die Multipresse stellen, die Stange läuft hinter dem Kopf.', 'Stange entriegeln und nach oben drücken.', 'Nur so tief senken, wie es für die Schultern angenehm ist, etwa bis Ohrhöhe.']),
    _item('nackendruecken_multipresse_stehend', 'Nackendrücken an der Multipresse stehend', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.machine], 6, 10, compound: true, ['Unter der Multipresse stehen, Stange hinter dem Kopf auf Ohrhöhe.', 'Stange entriegeln und senkrecht nach oben drücken, der Rumpf bleibt fest.', 'Nur so tief senken, wie es für die Schultern angenehm ist.']),
    _item('schulterdruecken_sitzend', 'Schulterdrücken mit Langhantel sitzend', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.barbell], 6, 10, compound: true, ['Aufrecht auf einer Bank sitzen, Stange etwas breiter als schulterbreit vor den Schlüsselbeinen.', 'Senkrecht über den Kopf drücken, den Kopf dabei kurz zurücknehmen.', 'Kontrolliert zurück zu den Schlüsselbeinen.']),
    _item('nackendruecken', 'Nackendrücken mit Langhantel', MuscleGroup.shoulders, [MuscleGroup.triceps], [Equipment.barbell], 6, 10, compound: true, ['Aufrecht auf einer Bank sitzen, Stange breit gegriffen hinter dem Kopf.', 'Senkrecht nach oben drücken.', 'Nur so tief senken, wie es für die Schultern angenehm ist; bei Beschwerden lieber vor dem Kopf drücken.']),
    // Seitheben und hintere Schulter
    _item('seitheben_sitzend', 'Seitheben mit Kurzhanteln sitzend', MuscleGroup.shoulders, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Aufrecht auf einer Bank sitzen, Hanteln neben dem Körper, Arme minimal gebeugt.', 'Arme seitlich bis auf Schulterhöhe heben, die Ellbogen führen.', 'Langsam senken, ohne Schwung.']),
    _item('seitheben_kettlebell', 'Seitheben mit Kettlebells', MuscleGroup.shoulders, [], [Equipment.kettlebell], 10, 15, compound: false, step: 2, ['Aufrecht stehen, Kettlebells neben dem Körper, Arme minimal gebeugt.', 'Arme seitlich bis auf Schulterhöhe heben, die Kugel hängt unter der Hand.', 'Langsam senken, ohne Schwung.']),
    _item('seitheben_landmine', 'Seitheben mit Landmine', MuscleGroup.shoulders, [], [Equipment.barbell], 10, 15, compound: false, ['Seitlich neben dem Stangenende stehen und es mit der weiter entfernten Hand vor dem Körper greifen.', 'Arm in einem Bogen seitlich bis auf Schulterhöhe heben.', 'Langsam senken; Seite wechseln.']),
    _item('reverse_fly_kabel_gebeugt', 'Reverse Flyings am Kabel gebeugt', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Zwischen zwei tiefen Kabeln stehen, Griffe über Kreuz fassen, Oberkörper weit nach vorn neigen.', 'Arme seitlich öffnen, bis sie etwa waagerecht sind, Schulterblätter zusammen.', 'Langsam zurückführen, der Rücken bleibt gerade.']),
    _item('reverse_fly_liegend', 'Reverse Flyings liegend', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Bäuchlings auf einer Flachbank liegen, die Hanteln hängen neben der Bank.', 'Arme leicht gebeugt seitlich bis auf Höhe des Körpers heben.', 'Langsam senken, ohne den Kopf zu heben.']),
    _item('reverse_fly_geraet', 'Reverse Flyings am Gerät', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.machine], 10, 15, compound: false, ['Mit der Brust zum Polster sitzen, Griffe auf Schulterhöhe.', 'Arme mit leicht gebeugten Ellbogen weit nach hinten öffnen, Schulterblätter zusammen.', 'Langsam zurückführen, ohne die Gewichte abzulegen.']),
    // Beinübungen aus der GymBook-Liste (zweiter Teil vom 14.12.2026). Oberschenkel vorn
    _item('beinstrecken_einbeinig', 'Einbeiniges Beinstrecken', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Knie auf Höhe der Drehachse, Polster über dem Knöchel eines Beins.', 'Ein Bein strecken und kurz halten.', 'Langsam senken; Seite wechseln.']),
    _item('beinstrecken_kabel_einbeinig', 'Einbeiniges Beinstrecken am Kabel', MuscleGroup.legs, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, percent: 5, ['Mit dem Rücken zum tiefen Kabel auf einer Bank sitzen, Fußschlaufe an einem Knöchel.', 'Das Bein nach vorn strecken, bis es gerade ist.', 'Langsam beugen; Seite wechseln.']),
    _item('beinpresse_45', 'Beinpresse 45°', MuscleGroup.legs, [], [Equipment.machine], 6, 12, compound: true, step: 5, percent: 5, ['Rücken und Gesäß an der schrägen Lehne, Füße schulterbreit mittig auf der Platte.', 'Schlitten entriegeln und senken, bis die Knie etwa 90° gebeugt sind; das Gesäß bleibt am Polster.', 'Kräftig hochdrücken, ohne die Knie ganz durchzustrecken.']),
    _item('beinpresse_45_einbeinig', 'Einbeinige Beinpresse 45°', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['An der schrägen Beinpresse einen Fuß mittig auf die Platte stellen.', 'Schlitten kontrolliert senken, das Knie zeigt über den Fuß.', 'Hochdrücken, ohne das Knie durchzustrecken; Seite wechseln.']),
    _item('beinpresse_einbeinig', 'Einbeinige Beinpresse sitzend', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['An der sitzenden Beinpresse einen Fuß mittig auf die Platte stellen, Rücken an der Lehne.', 'Kontrolliert beugen, bis das Knie etwa 90° gebeugt ist.', 'Wegdrücken, ohne das Knie durchzustrecken; Seite wechseln.']),
    _item('sissy_squat', 'Sissy-Kniebeuge', MuscleGroup.legs, [], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Aufrecht stehen, mit einer Hand festhalten, auf die Fußballen gehen.', 'Knie nach vorn schieben und den Körper als gerade Linie von den Knien bis zum Kopf nach hinten neigen.', 'Nur so tief, wie es für die Knie angenehm ist, dann mit den Oberschenkeln zurück nach oben.']),
    _item('sissy_squat_kniend', 'Sissy-Kniebeuge kniend', MuscleGroup.legs, [], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Aufrecht auf einer weichen Unterlage knien, Hüfte gestreckt.', 'Den geraden Körper langsam nach hinten Richtung Fersen neigen.', 'Mit den Oberschenkeln zurück in die aufrechte Haltung ziehen.']),
    _item('sissy_squat_scheibe', 'Sissy-Kniebeuge mit Hantelscheibe', MuscleGroup.legs, [], [Equipment.barbell, Equipment.dumbbell], 8, 12, compound: false, percent: 5, ['Eine Hantelscheibe vor der Brust halten, auf die Fußballen gehen, wenn nötig die Füße fixieren.', 'Knie nach vorn schieben, Körper von den Knien bis zum Kopf gerade nach hinten neigen.', 'Nur so tief wie angenehm, dann mit den Oberschenkeln nach oben.']),
    _item('kniebeuge_breit', 'Kniebeuge mit breitem Stand', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, percent: 5, ['Stange auf dem oberen Rücken, Füße deutlich breiter als schulterbreit, Zehen nach außen.', 'Hüfte nach hinten und unten, Knie zeigen in Richtung der Zehen.', 'So tief wie sauber möglich, dann kraftvoll aufstehen.']),
    _item('belt_squat', 'Sumo-Kniebeuge mit Gürtel am Gerät', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Gürtel um die Hüfte am Gerät einhängen, Füße breit, Zehen nach außen.', 'Hüfte gerade nach unten senken, Oberkörper aufrecht, Knie über den Zehen.', 'Über die Fersen aufstehen; der Rücken trägt kein Gewicht.']),
    _item('halbe_burpees', 'Halbe Burpees', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Aus dem Stand in die Hocke gehen und die Hände vor den Füßen aufsetzen.', 'Beine nach hinten in den Stütz springen und gleich wieder zu den Händen zurück.', 'Aufrichten und zügig wiederholen, Rumpf im Stütz fest.']),
    _item('sternspruenge', 'Sternsprünge', MuscleGroup.legs, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: true, ['Aus dem schulterbreiten Stand in eine halbe Hocke gehen, Arme vor dem Körper.', 'Explosiv hochspringen und Arme und Beine in der Luft zu einem X spreizen.', 'Beine wieder schließen und weich in der halben Hocke landen.']),
    // Adduktoren und Oberschenkel hinten
    _item('adduktoren_geraet', 'Adduktoren am Gerät', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Sitzen, Polster innen an den Knien, Rücken an der Lehne.', 'Beine gegen den Widerstand zusammendrücken.', 'Langsam öffnen, bis die Innenseite der Oberschenkel gedehnt ist.']),
    _item('adduktoren_kabel', 'Adduktoren am Kabel', MuscleGroup.legs, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, percent: 5, ['Seitlich zum tiefen Kabel stehen, Fußschlaufe am kabelnahen Knöchel, festhalten.', 'Das Bein vor dem Standbein vorbei zur anderen Seite ziehen.', 'Langsam zurückführen; Seite wechseln.']),
    _item('good_morning_multipresse', 'Good Mornings an der Multipresse', MuscleGroup.legs, [MuscleGroup.back], [Equipment.machine], 8, 12, compound: true, percent: 5, ['Stange der Multipresse auf dem oberen Rücken, Füße hüftbreit, Knie leicht gebeugt.', 'Mit geradem Rücken die Hüfte nach hinten schieben, bis die Oberschenkelrückseite gedehnt ist.', 'Hüfte nach vorn bringen und aufrichten.']),
    _item('good_morning', 'Good Mornings mit Langhantel', MuscleGroup.legs, [MuscleGroup.back], [Equipment.barbell], 8, 12, compound: true, percent: 5, ['Stange auf dem oberen Rücken, Füße hüftbreit, Knie leicht gebeugt.', 'Mit geradem Rücken die Hüfte weit nach hinten schieben, Oberkörper neigt sich nach vorn.', 'Bei Dehnung der Oberschenkelrückseite die Hüfte nach vorn bringen und aufrichten.']),
    _item('good_morning_sitzend', 'Good Mornings mit Langhantel sitzend', MuscleGroup.legs, [MuscleGroup.back], [Equipment.barbell], 8, 12, compound: true, percent: 5, ['Auf einer Bank sitzen, Stange auf dem oberen Rücken, Beine gegrätscht.', 'Mit geradem Rücken den Oberkörper aus der Hüfte nach vorn neigen.', 'Kontrolliert aufrichten, ohne den Rücken zu runden.']),
    _item('beinbeugen_liegend', 'Beinbeugen liegend', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: false, percent: 5, ['Bäuchlings auf das Gerät legen, Knie knapp über der Polsterkante, Polster über den Fersen.', 'Beine gegen den Widerstand beugen, die Hüfte bleibt am Polster.', 'Kontrolliert strecken.']),
    _item('beinbeugen_stehend', 'Beinbeugen stehend', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: false, percent: 5, ['Am Gerät stehen, Oberschenkel am Polster, Rolle über der Ferse eines Beins.', 'Ferse zum Gesäß beugen, die Hüfte bleibt ruhig.', 'Langsam strecken; Seite wechseln.']),
    _item('beinbeugen_kabel', 'Beinbeugen am Kabel stehend', MuscleGroup.legs, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, percent: 5, ['Mit dem Gesicht zum tiefen Kabel stehen, Fußschlaufe an einem Knöchel, festhalten.', 'Ferse zum Gesäß beugen, das Knie bleibt unter der Hüfte.', 'Langsam strecken; Seite wechseln.']),
    _item('beinbeugen_liegend_einbeinig', 'Einbeiniges Beinbeugen liegend', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: false, percent: 5, ['Bäuchlings auf das Gerät legen, Polster über der Ferse eines Beins.', 'Ein Bein gegen den Widerstand beugen, die Hüfte bleibt am Polster.', 'Kontrolliert strecken; Seite wechseln.']),
    _item('beinbeugen_einbeinig', 'Einbeiniges Beinbeugen sitzend', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: false, percent: 5, ['Am Gerät sitzen, Oberschenkel fixiert, Polster knapp über der Ferse eines Beins.', 'Das Bein gegen den Widerstand beugen.', 'Kontrolliert strecken; Seite wechseln.']),
    _item('nordic_curl', 'Nordisches Beinbeugen', MuscleGroup.legs, [], [Equipment.bodyweight], 4, 8, tracking: ExerciseTracking.reps, compound: false, ['Aufrecht knien, Fersen fixiert (Spezialbank, Partner oder Polster), Körper gerade.', 'Den geraden Körper so langsam wie möglich nach vorn sinken lassen.', 'Mit den Händen abfangen und mit der Oberschenkelrückseite zurückziehen. Leichter: mit Band.']),
    // Waden
    _item('wadenheben_einbeinig', 'Einbeiniges Wadenheben stehend', MuscleGroup.legs, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Auf einem Fußballen an einer Stufe stehen, festhalten, Ferse frei.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Wade gedehnt ist; Seite wechseln.']),
    _item('wadenheben_multipresse_einbeinig', 'Einbeiniges Wadenheben an der Multipresse', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Stange der Multipresse auf dem oberen Rücken, ein Fußballen auf einer Erhöhung.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Wade gedehnt ist; Seite wechseln.']),
    _item('wadenheben_kurzhantel_einbeinig', 'Einbeiniges Wadenheben mit Kurzhantel', MuscleGroup.legs, [], [Equipment.dumbbell], 10, 15, compound: false, percent: 5, ['Hantel auf der Seite des Standbeins, Fußballen auf einer Stufe, mit der freien Hand festhalten.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Wade gedehnt ist; Seite wechseln.']),
    _item('wadenheben_koerpergewicht', 'Wadenheben mit Körpergewicht', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: false, ['Mit beiden Fußballen auf einer Stufe stehen, Fersen frei, leicht festhalten.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('wadenheben_gebeugt', 'Wadenheben am Gerät gebeugt', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Oberkörper nach vorn geneigt, Polster auf der Hüfte, Fußballen auf der Kante.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('wadenheben_sitzend', 'Wadenheben am Gerät sitzend', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Sitzen, Polster auf den Oberschenkeln knapp vor den Knien, Fußballen auf der Kante.', 'Fersen so hoch wie möglich heben.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('wadenheben_multipresse', 'Wadenheben an der Multipresse', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Stange der Multipresse auf dem oberen Rücken, Fußballen auf einer Erhöhung.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('wadenheben_kurzhantel_sitzend', 'Wadenheben mit Kurzhanteln sitzend', MuscleGroup.legs, [], [Equipment.dumbbell], 10, 15, compound: false, percent: 5, ['Auf einer Bank sitzen, Fußballen auf einer Scheibe, Hanteln auf den Oberschenkeln knapp vor den Knien.', 'Fersen so hoch wie möglich heben.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('wadenheben_langhantel_sitzend', 'Wadenheben mit Langhantel sitzend', MuscleGroup.legs, [], [Equipment.barbell], 10, 15, compound: false, percent: 5, ['Auf einer Bank sitzen, Fußballen auf einer Scheibe, Stange auf den Oberschenkeln knapp vor den Knien.', 'Fersen so hoch wie möglich heben.', 'Langsam senken, bis die Waden gedehnt sind.']),
    _item('wadenheben_langhantel', 'Wadenheben mit Langhantel stehend', MuscleGroup.legs, [], [Equipment.barbell], 10, 15, compound: false, percent: 5, ['Stange auf dem oberen Rücken, Füße hüftbreit, wenn möglich Fußballen auf einer Scheibe.', 'So hoch wie möglich auf die Zehen.', 'Langsam senken, ohne das Gleichgewicht zu verlieren.']),
    _item('wadenpresse', 'Wadenpresse', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, step: 5, percent: 5, ['An der Beinpresse die Fußballen auf die untere Kante der Platte stellen, Beine fast gestreckt.', 'Platte nur mit den Füßen wegdrücken, so weit es geht.', 'Langsam zurück, bis die Waden gedehnt sind.']),
    // Gesäß und Kniebeugen aus der GymBook-Liste (dritter Teil vom 14.12.2026)
    _item('abduktoren_liegend', 'Abduktoren liegend', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: false, ['Auf der Seite liegen, Kopf auf dem unteren Arm, Beine gestreckt übereinander.', 'Das obere Bein gestreckt nach oben heben, die Zehen zeigen nach vorn.', 'Langsam senken, ohne das Bein abzulegen; Seite wechseln.']),
    _item('abduktoren_geraet', 'Abduktoren am Gerät sitzend', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Sitzen, Polster außen an den Knien, Rücken an der Lehne.', 'Beine gegen den Widerstand nach außen drücken.', 'Langsam zurückführen, ohne das Gewicht abzulegen.']),
    _item('abduktoren_geraet_stehend', 'Abduktoren am Gerät stehend', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Seitlich am Gerät stehen, Polster außen am Oberschenkel des äußeren Beins, festhalten.', 'Das Bein gestreckt zur Seite drücken, der Oberkörper bleibt aufrecht.', 'Langsam zurückführen; Seite wechseln.']),
    _item('abduktoren_kabel', 'Abduktoren am Kabel', MuscleGroup.legs, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, percent: 5, ['Seitlich zum tiefen Kabel stehen, Fußschlaufe am kabelfernen Knöchel, festhalten.', 'Das Bein gestreckt vom Kabel weg zur Seite führen.', 'Langsam zurückführen; Seite wechseln.']),
    _item('hueftstoss_koerpergewicht', 'Hüftstoß mit Körpergewicht', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: true, ['Oberer Rücken an der Bank, Füße hüftbreit aufgestellt.', 'Hüfte hochdrücken, bis Oberkörper und Oberschenkel eine Linie bilden.', 'Gesäß oben kurz anspannen, langsam senken.']),
    _item('hueftstoss_ball', 'Hüftstoß auf dem Gymnastikball', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: true, ['Schultern und oberen Rücken auf den Ball legen, Füße hüftbreit aufgestellt.', 'Hüfte hochdrücken, bis der Körper von den Schultern bis zu den Knien eine Linie bildet.', 'Gesäß oben anspannen und kontrolliert senken; der Ball bleibt ruhig.']),
    _item('hueftstoss_geraet', 'Hüftstoß am Gerät', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Oberer Rücken am Polster, Gurt oder Polster über der Hüfte, Füße hüftbreit.', 'Hüfte hochdrücken, bis Oberkörper und Oberschenkel eine Linie bilden.', 'Gesäß oben anspannen, langsam senken.']),
    _item('hueftstoss_multipresse', 'Hüftstoß an der Multipresse', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Oberer Rücken an der Bank, die Stange der Multipresse gepolstert auf der Hüfte.', 'Stange entriegeln und die Hüfte hochdrücken, bis Oberkörper und Oberschenkel eine Linie bilden.', 'Gesäß oben anspannen, langsam senken.']),
    _item('hueftstoss_kurzhantel', 'Hüftstoß mit Kurzhantel', MuscleGroup.legs, [], [Equipment.dumbbell], 10, 15, compound: true, percent: 5, ['Oberer Rücken an der Bank, eine Kurzhantel quer auf der Hüfte festhalten.', 'Hüfte hochdrücken, bis Oberkörper und Oberschenkel eine Linie bilden.', 'Gesäß oben anspannen, langsam senken.']),
    _item('beckenheben', 'Beckenheben', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: true, ['Auf dem Rücken liegen, Knie gebeugt, Füße hüftbreit nah am Gesäß.', 'Hüfte hochdrücken, bis Schultern, Hüfte und Knie eine Linie bilden.', 'Gesäß oben kurz anspannen, langsam senken.']),
    _item('beckenheben_bank', 'Beckenheben mit Füßen auf der Bank', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: true, ['Auf dem Rücken vor der Bank liegen, Fersen auf der Bankkante, Knie gebeugt.', 'Hüfte hochdrücken, bis Schultern, Hüfte und Knie eine Linie bilden.', 'Langsam senken, ohne das Gesäß abzulegen.']),
    _item('beckenheben_kurzhantel', 'Beckenheben mit Kurzhantel', MuscleGroup.legs, [], [Equipment.dumbbell], 10, 15, compound: true, percent: 5, ['Auf dem Rücken liegen, Knie gebeugt, eine Kurzhantel quer auf der Hüfte festhalten.', 'Hüfte hochdrücken, bis Schultern, Hüfte und Knie eine Linie bilden.', 'Gesäß oben anspannen, langsam senken.']),
    _item('beckenheben_langhantel', 'Beckenheben mit Langhantel', MuscleGroup.legs, [], [Equipment.barbell], 8, 12, compound: true, percent: 5, ['Auf dem Rücken liegen, Knie gebeugt, die Stange gepolstert über der Hüfte.', 'Hüfte hochdrücken, bis Schultern, Hüfte und Knie eine Linie bilden.', 'Gesäß oben anspannen, langsam senken.']),
    _item('beckenheben_langhantel_bank', 'Beckenheben mit Langhantel, Füße auf der Bank', MuscleGroup.legs, [], [Equipment.barbell], 8, 12, compound: true, percent: 5, ['Auf dem Rücken vor der Bank liegen, Fersen auf der Bankkante, die Stange gepolstert über der Hüfte.', 'Hüfte hochdrücken, bis Schultern, Hüfte und Knie eine Linie bilden.', 'Langsam senken, ohne das Gesäß abzulegen.']),
    _item('hueftstrecken', 'Hüftstrecken im Vierfüßlerstand', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: false, ['Im Vierfüßlerstand, Hände unter den Schultern, Knie unter der Hüfte.', 'Ein Bein gestreckt nach hinten bis auf Hüfthöhe heben, der Rücken bleibt gerade.', 'Langsam senken; Seite wechseln.']),
    _item('hueftstrecken_geraet', 'Hüftstrecken am Gerät', MuscleGroup.legs, [], [Equipment.machine], 10, 15, compound: false, percent: 5, ['Mit dem Oberkörper auf dem Polster, ein Fuß an der Platte.', 'Das Bein kraftvoll nach hinten strecken, bis die Hüfte gestreckt ist; kein Hohlkreuz.', 'Langsam zurückführen; Seite wechseln.']),
    _item('hueftstrecken_kabel', 'Hüftstrecken am Kabel', MuscleGroup.legs, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, percent: 5, ['Mit dem Gesicht zum tiefen Kabel stehen, Fußschlaufe an einem Knöchel, festhalten.', 'Das Bein gestreckt nach hinten führen, der Oberkörper bleibt ruhig.', 'Langsam zurückführen; Seite wechseln.']),
    _item('hueftstrecken_bank', 'Hüftstrecken an der Bank', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: false, ['Mit beiden Händen und einem Knie auf der Bank abstützen.', 'Das freie Bein gestreckt nach hinten bis auf Hüfthöhe heben.', 'Langsam senken; Seite wechseln.']),
    _item('hueftstrecken_gebeugt', 'Hüftstrecken mit gebeugtem Knie', MuscleGroup.legs, [], [Equipment.bodyweight], 12, 20, tracking: ExerciseTracking.reps, compound: false, ['Im Vierfüßlerstand, Hände unter den Schultern, Knie unter der Hüfte.', 'Ein Bein mit rechtwinklig gebeugtem Knie nach oben drücken, die Fußsohle zeigt zur Decke.', 'Langsam senken; Seite wechseln.']),
    _item('reverse_flutter_kicks', 'Reverse Flutter Kicks an der Bank', MuscleGroup.legs, [], [Equipment.bodyweight], 20, 30, tracking: ExerciseTracking.reps, compound: false, ['Bäuchlings auf der Bank, die Hüfte an der Kante, mit den Händen an der Bank festhalten.', 'Die Beine gestreckt auf Hüfthöhe heben und abwechselnd kurz auf und ab bewegen.', 'Rumpf fest, kein Schwung aus dem Oberkörper.']),
    _item('seitliche_ausfallschritte', 'Seitliche Ausfallschritte', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: true, ['Aufrecht stehen, Füße zusammen.', 'Einen großen Schritt zur Seite machen und die Hüfte über dem Schrittbein nach hinten unten senken; das andere Bein bleibt gestreckt.', 'Über die Ferse zurückdrücken; Seite wechseln.']),
    _item('step_ups', 'Step-ups', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: true, ['Vor einer Bank stehen und einen Fuß ganz auf die Bank stellen.', 'Über das vordere Bein auf die Bank steigen, ohne mit dem hinteren Fuß abzudrücken.', 'Kontrolliert zurücksteigen; Seite wechseln.']),
    _item('ausfallschritt_koerpergewicht', 'Ausfallschritte mit Körpergewicht', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: true, ['Aufrecht stehen, Hände an der Hüfte, großer Schritt nach vorn.', 'Hinteres Knie Richtung Boden senken, vorderes Knie über dem Fuß.', 'Über die vordere Ferse zurückdrücken; Seite wechseln.']),
    _item('ausfallschritt_kettlebell', 'Ausfallschritte mit Kettlebells', MuscleGroup.legs, [MuscleGroup.core], [Equipment.kettlebell], 8, 12, compound: true, step: 4, percent: 5, ['Je eine Kettlebell seitlich in den Händen, großer Schritt nach vorn.', 'Hinteres Knie Richtung Boden senken, Oberkörper aufrecht.', 'Über die vordere Ferse zurückdrücken; Seite wechseln.']),
    _item('ausfallschritt_langhantel', 'Ausfallschritte mit Langhantel', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, percent: 5, ['Stange auf dem oberen Rücken, großer Schritt nach vorn.', 'Hinteres Knie Richtung Boden senken, Oberkörper aufrecht.', 'Über die vordere Ferse zurückdrücken; Seite wechseln.']),
    _item('kniebeuge_eine_kurzhantel', 'Kniebeuge mit einer Kurzhantel', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell], 8, 12, compound: true, percent: 5, ['Eine Kurzhantel mit beiden Händen zwischen den Beinen hängen lassen, Füße etwas breiter als schulterbreit.', 'Hüfte nach hinten und unten senken, Rücken gerade, die Arme bleiben locker gestreckt.', 'Über die Fersen aufstehen.']),
    _item('goblet_squat_kettlebell', 'Goblet Squat mit Kettlebell', MuscleGroup.legs, [MuscleGroup.core], [Equipment.kettlebell], 8, 12, compound: true, step: 4, ['Kettlebell an den Griffen vor der Brust halten, Füße schulterbreit.', 'Tief in die Hocke gehen, Ellbogen zwischen den Knien.', 'Aufrecht aufstehen.']),
    _item('kniebeuge_koerpergewicht', 'Kniebeuge mit Körpergewicht', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 15, 25, tracking: ExerciseTracking.reps, compound: true, ['Füße schulterbreit, Arme vor dem Körper.', 'Hüfte nach hinten und unten, Knie folgen den Zehen, Fersen bleiben am Boden.', 'So tief wie sauber möglich, dann aufstehen.']),
    _item('kniebeuge_multipresse', 'Kniebeuge an der Multipresse', MuscleGroup.legs, [], [Equipment.machine], 6, 12, compound: true, step: 5, percent: 5, ['Stange der Multipresse auf dem oberen Rücken, Füße etwas vor der Stange.', 'Hüfte nach hinten und unten senken, Knie folgen den Zehen.', 'Kraftvoll aufstehen und die Stange oben wieder einhaken.']),
    _item('kniebeuge_kurzhanteln', 'Kniebeuge mit Kurzhanteln', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell], 8, 12, compound: true, percent: 5, ['Je eine Kurzhantel seitlich neben dem Körper, Füße schulterbreit.', 'Hüfte nach hinten und unten senken, Rücken gerade, die Arme hängen locker.', 'Über die Fersen aufstehen.']),
    _item('frontkniebeuge_kurzhanteln', 'Frontkniebeuge mit Kurzhanteln', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell], 8, 12, compound: true, percent: 5, ['Die Kurzhanteln vorn auf den Schultern ablegen, Ellbogen nach vorn.', 'Mit aufrechtem Oberkörper tief in die Hocke gehen.', 'Über die ganze Fußsohle aufstehen.']),
    _item('kniebeuge_kurzhanteln_bank', 'Kniebeuge mit Kurzhanteln auf die Bank', MuscleGroup.legs, [MuscleGroup.core], [Equipment.dumbbell], 8, 12, compound: true, percent: 5, ['Mit dem Rücken zur Bank stehen, je eine Kurzhantel seitlich neben dem Körper.', 'Hüfte nach hinten senken, bis das Gesäß die Bank kurz berührt.', 'Ohne Schwung über die Fersen aufstehen.']),
    _item('frontkniebeuge', 'Frontkniebeuge', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 5, 8, compound: true, percent: 5, ['Stange vorn auf den Schultern, Ellbogen hoch nach vorn.', 'Mit aufrechtem Oberkörper tief in die Hocke gehen.', 'Über die ganze Fußsohle kraftvoll aufstehen.']),
    _item('kniebeuge_bank', 'Kniebeuge mit Langhantel auf die Bank', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, percent: 5, ['Stange auf dem oberen Rücken, mit dem Rücken zur Bank stehen.', 'Hüfte nach hinten senken, bis das Gesäß die Bank kurz berührt.', 'Ohne Schwung kraftvoll aufstehen.']),
    _item('zercher_kabel', 'Zercher-Kniebeuge am Kabel', MuscleGroup.legs, [MuscleGroup.core], [Equipment.cable], 8, 12, compound: true, percent: 5, ['Mit dem Gesicht zum tiefen Kabel, die Stange in den Ellbogenbeugen vor dem Körper halten.', 'Mit aufrechtem Oberkörper tief in die Hocke gehen.', 'Über die ganze Fußsohle aufstehen.']),
    _item('zercher_multipresse', 'Zercher-Kniebeuge an der Multipresse', MuscleGroup.legs, [MuscleGroup.core], [Equipment.machine], 6, 10, compound: true, step: 5, percent: 5, ['Die Stange der Multipresse in den Ellbogenbeugen vor dem Körper halten.', 'Stange entriegeln und mit aufrechtem Oberkörper tief in die Hocke gehen.', 'Über die ganze Fußsohle aufstehen und die Stange oben einhaken.']),
    _item('zercher', 'Zercher-Kniebeuge mit Langhantel', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, percent: 5, ['Die Stange in den Ellbogenbeugen vor dem Körper halten, Füße schulterbreit.', 'Mit aufrechtem Oberkörper tief in die Hocke gehen.', 'Über die ganze Fußsohle kraftvoll aufstehen.']),
    _item('pistol_squat', 'Pistolenkniebeuge', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 5, 10, tracking: ExerciseTracking.reps, compound: true, ['Auf einem Bein stehen, das andere Bein gestreckt nach vorn, Arme nach vorn.', 'Auf dem Standbein so tief wie möglich in die Hocke gehen, die Ferse bleibt am Boden.', 'Ohne Absetzen wieder aufstehen; Seite wechseln.']),
    _item('pistol_squat_kettlebell', 'Pistolenkniebeuge mit Kettlebell', MuscleGroup.legs, [MuscleGroup.core], [Equipment.kettlebell], 5, 10, compound: true, step: 4, ['Kettlebell vor der Brust halten, auf einem Bein stehen, das andere Bein gestreckt nach vorn.', 'Auf dem Standbein so tief wie möglich in die Hocke gehen, die Ferse bleibt am Boden.', 'Ohne Absetzen wieder aufstehen; Seite wechseln.']),
    _item('bulgarische_kniebeuge_koerpergewicht', 'Bulgarische Kniebeuge mit Körpergewicht', MuscleGroup.legs, [MuscleGroup.core], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: true, ['Hinterer Fuß auf der Bank, vorderer Fuß weit genug vorn, Hände an der Hüfte.', 'Senkrecht nach unten gehen, bis der vordere Oberschenkel etwa waagerecht ist.', 'Über die vordere Ferse hochdrücken; Seite wechseln.']),
    _item('bulgarische_kniebeuge_guertel', 'Bulgarische Kniebeuge mit Gürtel am Gerät', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Gürtel um die Hüfte am Gerät einhängen, den hinteren Fuß auf die Bank legen.', 'Senkrecht nach unten gehen, bis der vordere Oberschenkel etwa waagerecht ist.', 'Über die vordere Ferse hochdrücken; Seite wechseln.']),
    _item('bulgarische_kniebeuge_langhantel', 'Bulgarische Kniebeuge mit Langhantel', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, percent: 5, ['Stange auf dem oberen Rücken, den hinteren Fuß auf die Bank legen.', 'Senkrecht nach unten gehen, bis der vordere Oberschenkel etwa waagerecht ist.', 'Über die vordere Ferse hochdrücken; Seite wechseln.']),
    _item('bulgarische_zercher', 'Bulgarische Zercher-Kniebeuge mit Langhantel', MuscleGroup.legs, [MuscleGroup.core], [Equipment.barbell], 6, 10, compound: true, percent: 5, ['Die Stange in den Ellbogenbeugen vor dem Körper halten, den hinteren Fuß auf die Bank legen.', 'Mit aufrechtem Oberkörper senkrecht nach unten gehen.', 'Über die vordere Ferse hochdrücken; Seite wechseln.']),
    _item('hackenschmidt', 'Hackenschmidt-Kniebeuge am Gerät', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Rücken und Schultern an den Polstern, Füße schulterbreit mittig auf der Platte.', 'Kontrolliert tief beugen, die Knie folgen den Zehen.', 'Kraftvoll hochdrücken, ohne die Knie ganz durchzustrecken.']),
    _item('hackenschmidt_landmine', 'Hackenschmidt-Kniebeuge mit Landmine', MuscleGroup.legs, [], [Equipment.barbell], 8, 12, compound: true, percent: 5, ['Mit dem Rücken zur Landmine stehen, das Stangenende mit beiden Händen auf dem oberen Rücken halten, Füße etwas vor dem Körper.', 'In die Stange lehnen und tief in die Hocke gehen.', 'Über die ganze Fußsohle aufstehen.']),
    _item('kniebeuge_guertel', 'Kniebeuge mit Gürtel am Gerät', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Gürtel um die Hüfte am Gerät einhängen, Füße schulterbreit.', 'Hüfte gerade nach unten senken, Oberkörper aufrecht, Knie folgen den Zehen.', 'Über die ganze Fußsohle aufstehen; der Rücken trägt kein Gewicht.']),
    _item('pendel_kniebeuge', 'Pendel-Kniebeuge am Gerät', MuscleGroup.legs, [], [Equipment.machine], 8, 12, compound: true, step: 5, percent: 5, ['Schultern unter die Polster, Rücken an die Lehne, Füße mittig auf der Platte.', 'Kontrolliert tief beugen, das Pendel schwingt nach hinten unten.', 'Kraftvoll hochdrücken, ohne die Knie ganz durchzustrecken.']),
    _item('wandsitz', 'Wandsitz', MuscleGroup.legs, [], [Equipment.bodyweight], 30, 60, tracking: ExerciseTracking.time, compound: false, ['Mit dem Rücken an die Wand lehnen, Füße etwa einen Schritt vor der Wand.', 'An der Wand hinuntergleiten, bis die Oberschenkel waagerecht und die Knie etwa 90° gebeugt sind.', 'Position halten und ruhig weiteratmen.']),
    // Für Übungen aus dem Garmin-Katalog gelten dessen Sprünge, damit sich die Progression nicht ändert.
  ]);
  // dart format on

  static final Map<String, ExerciseInfo> byID = () {
    final result = <String, ExerciseInfo>{};
    for (final item in all) {
      result.putIfAbsent(item.id, () => item);
    }
    return result;
  }();

  /// Übung zur ID: Bibliothek, dann eigene Übungen, dann Garmin-Katalog.
  static ExerciseInfo? info(String id, {List<ExerciseInfo> custom = const []}) {
    if (byID[id] case final known?) return known;
    for (final own in custom) {
      if (own.id == id) return own;
    }
    final rule = ExerciseCatalog.rulesByID[id];
    if (rule == null) return null;
    return ExerciseInfo(
      id: rule.id,
      name: rule.name,
      group: rule.group,
      equipment: const [],
      compound: rule.compound,
      lowerReps: rule.reps.lower,
      upperReps: rule.reps.upper,
      step: rule.step,
      percent: rule.percent,
    );
  }

  /// Regel für die Progression: Garmin-Katalog bevorzugt (gleiche Werte wie bisher), sonst Bibliothek.
  static ExerciseRule rule(String id, {required String name, List<ExerciseInfo> custom = const []}) {
    if (ExerciseCatalog.rulesByID[id] case final rule?) return rule;
    if (info(id, custom: custom) case final info?) return info.rule;
    return ExerciseRule.fallback(name: name);
  }

  /// Weitere Namen je Übung (aus GymBook, klein geschrieben), damit die Suche auch die gewohnten Namen findet.
  static final Map<String, List<String>> otherNames = () {
    final result = <String, List<String>>{};
    for (final MapEntry(key: name, value: id) in GymBookImport.mapping.entries) {
      result.putIfAbsent(id, () => []).add(name.toLowerCase());
    }
    return result;
  }();

  /// Suche über Name, Muskel und weitere Namen (GymBook), nach Muskelgruppe sortiert.
  static List<ExerciseInfo> search(String text, {List<ExerciseInfo> custom = const [], Set<Equipment>? available}) {
    final query = text.trim().toLowerCase();
    return [...all, ...custom]
        .where(
          (item) =>
              (available == null || item.isAvailable(available)) &&
              (query.isEmpty ||
                  item.name.toLowerCase().contains(query) ||
                  item.group.rawValue.toLowerCase().contains(query) ||
                  (otherNames[item.id]?.any((name) => name.contains(query)) ?? false)),
        )
        .toList();
  }

  static ExerciseInfo _item(
    String id,
    String name,
    MuscleGroup group,
    List<MuscleGroup> secondary,
    List<Equipment> equipment,
    int lower,
    int upper,
    List<String> instructions, {
    ExerciseTracking tracking = ExerciseTracking.weightReps,
    required bool compound,
    double? step,
    double? percent,
  }) {
    // Für Übungen aus dem Garmin-Katalog gelten dessen Sprünge, damit sich die Progression nicht ändert.
    final catalog = ExerciseCatalog.rulesByID[id];
    return ExerciseInfo(
      id: id,
      name: name,
      group: group,
      secondary: secondary,
      equipment: equipment,
      tracking: tracking,
      compound: compound,
      lowerReps: lower,
      upperReps: upper,
      step: step ?? catalog?.step ?? 2.5,
      percent: percent ?? catalog?.percent ?? 2.5,
      instructions: instructions,
    );
  }
}
