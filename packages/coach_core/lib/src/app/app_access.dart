import '../calendar/calendar_day.dart';
import '../gym/exercise_library.dart';
import 'app_edition.dart';

/// Abo der Store-Ausgabe. Es gibt genau eines, darin ist alles enthalten.
enum AppPlan { free, plus }

/// Was hinter dem Abo liegt; der Kaufbildschirm nennt damit den Anlass.
enum PlusFeature {
  exercises,
  motions,
  routines,
  customExercises,
  gymHistory,
  progression,
  muscleMap,
  gymPlan,
  endurancePlan,
  trainingTargets,
  indoor,
  coach,
}

/// Was mit welcher Ausgabe und welchem Abo geht. Alle Grenzen der kostenlosen Fassung stehen hier; Screens und Dienste
/// fragen nur ab. Die private App hat immer alles.
///
/// Mitschreiben ist nie begrenzt, und Vorhandenes bleibt nach dem Ende des Abos benutzbar: Begrenzt wird nur, was neu
/// dazukommt oder angezeigt wird. Gelöscht wird nichts.
final class AppAccess {
  const AppAccess({required this.edition, required this.plan});

  final AppEdition edition;
  final AppPlan plan;

  /// Die private App: keine Grenzen.
  static const everything = AppAccess(edition: AppEdition.private, plan: AppPlan.free);

  static const freeRoutines = 3;
  static const freeCustomExercises = 3;
  static const freeHistoryMonths = 3;
  static const freeProgressionsPerWorkout = 1;

  /// KI-Trainingspläne: kostenlos einer zum Ausprobieren, im Abo je Kalendermonat.
  static const freeGymPlans = 1;
  static const plusGymPlansPerMonth = 2;

  /// KI-Aufgaben ohne Abo: Mahlzeiten erfassen und der eine Trainingsplan. Wie viele davon gehen, zählt der Worker
  /// (`worker/src/quota.ts`), er entscheidet am Ende.
  static const freeTasks = {'meal_analyze', 'meal_leftovers', 'nutrition_label', 'meal_amend', 'gym_plan', 'ping'};

  bool get hasEverything => edition == AppEdition.private || plan == AppPlan.plus;

  /// Ist diese Übung frei? Eigene Übungen gehören immer der Person.
  bool canUseExercise(ExerciseInfo exercise) =>
      hasEverything || exercise.isCustom || freeExercises.contains(exercise.id);

  bool canShowMotion(String exerciseID) => hasEverything || freeMotions.contains(exerciseID);

  /// Passt zu [existing] vorhandenen Plänen noch [adding] weitere? Überzählige aus der Abo-Zeit bleiben
  /// bearbeitbar.
  bool canAddRoutines(int existing, {int adding = 1}) => hasEverything || existing + adding <= freeRoutines;

  /// Fertige Vorschläge übernehmen: Der ganze Startplan geht immer, auch mit mehr Plänen als sonst frei sind. Sobald
  /// eigene Pläne dabei sind, zählt die normale Grenze.
  bool canAdoptTemplates({required Iterable<String> existing, required Iterable<String> templates, int adding = 1}) {
    final names = templates.toSet();
    return existing.every(names.contains) || canAddRoutines(existing.length, adding: adding);
  }

  bool canAddCustomExercise(int existing) => hasEverything || existing < freeCustomExercises;

  bool canAsk(String task) => hasEverything || freeTasks.contains(task);

  /// Ausdauerplan erstellen und täglich anpassen lassen. Ein vorhandener Plan bleibt ohne Abo sichtbar und hakt
  /// Erledigtes weiter ab.
  bool get hasEndurancePlan => hasEverything;

  /// Tagesziele nach Training; ohne Abo gilt jeden Tag das feste Ziel aus Grundbedarf und Ernährungsziel.
  bool get hasTrainingTargets => hasEverything;

  /// AIronQuads. Gefahrenes bleibt im Verlauf.
  bool get hasIndoor => hasEverything;

  /// Muskelkarte, Volumen und Erholung je Muskel.
  bool get hasMuscleMap => hasEverything;

  /// Erster Tag, den der Gym-Verlauf zeigt; `null` = alles.
  CalendarDay? historyStart(CalendarDay today) => hasEverything ? null : _monthsBefore(today, freeHistoryMonths);

  bool showsHistory(CalendarDay day, {required CalendarDay today}) {
    final start = historyStart(today);
    return start == null || day >= start;
  }

  /// Gleicher Tag [months] Monate früher; am Monatsende der letzte Tag, den es dort gibt.
  static CalendarDay _monthsBefore(CalendarDay day, int months) {
    final last = DateTime.utc(day.year, day.month - months + 1, 0);
    return CalendarDay(last.year, last.month, day.day < last.day ? day.day : last.day);
  }

  /// Übungen der Einheit mit Steigerungsvorschlag: kostenlos die ersten, die überhaupt eine Steigerung haben, damit
  /// der Vorschlag jedes Mal etwas zeigt.
  Set<String> progressionExercises(Iterable<String> withSuggestion) =>
      (hasEverything ? withSuggestion : withSuggestion.take(freeProgressionsPerWorkout)).toSet();

  /// Darf ein weiterer KI-Trainingsplan erstellt werden? [created] sind die Tage der bisherigen Pläne.
  bool canCreateGymPlan(Iterable<CalendarDay> created, {required CalendarDay today}) {
    if (edition == AppEdition.private) return true;
    if (plan == AppPlan.free) return created.length < freeGymPlans;
    return created.where((day) => day.year == today.year && day.month == today.month).length < plusGymPlansPerMonth;
  }

