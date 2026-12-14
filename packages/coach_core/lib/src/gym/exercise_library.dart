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
    // Bauch, Unterarme, Arme, Rücken, Brust und Schultern aus der GymBook-Liste (vierter Teil vom 14.12.2026)
    // Bauch
    _item('rumpfdrehung_geraet', 'Rumpfdrehung am Gerät', MuscleGroup.core, [], [Equipment.machine], 10, 15, compound: false, ['Aufrecht in das Gerät setzen, Beine fixieren, Oberkörper an den Polstern.', 'Den Oberkörper gegen den Widerstand zur Seite drehen, die Hüfte bleibt ruhig.', 'Langsam zurückdrehen; nach dem Satz die Seite wechseln.']),
    _item('rumpfdrehung_landmine', 'Rumpfdrehung mit Landmine', MuscleGroup.core, [MuscleGroup.shoulders], [Equipment.barbell], 8, 12, compound: false, ['Das Ende der Landmine-Stange mit beiden Händen vor der Brust fassen, Arme gestreckt.', 'Die Stange in einem Bogen zur einen Hüfte führen, Rumpf und Füße drehen mit.', 'Über die Mitte zur anderen Seite schwenken, ohne die Arme zu beugen.']),
    _item('russische_drehungen', 'Russische Drehungen', MuscleGroup.core, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Auf den Boden setzen, Knie gebeugt, Oberkörper leicht nach hinten gelehnt.', 'Die Hände vor der Brust zusammen und den Oberkörper abwechselnd nach links und rechts drehen.', 'Rücken gerade halten; für mehr Anspruch die Füße anheben.']),
    _item('russische_drehungen_kettlebell', 'Russische Drehungen mit Kettlebell', MuscleGroup.core, [], [Equipment.kettlebell], 10, 15, compound: false, step: 4, ['Auf den Boden setzen, Knie gebeugt, die Kettlebell mit beiden Händen vor dem Bauch halten.', 'Oberkörper leicht zurücklehnen und die Kettlebell abwechselnd neben die Hüften führen.', 'Langsam drehen, der Rücken bleibt gerade.']),
    _item('russische_drehungen_kurzhantel', 'Russische Drehungen mit Kurzhantel', MuscleGroup.core, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Auf den Boden setzen, Knie gebeugt, eine Kurzhantel an beiden Enden vor dem Bauch halten.', 'Oberkörper leicht zurücklehnen und die Hantel abwechselnd neben die Hüften führen.', 'Langsam drehen, der Rücken bleibt gerade.']),
    _item('rumpfdrehung_langhantel', 'Rumpfdrehung mit Langhantel', MuscleGroup.core, [], [Equipment.barbell], 10, 15, compound: false, ['Eine leichte Stange auf den oberen Rücken legen, Füße schulterbreit, Knie leicht gebeugt.', 'Den Oberkörper kontrolliert zur einen Seite drehen, die Hüfte zeigt nach vorn.', 'Zur anderen Seite drehen, ohne Schwung zu holen.']),
    _item('rumpfdrehung_kabel_sitzend', 'Rumpfdrehung am Kabel sitzend', MuscleGroup.core, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Quer auf einer Flachbank seitlich zum Kabel sitzen, Griff mit gestreckten Armen vor der Brust.', 'Den Oberkörper vom Kabel weg drehen, die Hüfte bleibt auf der Bank.', 'Langsam zurückdrehen; Seite wechseln.']),
    _item('seitbeugen_kabel', 'Seitbeugen am Kabel', MuscleGroup.core, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Seitlich zum tiefen Kabel stehen, Griff in der kabelnahen Hand, Arm gestreckt.', 'Den Oberkörper vom Kabel weg zur Seite neigen.', 'Langsam zum Kabel zurückneigen, ohne nach vorn zu kippen; Seite wechseln.']),
    _item('seitbeugen_kurzhantel', 'Seitbeugen mit Kurzhantel', MuscleGroup.core, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Aufrecht stehen, eine Kurzhantel seitlich in einer Hand.', 'Den Oberkörper zur Seite der Hantel neigen und über die Mitte hinaus zur anderen Seite aufrichten.', 'Ohne Drehung und ohne nach vorn zu kippen arbeiten; Seite wechseln.']),
    _item('pallof_liegend', 'Pallof Press liegend', MuscleGroup.core, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Rücklings seitlich neben dem tiefen Kabel liegen, Knie gebeugt, Griff mit beiden Händen vor der Brust.', 'Die Arme senkrecht nach oben strecken, ohne dass der Rumpf zum Kabel kippt.', 'Kurz halten und zur Brust zurückführen; Seite wechseln.']),
    _item('pallof_kniend', 'Pallof Press kniend', MuscleGroup.core, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Seitlich zum Kabel auf beiden Knien, Griff auf Brusthöhe mit beiden Händen.', 'Die Arme gerade nach vorn strecken und dem Zug zur Seite widerstehen.', 'Kurz halten und zurückführen; Gesäß angespannt, Seite wechseln.']),
    _item('bergsteiger', 'Bergsteiger', MuscleGroup.core, [MuscleGroup.shoulders, MuscleGroup.legs], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['In den Liegestütz gehen, Hände unter den Schultern, Körper gerade.', 'Abwechselnd ein Knie zügig zur Brust ziehen und wieder zurückstellen.', 'Die Hüfte bleibt tief und ruhig.']),
    _item('ab_roller', 'Rollouts mit Ab-Roller', MuscleGroup.core, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.bodyweight], 6, 12, tracking: ExerciseTracking.reps, compound: false, ['Auf den Knien, den Roller mit beiden Händen unter den Schultern.', 'Langsam nach vorn rollen, bis der Körper fast gestreckt ist; Bauch fest, die Hüfte hängt nicht durch.', 'Mit der Bauchmuskulatur zurückrollen.']),
    _item('rollout_kurzhanteln', 'Rollouts mit Kurzhanteln', MuscleGroup.core, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.dumbbell], 6, 12, tracking: ExerciseTracking.reps, compound: false, ['Auf den Knien, zwei Kurzhanteln mit runden Scheiben unter den Schultern.', 'Langsam nach vorn rollen, bis der Körper fast gestreckt ist; Bauch fest, die Hüfte hängt nicht durch.', 'Mit der Bauchmuskulatur zurückrollen.']),
    _item('rollout_langhantel', 'Rollouts mit Langhantel', MuscleGroup.core, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.barbell], 6, 12, tracking: ExerciseTracking.reps, compound: false, ['Auf den Knien, eine Langhantel mit runden Scheiben schulterbreit unter den Schultern.', 'Langsam nach vorn rollen, bis der Körper fast gestreckt ist; Bauch fest, die Hüfte hängt nicht durch.', 'Mit der Bauchmuskulatur zurückrollen.']),
    _item('rollout_sz', 'Rollouts mit SZ-Stange', MuscleGroup.core, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.barbell], 6, 12, tracking: ExerciseTracking.reps, compound: false, ['Auf den Knien, eine SZ-Stange mit runden Scheiben unter den Schultern.', 'Langsam nach vorn rollen, bis der Körper fast gestreckt ist; Bauch fest, die Hüfte hängt nicht durch.', 'Mit der Bauchmuskulatur zurückrollen.']),
    _item('crunch_drehung', 'Crunches mit Drehung', MuscleGroup.core, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Knie gebeugt, Fingerspitzen an den Schläfen.', 'Den Oberkörper einrollen und dabei eine Schulter zum gegenüberliegenden Knie drehen.', 'Langsam ablegen und zur anderen Seite wechseln.']),
    _item('fahrrad_crunch', 'Fahrrad-Crunches', MuscleGroup.core, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Hände an den Schläfen, Schultern und Beine leicht angehoben.', 'Wie beim Radfahren ein Knie zur Brust ziehen und den gegenüberliegenden Ellbogen dazu drehen.', 'Im ruhigen Wechsel die Seiten tauschen, der untere Rücken bleibt am Boden.']),
    _item('situp', 'Sit-ups', MuscleGroup.core, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Knie gebeugt, Füße fest am Boden, Hände an den Schläfen oder vor der Brust.', 'Den Oberkörper Wirbel für Wirbel bis zum Sitzen aufrichten.', 'Langsam zurückrollen, ohne Schwung zu holen.']),
    _item('situp_schraegbank', 'Sit-ups auf der Schrägbank', MuscleGroup.core, [], [Equipment.bench], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Auf der negativ gestellten Bank liegen, Füße unter den Polstern fixiert.', 'Den Oberkörper bis kurz vor die Senkrechte aufrichten.', 'Langsam zurückrollen, ohne den Kopf abzulegen.']),
    _item('situp_drehung', 'Sit-ups mit Drehung', MuscleGroup.core, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Knie gebeugt, Füße fest am Boden.', 'Den Oberkörper ganz aufrichten und oben zur einen Seite drehen.', 'Langsam zurückrollen; beim nächsten Mal zur anderen Seite drehen.']),
    _item('situp_drehung_schraegbank', 'Sit-ups mit Drehung auf der Schrägbank', MuscleGroup.core, [], [Equipment.bench], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Auf der negativ gestellten Bank liegen, Füße unter den Polstern fixiert.', 'Den Oberkörper aufrichten und oben zur einen Seite drehen.', 'Kontrolliert zurückrollen; beim nächsten Mal zur anderen Seite drehen.']),
    _item('flutter_kicks', 'Flutter Kicks', MuscleGroup.core, [], [Equipment.bodyweight], 20, 30, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Hände unter dem Gesäß, Beine gestreckt knapp über dem Boden.', 'Die gestreckten Beine im schnellen Wechsel ein Stück auf und ab bewegen.', 'Der untere Rücken bleibt am Boden; jeder Beinschlag zählt.']),
    _item('crunch_kabel_sitzend', 'Crunches am Kabel sitzend', MuscleGroup.core, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum hohen Kabel auf einer Bank sitzen, Seil neben dem Kopf halten.', 'Den Oberkörper nach vorn unten einrollen, das Becken bleibt ruhig.', 'Langsam aufrichten, ohne das Gewicht abzulegen.']),
    _item('beinheben_liegend', 'Beinheben liegend', MuscleGroup.core, [], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Hände neben dem Körper oder unter dem Gesäß, Beine gestreckt.', 'Die Beine gestreckt bis in die Senkrechte heben.', 'Langsam senken, ohne sie abzulegen; der untere Rücken bleibt am Boden.']),
    _item('beinheben_schraegbank', 'Beinheben auf der Schrägbank', MuscleGroup.core, [], [Equipment.bench], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Kopf voran auf der Schrägbank liegen und sich hinter dem Kopf an der Bank festhalten.', 'Die Beine gestreckt anheben, bis das Becken leicht von der Bank abhebt.', 'Langsam senken, ohne die Beine abzulegen.']),
    _item('crunch_ball', 'Crunches am Gymnastikball', MuscleGroup.core, [], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: false, ['Mit dem unteren Rücken auf dem Gymnastikball liegen, Füße fest am Boden.', 'Den Oberkörper einrollen, bis die Schulterblätter vom Ball abheben.', 'Langsam zurück über den Ball strecken.']),
    _item('dead_bug_ball', 'Dead Bug mit Ball', MuscleGroup.core, [], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: false, ['Rückenlage, Beine im 90°-Winkel, einen Gymnastikball zwischen Händen und Knien eindrücken.', 'Einen Arm und das gegenüberliegende Bein strecken, die andere Hand und das andere Knie halten den Ball.', 'Zurückführen und die Seiten wechseln; der untere Rücken bleibt am Boden.']),
    // Unterarme und Farmer’s Walk
    _item('handgelenk_curl_langhantel', 'Handgelenk-Curl mit Langhantel', MuscleGroup.forearms, [], [Equipment.barbell], 10, 15, compound: false, step: 1, ['Unterarme auf einer Flachbank ablegen, Stange im Untergriff, Handgelenke über der Kante.', 'Das Gewicht allein aus den Handgelenken nach oben rollen.', 'Langsam absenken, die Unterarme bleiben liegen.']),
    _item('handgelenk_curl_kabel', 'Handgelenk-Curl am Kabel', MuscleGroup.forearms, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem tiefen Kabel auf einer Bank sitzen, Unterarme auf den Oberschenkeln, Stange im Untergriff.', 'Das Gewicht allein aus den Handgelenken nach oben rollen.', 'Langsam absenken, die Unterarme bleiben liegen.']),
    _item('handgelenk_curl_kettlebell', 'Handgelenk-Curl mit Kettlebells', MuscleGroup.forearms, [], [Equipment.kettlebell], 10, 15, compound: false, step: 4, ['Unterarme auf einer Flachbank ablegen, je eine Kettlebell am Griff im Untergriff.', 'Das Gewicht allein aus den Handgelenken nach oben rollen.', 'Langsam absenken, die Unterarme bleiben liegen.']),
    _item('handgelenkstrecken_kabel', 'Handgelenkstrecken am Kabel', MuscleGroup.forearms, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem tiefen Kabel auf einer Bank sitzen, Unterarme auf den Oberschenkeln, Stange im Obergriff.', 'Das Gewicht allein aus den Handgelenken nach oben rollen.', 'Langsam absenken, die Unterarme bleiben liegen.']),
    _item('handgelenkstrecken_kurzhanteln', 'Handgelenkstrecken mit Kurzhanteln', MuscleGroup.forearms, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Unterarme auf einer Flachbank ablegen, Kurzhanteln im Obergriff, Handgelenke über der Kante.', 'Das Gewicht allein aus den Handgelenken nach oben rollen.', 'Langsam absenken, die Unterarme bleiben liegen.']),
    _item('handgelenkstrecken_langhantel', 'Handgelenkstrecken mit Langhantel', MuscleGroup.forearms, [], [Equipment.barbell], 10, 15, compound: false, step: 1, ['Unterarme auf einer Flachbank ablegen, Stange im Obergriff, Handgelenke über der Kante.', 'Das Gewicht allein aus den Handgelenken nach oben rollen.', 'Langsam absenken, die Unterarme bleiben liegen.']),
    _item('reverse_curl', 'Reverse Curls mit Langhantel', MuscleGroup.forearms, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: false, ['Aufrecht stehen, Stange schulterbreit im Obergriff, Ellbogen am Körper.', 'Die Stange zu den Schultern curlen, die Handgelenke bleiben gerade.', 'Langsam absenken, ohne Schwung aus dem Rücken.']),
    _item('reverse_preacher_kabel', 'Reverse Preacher-Curls am Kabel', MuscleGroup.forearms, [MuscleGroup.biceps], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Stange am tiefen Kabel im Obergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('reverse_preacher_kurzhanteln', 'Reverse Preacher-Curls mit Kurzhanteln', MuscleGroup.forearms, [MuscleGroup.biceps], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Kurzhanteln im Obergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('reverse_preacher_langhantel', 'Reverse Preacher-Curls mit Langhantel', MuscleGroup.forearms, [MuscleGroup.biceps], [Equipment.barbell], 10, 15, compound: false, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Langhantel schulterbreit im Obergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('reverse_preacher_sz', 'Reverse Preacher-Curls mit SZ-Stange', MuscleGroup.forearms, [MuscleGroup.biceps], [Equipment.barbell], 10, 15, compound: false, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, SZ-Stange im Obergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('reverse_spider_kurzhanteln', 'Reverse Spider-Curls mit Kurzhanteln', MuscleGroup.forearms, [MuscleGroup.biceps], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Bäuchlings auf eine steil gestellte Schrägbank legen, die Arme hängen senkrecht, Kurzhanteln im Obergriff.', 'Das Gewicht zu den Schultern curlen, ohne die Oberarme nach vorn zu nehmen.', 'Langsam absenken, bis die Arme gestreckt sind.']),
    _item('farmers_walk_hex', "Farmer's Walk mit Hex-Stange", MuscleGroup.forearms, [MuscleGroup.back, MuscleGroup.core, MuscleGroup.legs], [Equipment.barbell], 30, 60, tracking: ExerciseTracking.time, compound: true, ['In die Hex-Stange stellen und sie mit geradem Rücken wie beim Kreuzheben anheben.', 'Aufrecht mit kurzen, zügigen Schritten gehen, Schultern unten, Bauch fest.', 'Nach der Zeit kontrolliert mit geradem Rücken absetzen.']),
    _item('farmers_walk_kettlebell', "Farmer's Walk mit Kettlebells", MuscleGroup.forearms, [MuscleGroup.back, MuscleGroup.core, MuscleGroup.legs], [Equipment.kettlebell], 30, 60, tracking: ExerciseTracking.time, compound: true, step: 4, ['Je eine Kettlebell neben den Füßen mit geradem Rücken aufnehmen.', 'Aufrecht mit kurzen, zügigen Schritten gehen, Schultern unten, Bauch fest.', 'Nach der Zeit kontrolliert mit geradem Rücken absetzen.']),
    _item('farmers_walk_kurzhanteln', "Farmer's Walk mit Kurzhanteln", MuscleGroup.forearms, [MuscleGroup.back, MuscleGroup.core, MuscleGroup.legs], [Equipment.dumbbell], 30, 60, tracking: ExerciseTracking.time, compound: true, ['Je eine schwere Kurzhantel neben den Füßen mit geradem Rücken aufnehmen.', 'Aufrecht mit kurzen, zügigen Schritten gehen, Schultern unten, Bauch fest.', 'Nach der Zeit kontrolliert mit geradem Rücken absetzen.']),
    // Armbeuger
    _item('zottman_curl', 'Zottman-Curls', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Aufrecht stehen, Kurzhanteln im Untergriff, Ellbogen am Körper.', 'Die Hanteln zu den Schultern curlen und oben die Handflächen nach unten drehen.', 'Im Obergriff langsam absenken und unten zurück in den Untergriff drehen.']),
    _item('zottman_curl_sitzend', 'Zottman-Curls sitzend', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Am Ende einer Flachbank sitzen, Kurzhanteln im Untergriff, Ellbogen am Körper.', 'Die Hanteln zu den Schultern curlen und oben die Handflächen nach unten drehen.', 'Im Obergriff langsam absenken und unten zurückdrehen.']),
    _item('zottman_preacher', 'Zottman-Preacher-Curls', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Die Oberarme auf das Polster der Preacher-Bank legen, Kurzhanteln im Untergriff.', 'Die Hanteln hochcurlen und oben die Handflächen nach unten drehen.', 'Im Obergriff langsam absenken und unten zurückdrehen.']),
    _item('zottman_preacher_einarmig', 'Einarmige Zottman-Preacher-Curls stehend', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Hinter einer Schrägbank stehen und einen Oberarm über die Lehne legen, Kurzhantel im Untergriff.', 'Die Hantel hochcurlen und oben die Handfläche nach unten drehen.', 'Im Obergriff langsam absenken, unten zurückdrehen; Seite wechseln.']),
    _item('curl_drehung', 'Kurzhantel-Curls mit Drehung', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Aufrecht stehen, Kurzhanteln seitlich, Handflächen zum Körper.', 'Beim Hochcurlen die Handflächen nach oben drehen.', 'Langsam absenken und dabei zurückdrehen.']),
    _item('curl_drehung_schraegbank', 'Kurzhantel-Curls mit Drehung auf der Schrägbank', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Auf einer Schrägbank (etwa 45°) zurücklehnen, Arme hängen gestreckt, Handflächen zum Körper.', 'Beim Hochcurlen die Handflächen nach oben drehen, die Oberarme bleiben senkrecht.', 'Langsam absenken und dabei zurückdrehen.']),
    _item('curl_sitzend', 'Kurzhantel-Curls sitzend', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Aufrecht auf einer Bank mit steiler Lehne sitzen, Kurzhanteln seitlich, Handflächen nach vorn.', 'Die Hanteln zu den Schultern curlen, Ellbogen bleiben am Körper.', 'Langsam absenken, ohne Schwung aus dem Oberkörper.']),
    _item('curl_schraegbank', 'Kurzhantel-Curls auf der Schrägbank', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Auf einer Schrägbank (etwa 45°) zurücklehnen, Arme hängen gestreckt, Handflächen nach vorn.', 'Die Hanteln hochcurlen, die Oberarme bleiben senkrecht.', 'Langsam bis zur vollen Streckung absenken.']),
    _item('hammer_curl_schraegbank', 'Hammer Curls auf der Schrägbank', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Auf einer Schrägbank zurücklehnen, Kurzhanteln hängen gestreckt, Handflächen zueinander.', 'Die Hanteln in Hammerhaltung hochcurlen, die Oberarme bleiben senkrecht.', 'Langsam absenken.']),
    _item('curl_geraet', 'Bizeps-Curls am Gerät', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.machine], 8, 12, compound: false, ['Sitz so einstellen, dass die Ellbogen auf Höhe der Drehachse auf dem Polster liegen.', 'Die Griffe zu den Schultern curlen.', 'Langsam zurückführen, bis die Arme fast gestreckt sind.']),
    _item('curl_kabel_hoch', 'Bizeps-Curls am hohen Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, step: 1.25, ['Zwischen zwei hohen Kabeln stehen, Griffe im Untergriff, Arme seitlich auf Schulterhöhe gestreckt.', 'Die Griffe zu den Ohren curlen, die Oberarme bleiben waagerecht.', 'Langsam strecken.']),
    _item('curl_kabel_hoch_einarmig', 'Einarmige Curls am hohen Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, step: 1.25, ['Seitlich zum hohen Kabel stehen, Griff im Untergriff, Arm auf Schulterhöhe gestreckt.', 'Den Griff zum Kopf curlen, der Oberarm bleibt waagerecht.', 'Langsam strecken; Seite wechseln.']),
    _item('curl_kabel_tief_einarmig', 'Einarmige Curls am tiefen Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, step: 1.25, ['Vor dem tiefen Kabel stehen, Griff im Untergriff, Ellbogen am Körper.', 'Den Griff zur Schulter curlen.', 'Langsam absenken; Seite wechseln.']),
    _item('curl_kabel_ruecken', 'Curls am tiefen Kabel mit dem Rücken zum Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, step: 1.25, ['Mit dem Rücken zum tiefen Kabel einen Schritt nach vorn gehen, Griff in einer Hand, der Arm wird leicht nach hinten gezogen.', 'Den Griff zur Schulter curlen, der Oberarm bleibt hinter dem Körper.', 'Langsam strecken; Seite wechseln.']),
    _item('curl_langhantel_breit', 'Langhantel-Curls mit breitem Griff', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell], 8, 12, compound: false, ['Aufrecht stehen, Stange deutlich breiter als schulterbreit im Untergriff.', 'Die Stange zur Brust curlen, Ellbogen bleiben am Körper.', 'Langsam absenken.']),
    _item('curl_sz_breit', 'SZ-Curls mit breitem Griff', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell], 8, 12, compound: false, ['Aufrecht stehen, die SZ-Stange an den äußeren Biegungen fassen.', 'Die Stange zur Brust curlen, Ellbogen bleiben am Körper.', 'Langsam absenken.']),
    _item('preacher_geraet', 'Preacher-Curls am Gerät', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.machine], 8, 12, compound: false, ['Sitz so einstellen, dass die Oberarme ganz auf dem Polster liegen, Griffe im Untergriff.', 'Die Griffe zu den Schultern curlen.', 'Langsam zurückführen, bis die Arme fast gestreckt sind.']),
    _item('preacher_kabel', 'Preacher-Curls am Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, step: 1.25, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Stange am tiefen Kabel im Untergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('preacher_hammer', 'Preacher-Curls in Hammerhaltung', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Kurzhanteln mit den Handflächen zueinander.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('preacher_kurzhanteln', 'Preacher-Curls mit Kurzhanteln', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Kurzhanteln im Untergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('preacher_langhantel', 'Preacher-Curls mit Langhantel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell], 8, 12, compound: false, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, Langhantel schulterbreit im Untergriff.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('preacher_sz', 'Preacher-Curls mit SZ-Stange', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell], 8, 12, compound: false, ['Die Oberarme flach auf das Polster der Preacher-Bank legen, SZ-Stange an den inneren Biegungen.', 'Das Gewicht zu den Schultern curlen, die Oberarme bleiben auf dem Polster.', 'Langsam absenken, bis die Arme fast gestreckt sind.']),
    _item('preacher_einarmig_geraet', 'Einarmige Preacher-Curls am Gerät', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.machine], 8, 12, compound: false, ['Sitz so einstellen, dass der Oberarm ganz auf dem Polster liegt, Griff in einer Hand.', 'Den Griff zur Schulter curlen.', 'Langsam zurückführen; Seite wechseln.']),
    _item('preacher_einarmig_stehend', 'Einarmige Preacher-Curls mit Kurzhantel stehend', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Hinter einer Schrägbank stehen und einen Oberarm über die Lehne legen, Kurzhantel im Untergriff.', 'Die Hantel zur Schulter curlen.', 'Langsam absenken, bis der Arm fast gestreckt ist; Seite wechseln.']),
    _item('spider_hammer', 'Spider-Curls in Hammerhaltung', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Bäuchlings auf eine steil gestellte Schrägbank legen, die Arme hängen senkrecht, Kurzhanteln mit den Handflächen zueinander.', 'Das Gewicht zu den Schultern curlen, ohne die Oberarme nach vorn zu nehmen.', 'Langsam absenken, bis die Arme gestreckt sind.']),
    _item('spider_kurzhanteln', 'Spider-Curls mit Kurzhanteln', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Bäuchlings auf eine steil gestellte Schrägbank legen, die Arme hängen senkrecht, Kurzhanteln im Untergriff.', 'Das Gewicht zu den Schultern curlen, ohne die Oberarme nach vorn zu nehmen.', 'Langsam absenken, bis die Arme gestreckt sind.']),
    _item('spider_langhantel', 'Spider-Curls mit Langhantel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell], 8, 12, compound: false, ['Bäuchlings auf eine steil gestellte Schrägbank legen, die Arme hängen senkrecht, Langhantel schulterbreit im Untergriff.', 'Das Gewicht zu den Schultern curlen, ohne die Oberarme nach vorn zu nehmen.', 'Langsam absenken, bis die Arme gestreckt sind.']),
    _item('spider_sz', 'Spider-Curls mit SZ-Stange', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.barbell], 8, 12, compound: false, ['Bäuchlings auf eine steil gestellte Schrägbank legen, die Arme hängen senkrecht, SZ-Stange an den inneren Biegungen.', 'Das Gewicht zu den Schultern curlen, ohne die Oberarme nach vorn zu nehmen.', 'Langsam absenken, bis die Arme gestreckt sind.']),
    _item('konzentrations_curl', 'Konzentrations-Curls', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Auf eine Bank setzen, den Ellbogen an die Innenseite des Oberschenkels stützen, Kurzhantel im Untergriff.', 'Die Hantel zur Schulter curlen, nur der Unterarm bewegt sich.', 'Langsam absenken; Seite wechseln.']),
    _item('konzentrations_curl_kabel', 'Konzentrations-Curls am Kabel', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.cable], 8, 12, compound: false, step: 1.25, ['Vor dem tiefen Kabel auf einer Bank sitzen, den Ellbogen an die Innenseite des Oberschenkels stützen, Griff im Untergriff.', 'Den Griff zur Schulter curlen.', 'Langsam strecken; Seite wechseln.']),
    _item('konzentrations_curl_kettlebell', 'Konzentrations-Curls mit Kettlebell', MuscleGroup.biceps, [MuscleGroup.forearms], [Equipment.kettlebell], 8, 12, compound: false, step: 4, ['Auf eine Bank setzen, den Ellbogen an die Innenseite des Oberschenkels stützen, Kettlebell am Griff.', 'Die Kettlebell zur Schulter curlen.', 'Langsam absenken; Seite wechseln.']),
    // Armstrecker
    _item('trizeps_geraet', 'Armstrecken am Gerät', MuscleGroup.triceps, [], [Equipment.machine], 8, 12, compound: false, ['Sitz so einstellen, dass die Ellbogen auf Höhe der Drehachse liegen.', 'Die Griffe nach unten strecken, bis die Arme gestreckt sind.', 'Langsam zurückführen, die Oberarme bleiben auf dem Polster.']),
    _item('trizeps_kabel_hoch_sitzend', 'Armstrecken am hohen Kabel sitzend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum hohen Kabel auf einer Bank sitzen, Seil oder Stange hinter dem Kopf, Ellbogen zeigen nach vorn.', 'Die Arme nach vorn oben strecken, die Oberarme bleiben ruhig.', 'Langsam zurück hinter den Kopf führen.']),
    _item('trizeps_kabel_hoch', 'Armstrecken am hohen Kabel stehend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum hohen Kabel in Schrittstellung stehen, Oberkörper leicht vorgeneigt, Stange hinter dem Kopf.', 'Die Arme nach vorn strecken, die Oberarme bleiben neben dem Kopf.', 'Langsam zurückführen, bis die Ellbogen ganz gebeugt sind.']),
    _item('trizeps_kabel_hoch_hammer', 'Armstrecken am hohen Kabel in Hammerhaltung stehend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum hohen Kabel in Schrittstellung stehen, Seil hinter dem Kopf, Handflächen zueinander.', 'Die Arme nach vorn strecken, die Oberarme bleiben neben dem Kopf.', 'Langsam zurückführen.']),
    _item('trizeps_kabel_hammer', 'Armstrecken am Kabel in Hammerhaltung', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem hohen Kabel stehen, Seil mit den Handflächen zueinander, Ellbogen fest an den Seiten.', 'Das Seil nach unten strecken und unten leicht auseinanderziehen.', 'Langsam zurückführen, bis die Unterarme etwa waagerecht sind.']),
    _item('trizeps_kabel_tief_liegend', 'Armstrecken am tiefen Kabel liegend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Auf einer Flachbank liegen, Kopf zum tiefen Kabel, Stange über der Stirn, Oberarme senkrecht.', 'Die Arme nach oben strecken, die Oberarme bleiben ruhig.', 'Langsam zur Stirn zurückbeugen.']),
    _item('trizeps_kabel_tief', 'Armstrecken am tiefen Kabel stehend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum tiefen Kabel stehen, Stange oder Seil hinter dem Kopf, Ellbogen zeigen nach oben.', 'Die Arme über den Kopf strecken.', 'Langsam hinter den Kopf zurückführen, die Oberarme bleiben neben dem Kopf.']),
    _item('trizeps_kabel_tief_hammer_liegend', 'Armstrecken am tiefen Kabel in Hammerhaltung liegend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Auf einer Flachbank liegen, Kopf zum tiefen Kabel, Seil über der Stirn, Handflächen zueinander.', 'Die Arme nach oben strecken, die Oberarme bleiben senkrecht.', 'Langsam zurückbeugen.']),
    _item('trizeps_kabel_tief_hammer', 'Armstrecken am tiefen Kabel in Hammerhaltung stehend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum tiefen Kabel stehen, Seil hinter dem Kopf, Handflächen zueinander.', 'Die Arme über den Kopf strecken.', 'Langsam zurückführen, die Ellbogen zeigen weiter nach oben.']),
    _item('trizeps_kabel_tief_hammer_schraegbank', 'Armstrecken am tiefen Kabel in Hammerhaltung auf Schrägbank', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Auf der Schrägbank mit dem Kopf zum tiefen Kabel liegen, Seil hinter dem Kopf, Handflächen zueinander.', 'Die Arme über den Kopf nach oben strecken.', 'Langsam zurückführen, die Oberarme bleiben ruhig.']),
    _item('trizeps_kurzhantel_sitzend', 'Armstrecken mit einer Kurzhantel sitzend', MuscleGroup.triceps, [], [Equipment.dumbbell], 8, 12, compound: false, ['Aufrecht auf einer Bank mit Lehne sitzen, eine Kurzhantel mit beiden Händen über dem Kopf.', 'Die Hantel hinter den Kopf senken, die Ellbogen zeigen nach oben.', 'Die Arme wieder strecken.']),
    _item('trizeps_kurzhanteln_liegend', 'Armstrecken mit Kurzhanteln liegend', MuscleGroup.triceps, [], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Auf einer Flachbank liegen, Kurzhanteln mit gestreckten Armen über der Brust, Handflächen zueinander.', 'Die Hanteln neben den Kopf senken, nur die Ellbogen beugen sich.', 'Die Arme wieder strecken.']),
    _item('trizeps_langhantel_liegend', 'Armstrecken mit Langhantel liegend', MuscleGroup.triceps, [], [Equipment.barbell], 8, 12, compound: false, ['Auf einer Flachbank liegen, Stange eng im Obergriff mit gestreckten Armen über der Brust.', 'Die Stange zur Stirn senken, die Oberarme bleiben senkrecht.', 'Die Arme wieder strecken.']),
    _item('trizeps_sz_liegend', 'Armstrecken mit SZ-Stange liegend', MuscleGroup.triceps, [], [Equipment.barbell], 8, 12, compound: false, ['Auf einer Flachbank liegen, SZ-Stange an den inneren Biegungen mit gestreckten Armen über der Brust.', 'Die Stange zur Stirn senken, die Oberarme bleiben senkrecht.', 'Die Arme wieder strecken.']),
    _item('trizeps_sz_sitzend', 'Armstrecken mit SZ-Stange sitzend', MuscleGroup.triceps, [], [Equipment.barbell], 8, 12, compound: false, ['Aufrecht auf einer Bank sitzen, SZ-Stange mit gestreckten Armen über dem Kopf.', 'Die Stange hinter den Kopf senken, die Ellbogen zeigen nach oben.', 'Die Arme wieder strecken.']),
    _item('trizeps_sz_schraegbank', 'Armstrecken mit SZ-Stange auf Schrägbank', MuscleGroup.triceps, [], [Equipment.barbell], 8, 12, compound: false, ['Auf einer Schrägbank liegen, SZ-Stange mit gestreckten Armen über dem Kopf.', 'Die Stange hinter den Kopf senken, die Oberarme bleiben ruhig.', 'Die Arme wieder strecken.']),
    _item('kickback_gebeugt_einarmig', 'Einarmige Trizeps-Kickbacks gebeugt', MuscleGroup.triceps, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Oberkörper weit vorbeugen, eine Hand auf dem Oberschenkel, der Oberarm der Hantelseite liegt waagerecht am Körper.', 'Den Unterarm nach hinten strecken, bis der Arm gerade ist.', 'Langsam zurückführen, der Oberarm bleibt ruhig; Seite wechseln.']),
    _item('kickback_kabel_gebeugt_einarmig', 'Einarmige Trizeps-Kickbacks am Kabel gebeugt', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem tiefen Kabel den Oberkörper vorbeugen, Griff in einer Hand, Oberarm waagerecht am Körper.', 'Den Unterarm nach hinten strecken.', 'Langsam zurückführen; Seite wechseln.']),
    _item('trizeps_kabel_hoch_einarmig', 'Einarmiges Armstrecken am hohen Kabel stehend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Mit dem Rücken zum hohen Kabel stehen, Griff in einer Hand hinter dem Kopf, der Ellbogen zeigt nach vorn.', 'Den Arm nach vorn oben strecken.', 'Langsam zurückführen; Seite wechseln.']),
    _item('trizeps_kabel_hammer_einarmig', 'Einarmiges Armstrecken am Kabel in Hammerhaltung', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem hohen Kabel stehen, Griff in einer Hand mit der Handfläche nach innen, Ellbogen am Körper.', 'Den Arm nach unten strecken.', 'Langsam zurückführen; Seite wechseln.']),
    _item('trizeps_kurzhantel_einarmig_sitzend', 'Einarmiges Armstrecken mit Kurzhantel sitzend', MuscleGroup.triceps, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Aufrecht auf einer Bank sitzen, eine Kurzhantel mit gestrecktem Arm über dem Kopf.', 'Die Hantel hinter den Kopf senken, der Ellbogen zeigt nach oben.', 'Den Arm wieder strecken; Seite wechseln.']),
    _item('trizeps_kurzhantel_einarmig', 'Einarmiges Armstrecken mit Kurzhantel stehend', MuscleGroup.triceps, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Aufrecht stehen, eine Kurzhantel mit gestrecktem Arm über dem Kopf, Bauch fest.', 'Die Hantel hinter den Kopf senken, der Ellbogen zeigt nach oben.', 'Den Arm wieder strecken; Seite wechseln.']),
    _item('kickback', 'Trizeps-Kickbacks', MuscleGroup.triceps, [], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Eine Hand und ein Knie auf der Flachbank, der Oberarm der Hantelseite liegt waagerecht am Körper.', 'Den Unterarm nach hinten strecken, bis der Arm gerade ist.', 'Langsam zurückführen; Seite wechseln.']),
    _item('kickback_kabel', 'Trizeps-Kickbacks am Kabel', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Eine Hand und ein Knie auf einer Flachbank neben dem tiefen Kabel, Griff in der freien Hand, Oberarm waagerecht.', 'Den Unterarm nach hinten strecken.', 'Langsam zurückführen; Seite wechseln.']),
    _item('kickback_kabel_gebeugt', 'Trizeps-Kickbacks am Kabel gebeugt', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Zwischen zwei tiefen Kabeln vorgebeugt stehen, Griffe über Kreuz, Oberarme waagerecht am Körper.', 'Beide Unterarme nach hinten strecken.', 'Langsam zurückführen.']),
    _item('trizeps_kabel_ueberkreuz', 'Überkreuz-Armstrecken am tiefen Kabel stehend', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Zwischen zwei tiefen Kabeln stehen, die Griffe über Kreuz fassen, Ellbogen gebeugt neben dem Kopf.', 'Die Arme schräg nach oben außen strecken.', 'Langsam zurückführen, die Oberarme bleiben ruhig.']),
    _item('trizeps_untergriff', 'Armstrecken am Kabel mit Untergriff', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem hohen Kabel stehen, Stange im Untergriff, Ellbogen fest an den Seiten.', 'Die Stange nach unten strecken.', 'Langsam zurückführen.']),
    _item('trizeps_untergriff_einarmig', 'Einarmiges Armstrecken am Kabel mit Untergriff', MuscleGroup.triceps, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem hohen Kabel stehen, Griff in einer Hand im Untergriff, Ellbogen am Körper.', 'Den Arm nach unten strecken.', 'Langsam zurückführen; Seite wechseln.']),
    _item('dips_bank', 'Dips an der Bank', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Hände hinter dem Körper schulterbreit auf die Bankkante, Beine nach vorn gestreckt.', 'Den Körper senken, bis die Oberarme etwa waagerecht sind, der Rücken bleibt nah an der Bank.', 'Kräftig hochdrücken.']),
    _item('dips_ball', 'Dips an der Bank mit Ball', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Hände hinter dem Körper auf die Bankkante, Füße auf einem Gymnastikball.', 'Den Körper senken, bis die Oberarme etwa waagerecht sind.', 'Kräftig hochdrücken, der Ball bleibt ruhig.']),
    _item('dips_geraet', 'Dips am Gerät', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.machine], 8, 12, compound: true, ['Sitz so einstellen, dass die Griffe neben dem Körper etwa auf Brusthöhe liegen.', 'Die Griffe nach unten drücken, bis die Arme gestreckt sind.', 'Langsam zurückführen, die Schultern bleiben unten.']),
    _item('bankdruecken_eng', 'Bankdrücken mit engem Griff', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.barbell], 6, 10, compound: true, ['Auf der Bank liegen, Stange etwa schulterbreit greifen.', 'Die Stange zur unteren Brust senken, die Ellbogen bleiben eng am Körper.', 'Kräftig hochdrücken.']),
    _item('kurzhantel_bankdruecken_eng', 'Kurzhantel-Bankdrücken mit engem Griff', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.dumbbell], 8, 12, compound: true, ['Auf der Flachbank liegen, Kurzhanteln über der Brust, Handflächen zueinander, die Hanteln berühren sich.', 'Die Hanteln zur Brust senken, Ellbogen eng am Körper.', 'Hochdrücken, ohne die Hanteln auseinanderzunehmen.']),
    _item('kurzhantel_schraegbankdruecken_eng', 'Kurzhantel-Schrägbankdrücken mit engem Griff', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.dumbbell], 8, 12, compound: true, ['Auf der Schrägbank (etwa 30°) liegen, Hanteln über der Brust, Handflächen zueinander.', 'Die Hanteln zur oberen Brust senken, Ellbogen eng am Körper.', 'Hochdrücken, die Hanteln bleiben zusammen.']),
    _item('liegestuetze_eng', 'Liegestütze mit engem Griff', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Liegestütz mit den Händen enger als schulterbreit unter der Brust.', 'Den Körper senken, die Ellbogen streifen am Körper entlang nach hinten.', 'Kräftig hochdrücken, der Körper bleibt gerade.']),
    _item('schraegliegestuetze_eng', 'Schrägliegestütze mit engem Griff', MuscleGroup.triceps, [MuscleGroup.chest, MuscleGroup.shoulders], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: true, ['Hände eng auf der Kante einer Flachbank, Körper gerade.', 'Die Brust zur Bank senken, Ellbogen eng am Körper.', 'Hochdrücken.']),
    // Brust
    _item('liegestuetze_drehung', 'Liegestütze mit Drehung', MuscleGroup.chest, [MuscleGroup.core, MuscleGroup.shoulders], [Equipment.bodyweight], 8, 12, tracking: ExerciseTracking.reps, compound: true, ['Einen normalen Liegestütz ausführen.', 'Oben den Körper in den Seitstütz drehen und den oberen Arm zur Decke strecken.', 'Zurück in den Liegestütz; beim nächsten Mal zur anderen Seite drehen.']),
    _item('negativ_liegestuetze', 'Negativ-Liegestütze', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Füße auf einer Flachbank, Hände etwas breiter als schulterbreit am Boden.', 'Die Brust zum Boden senken, der Körper bleibt gerade.', 'Kräftig hochdrücken.']),
    _item('negativ_liegestuetze_ball', 'Negativ-Liegestütze mit Ball', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Schienbeine auf einem Gymnastikball, Hände schulterbreit am Boden.', 'Die Brust zum Boden senken, der Ball bleibt ruhig.', 'Hochdrücken, Bauch fest.']),
    _item('schraegliegestuetze', 'Schrägliegestütze', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.bodyweight], 10, 20, tracking: ExerciseTracking.reps, compound: true, ['Hände etwas breiter als schulterbreit auf der Kante einer Flachbank, Körper gerade.', 'Die Brust zur Bank senken.', 'Hochdrücken.']),
    _item('schraegliegestuetze_ball', 'Schrägliegestütze am Ball', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: true, ['Hände seitlich auf einem Gymnastikball, Körper gerade.', 'Die Brust zum Ball senken und das Gleichgewicht halten.', 'Hochdrücken.']),
    _item('pullover_kurzhantel', 'Pull-over mit Kurzhantel', MuscleGroup.chest, [MuscleGroup.back], [Equipment.dumbbell], 10, 12, compound: false, ['Auf der Flachbank liegen, eine Kurzhantel mit beiden Händen über der Brust.', 'Mit leicht gebeugten Armen die Hantel in einem Bogen hinter den Kopf senken.', 'Im gleichen Bogen zurück über die Brust führen.']),
    _item('pullover_kurzhantel_ball', 'Pull-over mit Kurzhantel auf dem Ball', MuscleGroup.chest, [MuscleGroup.back], [Equipment.dumbbell], 10, 12, compound: false, ['Mit dem oberen Rücken auf einem Gymnastikball liegen, Hüfte gestreckt, Kurzhantel mit beiden Händen über der Brust.', 'Die Hantel mit leicht gebeugten Armen hinter den Kopf senken.', 'Zurück über die Brust führen, die Hüfte bleibt oben.']),
    _item('pullover_langhantel', 'Pull-over mit Langhantel', MuscleGroup.chest, [MuscleGroup.back], [Equipment.barbell], 10, 12, compound: false, ['Auf der Flachbank liegen, Stange schulterbreit mit leicht gebeugten Armen über der Brust.', 'Die Stange in einem Bogen hinter den Kopf senken.', 'Im gleichen Bogen zurückführen.']),
    _item('negativ_bankdruecken_kabel', 'Negativ-Bankdrücken am Kabel', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.cable], 8, 12, compound: true, ['Auf einer Negativbank zwischen zwei tiefen Kabeln liegen, Griffe neben der Brust.', 'Die Griffe über der unteren Brust zusammendrücken.', 'Langsam zurückführen.']),
    _item('negativ_bankdruecken_multipresse', 'Negativ-Bankdrücken an der Multipresse', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.machine], 6, 10, compound: true, ['Eine Negativbank unter die Multipresse stellen, die Stange über der unteren Brust.', 'Die Stange zur unteren Brust senken.', 'Kräftig hochdrücken.']),
    _item('negativ_bankdruecken_kurzhanteln', 'Negativ-Bankdrücken mit Kurzhanteln', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.dumbbell], 6, 10, compound: true, ['Auf der Negativbank liegen, Beine fixiert, Kurzhanteln über der unteren Brust.', 'Die Hanteln seitlich zur Brust senken.', 'Hochdrücken.']),
    _item('negativ_bankdruecken', 'Negativ-Bankdrücken mit Langhantel', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.barbell], 6, 10, compound: true, ['Auf der Negativbank liegen, Beine fixiert, Stange etwas breiter als schulterbreit.', 'Die Stange zur unteren Brust senken.', 'Kräftig hochdrücken.']),
    _item('schraegbankdruecken_multipresse', 'Schrägbankdrücken an der Multipresse', MuscleGroup.chest, [MuscleGroup.shoulders, MuscleGroup.triceps], [Equipment.machine], 6, 10, compound: true, ['Eine Schrägbank (etwa 30°) unter die Multipresse stellen, die Stange über der oberen Brust.', 'Die Stange zur oberen Brust senken.', 'Kräftig hochdrücken.']),
    _item('schraegbankdruecken_kabel', 'Schrägbankdrücken am Kabel', MuscleGroup.chest, [MuscleGroup.shoulders, MuscleGroup.triceps], [Equipment.cable], 8, 12, compound: true, ['Auf einer Schrägbank zwischen zwei tiefen Kabeln liegen, Griffe neben der Brust.', 'Die Griffe über der oberen Brust nach oben zusammendrücken.', 'Langsam zurückführen.']),
    _item('schraegbankdruecken_geraet', 'Schrägbankdrücken am Gerät', MuscleGroup.chest, [MuscleGroup.shoulders, MuscleGroup.triceps], [Equipment.machine], 8, 12, compound: true, ['Sitz so einstellen, dass die Griffe auf Höhe der oberen Brust sind.', 'Schräg nach oben drücken, ohne die Ellbogen ganz durchzustrecken.', 'Langsam zurückführen.']),
    _item('bankdruecken_geraet', 'Bankdrücken am Gerät', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.machine], 8, 12, compound: true, ['Auf der Bank des Geräts liegen, Griffe über der Brust.', 'Die Griffe nach oben drücken.', 'Langsam zurückführen, bis die Hände auf Brusthöhe sind.']),
    _item('bankdruecken_kabel_sitzend', 'Bankdrücken am Kabel sitzend', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.cable], 8, 12, compound: true, ['Auf einer Bank mit Lehne zwischen zwei Kabeln sitzen, Griffe auf Brusthöhe.', 'Die Griffe nach vorn zusammendrücken.', 'Langsam zurückführen, der Rücken bleibt an der Lehne.']),
    _item('bankdruecken_kabel', 'Bankdrücken am Kabel', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.cable], 8, 12, compound: true, ['Auf einer Flachbank zwischen zwei tiefen Kabeln liegen, Griffe neben der Brust.', 'Die Griffe über der Brust nach oben zusammendrücken.', 'Langsam zurückführen.']),
    _item('bankdruecken_multipresse', 'Bankdrücken an der Multipresse', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.machine], 6, 10, compound: true, ['Eine Flachbank unter die Multipresse stellen, die Stange über der Brustmitte.', 'Die Stange zur Brust senken.', 'Kräftig hochdrücken.']),
    _item('bankdruecken_breit', 'Bankdrücken mit breitem Griff', MuscleGroup.chest, [MuscleGroup.triceps, MuscleGroup.shoulders], [Equipment.barbell], 6, 10, compound: true, ['Auf der Bank liegen, Stange deutlich breiter als schulterbreit.', 'Die Stange zur mittleren Brust senken.', 'Kräftig hochdrücken.']),
    _item('fliegende_kabel_tief', 'Flyings am tiefen Kabel', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Zwischen zwei tiefen Kabeln stehen, Griffe mit leicht gebeugten Armen neben den Hüften.', 'Die Griffe in einem Bogen nach vorn oben auf Brusthöhe zusammenführen.', 'Langsam zurückführen.']),
    _item('fliegende_schraegbank', 'Flyings mit Kurzhanteln auf der Schrägbank', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Auf der Schrägbank (etwa 30°) liegen, Hanteln über der Brust, Arme leicht gebeugt.', 'Die Hanteln in einem Bogen seitlich senken, bis die Brust gedehnt ist.', 'Im gleichen Bogen zurückführen.']),
    _item('fliegende_negativ', 'Negativ-Flyings mit Kurzhanteln', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Auf der Negativbank liegen, Beine fixiert, Hanteln über der Brust, Arme leicht gebeugt.', 'Die Hanteln in einem Bogen seitlich senken.', 'Im gleichen Bogen zurückführen.']),
    _item('fliegende_geraet', 'Flyings am Gerät', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.machine], 10, 15, compound: false, ['Sitz so einstellen, dass die Griffe auf Brusthöhe sind, Arme leicht gebeugt.', 'Die Griffe vor der Brust zusammenführen.', 'Langsam öffnen, bis die Brust gedehnt ist.']),
    _item('fliegende_kabel', 'Flyings am Kabel', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Zwischen zwei Kabeln auf Schulterhöhe stehen, Arme leicht gebeugt und seitlich geöffnet.', 'Die Griffe in einem Bogen vor der Brust zusammenführen.', 'Langsam öffnen.']),
    _item('fliegende_kabel_schraegbank', 'Flyings am Kabel auf der Schrägbank', MuscleGroup.chest, [MuscleGroup.shoulders], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Auf einer Schrägbank zwischen zwei tiefen Kabeln liegen, Arme leicht gebeugt und seitlich geöffnet.', 'Die Griffe in einem Bogen über der oberen Brust zusammenführen.', 'Langsam öffnen.']),
    // Rücken
    _item('latziehen_gestreckt_einarmig', 'Einarmiges Latziehen mit gestrecktem Arm', MuscleGroup.back, [], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem hohen Kabel stehen, Griff in einer Hand, Arm gestreckt.', 'Den Arm fast gestreckt in einem Bogen zum Oberschenkel ziehen.', 'Langsam zurückführen; Seite wechseln.']),
    _item('latziehen_geraet_untergriff', 'Latziehen am Gerät mit Untergriff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.machine], 8, 12, compound: true, ['Oberschenkel unter dem Polster fixieren, Griffe im Untergriff.', 'Die Griffe zur Brust ziehen, Ellbogen nach unten.', 'Langsam strecken.']),
    _item('latziehen_untergriff', 'Latziehen mit Untergriff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable], 8, 12, compound: true, ['Oberschenkel unter dem Polster fixieren, Stange schulterbreit im Untergriff.', 'Die Stange zur oberen Brust ziehen, Ellbogen dicht am Körper nach unten.', 'Langsam nach oben führen.']),
    _item('klimmzug_untergriff', 'Klimmzug mit Untergriff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.pullupBar], 5, 10, tracking: ExerciseTracking.reps, compound: true, ['Stange schulterbreit im Untergriff greifen und hängen.', 'Hochziehen, bis das Kinn über der Stange ist, Ellbogen nach unten.', 'Kontrolliert ablassen, bis die Arme gestreckt sind.']),
    _item('klimmzug_eng', 'Klimmzug mit engem Griff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.pullupBar], 5, 10, tracking: ExerciseTracking.reps, compound: true, ['Stange oder Parallelgriff eng fassen und hängen.', 'Hochziehen, bis das Kinn über der Stange ist.', 'Kontrolliert ablassen.']),
    _item('latziehen_eng', 'Latziehen mit engem Griff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable], 8, 12, compound: true, ['Oberschenkel unter dem Polster fixieren, engen Parallelgriff fassen.', 'Den Griff zur Brust ziehen, Oberkörper leicht zurückgelehnt.', 'Langsam nach oben führen.']),
    _item('latziehen_geraet', 'Latziehen am Gerät', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.machine], 8, 12, compound: true, ['Oberschenkel unter dem Polster fixieren, Griffe breit fassen.', 'Die Griffe zur Brust ziehen, Ellbogen nach unten und hinten.', 'Langsam zurückführen.']),
    _item('latziehen_nacken', 'Latziehen zum Nacken', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable], 8, 12, compound: true, ['Oberschenkel unter dem Polster fixieren, Stange breit greifen.', 'Die Stange mit aufrechtem Oberkörper hinter den Kopf bis zum Nacken ziehen.', 'Langsam nach oben führen. Bei Schulterbeschwerden lieber zur Brust ziehen.']),
    _item('pullover_geraet', 'Pull-over am Gerät', MuscleGroup.back, [MuscleGroup.chest], [Equipment.machine], 10, 15, compound: false, ['Sitz so einstellen, dass die Schultern auf Höhe der Drehachse liegen, Ellbogen an den Polstern.', 'Die Polster in einem Bogen nach unten zu den Hüften drücken.', 'Langsam zurückführen, bis die Arme über dem Kopf sind.']),
    _item('rudern_kurzhanteln_untergriff', 'Rudern mit Kurzhanteln im Untergriff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.dumbbell], 8, 12, compound: true, ['Hüfte beugen, Oberkörper etwa 45° nach vorn, Kurzhanteln im Untergriff.', 'Die Hanteln zur Hüfte ziehen, Ellbogen nah am Körper.', 'Langsam absenken, der Rücken bleibt gerade.']),
    _item('rudern_langhantel_untergriff', 'Langhantelrudern mit Untergriff', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 6, 10, compound: true, ['Hüfte beugen, Oberkörper etwa 45° nach vorn, Stange schulterbreit im Untergriff.', 'Die Stange zum Bauchnabel ziehen, Ellbogen nah am Körper.', 'Langsam absenken.']),
    _item('rudern_langhantel_untergriff_schraegbank', 'Langhantelrudern mit Untergriff auf der Schrägbank', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: true, ['Bäuchlings auf eine Schrägbank legen, Stange unter der Bank im Untergriff.', 'Die Stange zur Bank ziehen, Ellbogen nah am Körper.', 'Langsam absenken.']),
    _item('rudern_kabel_einarmig_sitzend', 'Einarmiges Rudern am Kabel sitzend', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable], 8, 12, compound: true, ['Aufrecht vor dem Kabel sitzen, Griff in einer Hand, Arm gestreckt.', 'Den Griff zur Hüfte ziehen, ohne den Oberkörper zu drehen.', 'Langsam strecken; Seite wechseln.']),
    _item('rudern_kabel_einarmig', 'Einarmiges Rudern am Kabel', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.cable], 8, 12, compound: true, ['In Schrittstellung vor dem Kabel stehen, Griff in einer Hand auf Brusthöhe.', 'Den Griff zur Seite der Brust ziehen, Ellbogen nach hinten.', 'Langsam strecken; Seite wechseln.']),
    _item('rudern_geraet', 'Rudern am Gerät sitzend', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.machine], 8, 12, compound: true, ['Brust an das Polster, Griffe mit gestreckten Armen fassen.', 'Die Griffe zum Körper ziehen und die Schulterblätter zusammenführen.', 'Langsam zurückführen.']),
    _item('rudern_geraet_breit', 'Rudern am Gerät mit breitem Griff', MuscleGroup.back, [MuscleGroup.shoulders], [Equipment.machine], 8, 12, compound: true, ['Brust an das Polster, die breiten Griffe fassen.', 'Mit abgespreizten Ellbogen zum Körper ziehen.', 'Langsam zurückführen.']),
    _item('rudern_kabel_breit', 'Rudern am Kabel mit breitem Griff', MuscleGroup.back, [MuscleGroup.shoulders], [Equipment.cable], 8, 12, compound: true, ['Aufrecht vor dem Kabel sitzen, breite Stange im Obergriff.', 'Die Stange mit abgespreizten Ellbogen zum Oberbauch ziehen.', 'Langsam strecken.']),
    _item('rudern_kettlebell_einarmig', 'Einarmiges Rudern mit Kettlebell', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.kettlebell], 8, 12, compound: true, step: 4, ['Eine Hand auf einer Bank abstützen, Rücken gerade, Kettlebell in der freien Hand.', 'Die Kettlebell zur Hüfte ziehen.', 'Langsam absenken; Seite wechseln.']),
    _item('rudern_landmine_einarmig', 'Einarmiges Rudern mit Landmine', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: true, ['Seitlich neben dem Ende der Landmine-Stange stehen, Hüfte gebeugt, Stange kurz hinter den Scheiben in einer Hand.', 'Die Stange zur Hüfte ziehen, der Oberkörper bleibt ruhig.', 'Langsam absenken; Seite wechseln.']),
    _item('rudern_landmine', 'Rudern mit Landmine', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: true, ['Über der Landmine-Stange stehen, Griff unter den Scheiben, Hüfte gebeugt, Rücken gerade.', 'Die Stange zur Brust ziehen.', 'Langsam absenken.']),
    _item('liegestuetz_rudern_ball', 'Einarmiges Liegestütz-Rudern am Ball', MuscleGroup.back, [MuscleGroup.core], [Equipment.dumbbell], 8, 12, compound: true, ['Eine Hand auf einem Gymnastikball, in der anderen eine Kurzhantel, Körper in der Liegestützposition.', 'Die Hantel zur Hüfte ziehen, ohne dass der Körper kippt.', 'Langsam absenken; Seite wechseln.']),
    _item('liegestuetz_rudern_kettlebell', 'Liegestütz-Rudern mit Kettlebells', MuscleGroup.back, [MuscleGroup.core], [Equipment.kettlebell], 6, 10, compound: true, step: 4, ['Im Liegestütz auf zwei Kettlebells, Füße etwas breiter als hüftbreit.', 'Abwechselnd eine Kettlebell zur Hüfte ziehen, die Hüfte bleibt ruhig.', 'Absetzen und die Seite wechseln.']),
    _item('liegestuetz_rudern', 'Liegestütz-Rudern mit Kurzhanteln', MuscleGroup.back, [MuscleGroup.core], [Equipment.dumbbell], 6, 10, compound: true, ['Im Liegestütz auf zwei Kurzhanteln, Füße etwas breiter als hüftbreit.', 'Abwechselnd eine Hantel zur Hüfte ziehen, die Hüfte bleibt ruhig.', 'Absetzen und die Seite wechseln.']),
    _item('rudern_langhantel_liegend', 'Langhantelrudern liegend', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: true, ['Bäuchlings auf einer hohen Flachbank liegen, Stange darunter schulterbreit im Obergriff.', 'Die Stange zur Bank ziehen.', 'Langsam absenken.']),
    _item('rudern_langhantel_schraegbank', 'Langhantelrudern auf der Schrägbank', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: true, ['Bäuchlings auf eine Schrägbank legen, Stange darunter im Obergriff.', 'Die Stange zur Bank ziehen, die Schulterblätter zusammenführen.', 'Langsam absenken.']),
    _item('rudern_t_stange', 'Rudern mit T-Stange', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 6, 10, compound: true, ['Über der T-Stange stehen, Griffe fassen, Hüfte gebeugt, Rücken gerade.', 'Die Stange zur Brust ziehen.', 'Langsam absenken.']),
    _item('rudern_t_stange_liegend', 'Rudern mit T-Stange liegend', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.barbell], 8, 12, compound: true, ['Bäuchlings auf das Polster der T-Stange legen, Griffe fassen.', 'Die Griffe zur Brust ziehen.', 'Langsam absenken.']),
    _item('rudern_multipresse', 'Rudern an der Multipresse', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.machine], 8, 12, compound: true, ['Hüfte beugen, Oberkörper etwa 45° nach vorn, Stange der Multipresse schulterbreit fassen.', 'Die Stange zum Bauchnabel ziehen.', 'Langsam absenken.']),
    _item('rudern_kurzhanteln', 'Rudern mit Kurzhanteln', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.dumbbell], 8, 12, compound: true, ['Hüfte beugen, Oberkörper etwa 45° nach vorn, Kurzhanteln hängen, Handflächen zueinander.', 'Beide Hanteln zur Hüfte ziehen.', 'Langsam absenken, der Rücken bleibt gerade.']),
    _item('rudern_kurzhanteln_schraegbank', 'Rudern mit Kurzhanteln auf der Schrägbank', MuscleGroup.back, [MuscleGroup.biceps], [Equipment.dumbbell], 8, 12, compound: true, ['Bäuchlings auf eine Schrägbank legen, Kurzhanteln hängen.', 'Die Hanteln zur Hüfte ziehen, die Schulterblätter zusammenführen.', 'Langsam absenken.']),
    _item('rueckenstrecker_geraet', 'Rückenstrecker am Gerät', MuscleGroup.back, [MuscleGroup.legs], [Equipment.machine], 10, 15, compound: false, ['Sitz so einstellen, dass das Polster am oberen Rücken liegt, Füße fest.', 'Den Oberkörper gegen den Widerstand nach hinten strecken.', 'Langsam nach vorn zurückführen.']),
    _item('rueckenstrecker_ball', 'Rückenstrecker am Gymnastikball', MuscleGroup.back, [MuscleGroup.legs], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: false, ['Bäuchlings mit der Hüfte auf dem Gymnastikball, Füße an der Wand oder breit am Boden.', 'Den Oberkörper bis zur Linie mit den Beinen anheben.', 'Langsam über den Ball absenken.']),
    _item('superman', 'Superman', MuscleGroup.back, [MuscleGroup.legs], [Equipment.bodyweight], 10, 15, tracking: ExerciseTracking.reps, compound: false, ['Bäuchlings am Boden liegen, Arme nach vorn gestreckt.', 'Arme, Brust und Beine gleichzeitig leicht anheben.', 'Kurz halten und ablegen.']),
    _item('zercher_rueckenstrecker', 'Zercher-Rückenstrecker mit Langhantel', MuscleGroup.back, [MuscleGroup.legs], [Equipment.barbell], 8, 12, compound: false, ['Auf der Hyperextension-Bank liegen, die Stange in den Ellbogenbeugen vor der Brust.', 'Den Oberkörper bis zur Linie mit den Beinen anheben.', 'Langsam absenken.']),
    _item('jefferson_curl', 'Jefferson Curls', MuscleGroup.back, [MuscleGroup.legs], [Equipment.bodyweight], 8, 12, tracking: ExerciseTracking.reps, compound: false, ['Auf einer erhöhten Fläche stehen, Beine gestreckt.', 'Vom Kopf her Wirbel für Wirbel nach unten einrollen, bis die Hände unter die Füße reichen.', 'Langsam Wirbel für Wirbel aufrollen; nur so weit, wie es ohne Schmerzen geht.']),
    _item('jefferson_curl_kurzhanteln', 'Jefferson Curls mit Kurzhanteln', MuscleGroup.back, [MuscleGroup.legs], [Equipment.dumbbell], 8, 12, compound: false, step: 1, ['Auf einer erhöhten Fläche stehen, Beine gestreckt, leichte Kurzhanteln vor den Oberschenkeln.', 'Vom Kopf her Wirbel für Wirbel nach unten einrollen, die Hanteln hängen nah an den Beinen.', 'Langsam Wirbel für Wirbel aufrollen; nur mit wenig Gewicht.']),
    _item('jefferson_curl_langhantel', 'Jefferson Curls mit Langhantel', MuscleGroup.back, [MuscleGroup.legs], [Equipment.barbell], 8, 12, compound: false, ['Auf einer erhöhten Fläche stehen, Beine gestreckt, eine leichte Stange vor den Oberschenkeln.', 'Vom Kopf her Wirbel für Wirbel nach unten einrollen, die Stange gleitet an den Beinen entlang.', 'Langsam Wirbel für Wirbel aufrollen; nur mit wenig Gewicht.']),
    // Kreuzheben, Swings, Reißen und Burpees
    _item('kreuzheben_hex', 'Kreuzheben mit Hex-Stange', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.forearms], [Equipment.barbell], 5, 8, compound: true, step: 5, ['In die Mitte der Hex-Stange stellen, Füße hüftbreit, die Griffe seitlich fassen.', 'Mit geradem Rücken aus Beinen und Hüfte aufrichten.', 'Kontrolliert absetzen, die Stange bleibt in der Körpermitte.']),
    _item('kreuzheben_multipresse', 'Kreuzheben an der Multipresse', MuscleGroup.legs, [MuscleGroup.back], [Equipment.machine], 6, 10, compound: true, ['Unter der Stange der Multipresse stehen, Stange schulterbreit greifen, Rücken gerade.', 'Aus Beinen und Hüfte aufrichten, die Stange läuft in der Führung.', 'Kontrolliert absenken, ohne den Rücken zu runden.']),
    _item('kreuzheben_kurzhanteln', 'Kreuzheben mit Kurzhanteln', MuscleGroup.legs, [MuscleGroup.back], [Equipment.dumbbell], 6, 10, compound: true, ['Kurzhanteln seitlich neben den Füßen, Hüfte zurück, Rücken gerade.', 'Aus Beinen und Hüfte aufrichten, die Hanteln bleiben nah am Körper.', 'Kontrolliert absenken.']),
    _item('zercher_kreuzheben', 'Zercher-Kreuzheben mit Langhantel', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.core], [Equipment.barbell], 5, 8, compound: true, ['Die Stange von Blöcken oder einem tiefen Rack in die Ellbogenbeugen nehmen, die Hände vor der Brust verschränkt.', 'Mit aufrechtem Oberkörper aus Beinen und Hüfte aufrichten.', 'Kontrolliert absenken, der Rücken bleibt gerade.']),
    _item('kreuzheben_gestreckt', 'Kreuzheben mit gestreckten Beinen', MuscleGroup.legs, [MuscleGroup.back], [Equipment.barbell], 8, 12, compound: true, ['Aufrecht stehen, Stange schulterbreit, Knie fast gestreckt.', 'Die Stange mit geradem Rücken bis knapp unter die Knie senken, die Hüfte schiebt nach hinten.', 'Mit Gesäß und Beinbeugern aufrichten.']),
    _item('kreuzheben_gestreckt_kurzhanteln', 'Kreuzheben mit gestreckten Beinen und Kurzhanteln', MuscleGroup.legs, [MuscleGroup.back], [Equipment.dumbbell], 8, 12, compound: true, ['Aufrecht stehen, Kurzhanteln vor den Oberschenkeln, Knie fast gestreckt.', 'Die Hanteln mit geradem Rücken an den Beinen entlang senken, die Hüfte schiebt nach hinten.', 'Mit Gesäß und Beinbeugern aufrichten.']),
    _item('sumo_kreuzheben', 'Sumo-Kreuzheben', MuscleGroup.legs, [MuscleGroup.back], [Equipment.barbell], 5, 8, compound: true, step: 5, ['Sehr breiter Stand, Zehen nach außen, Stange zwischen den Beinen schulterbreit greifen.', 'Mit aufrechtem Oberkörper die Knie nach außen drücken und aufrichten.', 'Kontrolliert absetzen.']),
    _item('rumaenisches_kreuzheben_kettlebell', 'Rumänisches Kreuzheben mit Kettlebells', MuscleGroup.legs, [MuscleGroup.back], [Equipment.kettlebell], 8, 12, compound: true, step: 4, ['Je eine Kettlebell vor den Oberschenkeln, Knie leicht gebeugt.', 'Die Hüfte nach hinten schieben und die Kettlebells an den Beinen entlang senken, Rücken gerade.', 'Mit dem Gesäß aufrichten.']),
    _item('rumaenisches_kreuzheben_kurzhanteln', 'Rumänisches Kreuzheben mit Kurzhanteln', MuscleGroup.legs, [MuscleGroup.back], [Equipment.dumbbell], 8, 12, compound: true, ['Kurzhanteln vor den Oberschenkeln, Knie leicht gebeugt.', 'Die Hüfte nach hinten schieben und die Hanteln an den Beinen entlang senken, Rücken gerade.', 'Mit dem Gesäß aufrichten.']),
    _item('swing_kurzhantel', 'Swing mit Kurzhantel', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.core], [Equipment.dumbbell], 10, 20, compound: true, ['Eine Kurzhantel an einem Ende mit beiden Händen fassen, Füße etwas breiter als schulterbreit.', 'Die Hüfte zurückschieben, die Hantel zwischen die Beine schwingen und mit einem kräftigen Hüftstoß auf Brusthöhe bringen.', 'Die Arme lenken nur; die Hantel zurückschwingen lassen und direkt weiter.']),
    _item('swing_kettlebell_einarmig', 'Einarmiger Kettlebell Swing', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.core], [Equipment.kettlebell], 10, 15, compound: true, step: 4, ['Die Kettlebell mit einer Hand fassen, Füße etwas breiter als schulterbreit.', 'Mit einem kräftigen Hüftstoß auf Brusthöhe schwingen, die Schulter bleibt unten.', 'Zurückschwingen lassen; Seite wechseln.']),
    _item('reissen', 'Reißen mit Langhantel', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.barbell], 3, 6, compound: true, ['Die Stange über der Fußmitte sehr breit greifen, Rücken gerade, Hüfte tief.', 'Die Stange explosiv vom Boden ziehen, Hüfte und Knie strecken und sie in einem Zug über den Kopf bringen.', 'In der Hocke mit gestreckten Armen fangen, aufstehen und kontrolliert absetzen.']),
    _item('reissen_kettlebell_einarmig', 'Einarmiges Reißen mit Kettlebell', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.kettlebell], 5, 10, compound: true, step: 4, ['Die Kettlebell zwischen den Füßen, Hüfte zurückschieben und den Griff mit einer Hand fassen.', 'Die Kettlebell schwingen, explosiv die Hüfte strecken und sie in einem Zug über den Kopf ziehen.', 'Oben mit gestrecktem Arm stabilisieren, zurückschwingen lassen; Seite wechseln.']),
    _item('reissen_kurzhantel_einarmig', 'Einarmiges Reißen mit Kurzhantel', MuscleGroup.legs, [MuscleGroup.back, MuscleGroup.shoulders], [Equipment.dumbbell], 5, 10, compound: true, ['Die Kurzhantel zwischen den Füßen, Hüfte zurück, Rücken gerade, Hantel mit einer Hand fassen.', 'Explosiv Hüfte und Knie strecken und die Hantel nah am Körper in einem Zug über den Kopf bringen.', 'Oben stabilisieren und kontrolliert absenken; Seite wechseln.']),
    _item('burpees', 'Burpees', MuscleGroup.legs, [MuscleGroup.chest, MuscleGroup.core], [Equipment.bodyweight], 8, 15, tracking: ExerciseTracking.reps, compound: true, ['Aus dem Stand in die Hocke gehen und die Hände aufsetzen.', 'Die Füße in den Liegestütz springen, einen Liegestütz machen und die Füße zurück zu den Händen springen.', 'Explosiv nach oben springen und die Arme über den Kopf strecken.']),
    // Shrugs und aufrechtes Rudern
    _item('shrugs_geraet', 'Shrugs am Gerät', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.machine], 8, 12, compound: false, ['Unter die Polster des Geräts stellen oder setzen, Arme gestreckt an den Griffen.', 'Die Schultern gerade nach oben zu den Ohren ziehen.', 'Kurz halten und langsam senken.']),
    _item('shrugs_multipresse', 'Shrugs an der Multipresse', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.machine], 8, 12, compound: false, ['Vor der Stange der Multipresse stehen, Stange schulterbreit mit gestreckten Armen.', 'Die Schultern gerade nach oben zu den Ohren ziehen.', 'Kurz halten und langsam senken.']),
    _item('shrugs_hex', 'Shrugs mit Hex-Stange', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.barbell], 8, 12, compound: false, ['In der Hex-Stange stehen, die Griffe seitlich mit gestreckten Armen.', 'Die Schultern gerade nach oben zu den Ohren ziehen.', 'Kurz halten und langsam senken.']),
    _item('shrugs_kurzhanteln', 'Shrugs mit Kurzhanteln', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.dumbbell], 8, 12, compound: false, ['Aufrecht stehen, Kurzhanteln seitlich an gestreckten Armen.', 'Die Schultern gerade nach oben zu den Ohren ziehen.', 'Kurz halten und langsam senken.']),
    _item('aufrechtes_rudern_sz', 'Aufrechtes Rudern mit SZ-Stange', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.barbell], 8, 12, compound: false, ['Aufrecht stehen, SZ-Stange an den inneren Biegungen vor den Oberschenkeln.', 'Die Stange nah am Körper bis knapp unter die Brust ziehen, die Ellbogen führen nach außen oben.', 'Langsam absenken; bei Schulterbeschwerden breiter greifen oder auslassen.']),
    _item('aufrechtes_rudern_kabel', 'Aufrechtes Rudern am Kabel', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.cable], 10, 15, compound: false, step: 1.25, ['Vor dem tiefen Kabel stehen, Stange im Obergriff vor den Oberschenkeln.', 'Die Stange nah am Körper bis knapp unter die Brust ziehen, die Ellbogen führen nach außen oben.', 'Langsam absenken; bei Schulterbeschwerden breiter greifen oder auslassen.']),
    _item('aufrechtes_rudern_kettlebell', 'Aufrechtes Rudern mit Kettlebell', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.kettlebell], 10, 15, compound: false, step: 4, ['Aufrecht stehen, eine Kettlebell mit beiden Händen am Griff vor den Oberschenkeln.', 'Die Kettlebell nah am Körper bis knapp unter die Brust ziehen, die Ellbogen führen nach außen oben.', 'Langsam absenken; bei Schulterbeschwerden breiter greifen oder auslassen.']),
    _item('aufrechtes_rudern_kurzhanteln', 'Aufrechtes Rudern mit Kurzhanteln', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Aufrecht stehen, Kurzhanteln im Obergriff vor den Oberschenkeln.', 'Die Hanteln nah am Körper bis auf Brusthöhe ziehen, die Ellbogen führen nach außen oben.', 'Langsam absenken; bei Schulterbeschwerden breiter greifen oder auslassen.']),
    _item('aufrechtes_rudern_einarmig', 'Einarmiges aufrechtes Rudern mit Kurzhantel', MuscleGroup.shoulders, [MuscleGroup.back], [Equipment.dumbbell], 10, 15, compound: false, step: 1, ['Aufrecht stehen, eine Kurzhantel im Obergriff vor dem Oberschenkel.', 'Die Hantel nah am Körper bis auf Brusthöhe ziehen, der Ellbogen führt nach außen oben.', 'Langsam absenken; Seite wechseln.']),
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