  /// Freie Alternative zu einer gesperrten Übung: gleicher Muskel, möglichst gleiches Gerät. Im laufenden Training
  /// steht sie statt eines Kaufhinweises.
  ExerciseInfo? freeAlternative(ExerciseInfo exercise) {
    final sameMuscle = ExerciseLibrary.all.where(
      (item) => item.group == exercise.group && item.id != exercise.id && freeExercises.contains(item.id),
    );
    int score(ExerciseInfo item) =>
        (item.equipment.any(exercise.equipment.contains) ? 2 : 0) + (item.compound == exercise.compound ? 1 : 0);
    ExerciseInfo? best;
    for (final item in sameMuscle) {
      if (best == null || score(item) > score(best)) best = item;
    }
    return best;
  }

  /// Freie Übungen: für jeden Muskel und jedes übliche Gerät etwas, dazu alles aus den fertigen Trainingsplänen.
  static const Set<String> freeExercises = {
    // Brust
    'bankdruecken', 'kurzhantel_bankdruecken', 'schraegbankdruecken', 'kurzhantel_schraegbankdruecken',
    'brustpresse', 'fliegende', 'liegestuetze', 'fliegende_geraet', 'fliegende_kabel', 'bankdruecken_multipresse',
    'liegestuetze_knie', 'dips_brust', 'brustpresse_band', 'floor_press_kurzhanteln', 'bankdruecken_kabel',
    // Rücken
    'klimmzug', 'latziehen', 'latziehen_einarmig', 'rudern_langhantel', 'rudern_kurzhantel', 'rudern_kabel',
    'rudern_koerpergewicht', 'kabel_pullover', 'rueckenstrecker', 'klimmzug_untergriff', 'klimmzug_band',
    'klimmzug_geraet', 'latziehen_eng', 'latziehen_geraet', 'rudern_geraet', 'rudern_t_stange',
    'rudern_kettlebell_einarmig', 'superman', 'rudern_band', 'latziehen_band',
    // Schultern
    'schulterdruecken', 'kurzhantel_schulterdruecken', 'seitheben', 'frontheben', 'reverse_fly', 'face_pull',
    'aufrechtes_rudern', 'shrugs', 'schulterdruecken_geraet', 'schulterdruecken_multipresse', 'seitheben_kabel',
    'seitheben_geraet', 'reverse_fly_geraet', 'schulterdruecken_kettlebell_einarmig', 'pike_liegestuetze',
    'schulterdruecken_band', 'band_pull_apart', 'shrugs_kurzhanteln',
    // Arme
    'bizeps_curl', 'kurzhantel_curl', 'hammer_curl', 'curl_geraet', 'curl_schraegbank', 'preacher_geraet',
    'konzentrations_curl', 'konzentrations_curl_kettlebell', 'curl_band', 'trizeps_pushdown', 'trizepsstrecken',
    'dips', 'trizeps_geraet', 'dips_bank', 'dips_geraet', 'bankdruecken_eng', 'kickback', 'trizeps_kabel_hoch',
    'trizeps_band', 'handgelenk_curl', 'reverse_curl', 'aushaengen', 'farmers_walk_kurzhanteln',
    'farmers_walk_kettlebell', 'handgelenk_curl_kabel',
    // Beine
    'kniebeuge', 'goblet_squat', 'beinpresse', 'ausfallschritt', 'bulgarische_kniebeuge', 'rumaenisches_kreuzheben',
    'kreuzheben', 'hueftstoss', 'beinstrecken', 'beinbeugen', 'wadenheben', 'kettlebell_swing',
    'kniebeuge_koerpergewicht', 'kniebeuge_multipresse', 'beinpresse_45', 'frontkniebeuge', 'beinbeugen_liegend',
    'beckenheben', 'adduktoren_geraet', 'abduktoren_geraet', 'wadenheben_sitzend', 'wadenheben_koerpergewicht',
    'step_ups', 'ausfallschritt_rueckwaerts', 'hackenschmidt', 'kreuzheben_kurzhanteln', 'seitgang_band',
    'hueftstrecken_kabel', 'burpees', 'kniebeuge_band', 'wandsitz',
    // Bauch
    'plank', 'seitstuetz', 'dead_bug', 'crunch', 'crunch_geraet', 'beinheben', 'pallof', 'rotation', 'crunch_kabel',
    'bergsteiger', 'russische_drehungen', 'fahrrad_crunch', 'situp', 'bird_dog', 'ab_roller',
    'seitbeugen_kurzhantel', 'russische_drehungen_kettlebell', 'knieheben_haengend', 'rollout_langhantel',
  };

  /// Freie 3D-Animationen: die Grundübungen.
  static const Set<String> freeMotions = {
    // Grundübungen
    'bankdruecken', 'kurzhantel_bankdruecken', 'schraegbankdruecken', 'liegestuetze', 'klimmzug', 'latziehen',
    'rudern_langhantel', 'rudern_kabel', 'schulterdruecken', 'kurzhantel_schulterdruecken', 'seitheben',
    'bizeps_curl', 'trizeps_pushdown', 'dips', 'kniebeuge', 'beinpresse', 'ausfallschritt',
    'rumaenisches_kreuzheben', 'kreuzheben', 'plank',
  };
}
