import 'package:collection/collection.dart';

import '../ai/insights.dart';
import '../calendar/calendar_day.dart';
import '../gym/exercise_library.dart';
import '../gym/gym_coach.dart';
import '../gym/routine.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../nutrition/food_search.dart';
import '../profile/race_entry.dart';
import '../profile/schedule_check.dart';
import '../profile/user_profile.dart';
import '../profile/week_schedule.dart';
import '../trainer/custom_workout.dart';
import '../util/enum_codec.dart';
import '../util/text_prefix.dart';
import 'bike_workout_import.dart';
import 'import_json.dart';
import 'markdown_plan.dart';
import 'season_plan_exchange.dart';

enum RoutineMode implements RawEnum {
  add('ergaenzen'),
  replace('ersetzen');

  const RoutineMode(this.rawValue);

  @override
  final String rawValue;
}

enum ScheduleScope implements RawEnum {
  permanent('dauerhaft'),
  nextWeek('naechste_woche');

  const ScheduleScope(this.rawValue);

  @override
  final String rawValue;
}

/// Vorschau eines Imports, bevor etwas übernommen wird.
final class ImportPreview {
  ImportPreview();

  List<Routine> routines = [];
  RoutineMode routineMode = RoutineMode.add;
  WeekSchedule? schedule;
  ScheduleScope scheduleScope = ScheduleScope.permanent;

  /// Einheiten nur für die laufende Woche (z. B. Tabelle „Diese Woche“), je genanntem Tag; nicht genannte Tage
  /// bleiben, wie sie sind.
  Map<Weekday, List<SessionSlot>> currentWeek = {};
  List<String> notes = [];

  /// Empfehlungen der externen KI für den Bereich „KI“ (gleiche ID wie eine bestehende = ersetzt sie).
  List<Insight> insights = [];

  /// IDs bestehender Empfehlungen, die die externe KI für falsch oder überholt hält.
  List<String> dismiss = [];

  /// Name des Modells laut Antwort (sonst „Externe KI“).
  String model = CoachImport.externalModel;

  /// Was die Regeln geändert oder verworfen haben.
  List<String> corrections = [];

  /// Hinweise der Regeln zum Ergebnis (z. B. Wochenvolumen, Plan-Prüfung).
  List<String> ruleNotes = [];

  /// Geprüfte Änderungen am Saisonplan (Schwimmen, Rad/Zwift, Laufeinheiten einzelner Wochen).
  List<SeasonChangeProposal> seasonChanges = [];

  /// Rad-Workouts für „Eigene Workouts“ in AIronQuads (`rad_workouts` und eigene Rad-Schritte im Saisonplan).
  List<ImportedBikeWorkout> bikeWorkouts = [];

  /// Neue oder geänderte Wettkämpfe für die Wettkampfliste (`wettkaempfe`).
  List<RaceEntry> races = [];

  bool get isEmpty =>
      routines.isEmpty &&
      schedule == null &&
      currentWeek.isEmpty &&
      notes.isEmpty &&
      insights.isEmpty &&
      dismiss.isEmpty &&
      seasonChanges.isEmpty &&
      bikeWorkouts.isEmpty &&
      races.isEmpty;
}

/// Fehler beim Lesen der KI-Antwort.
enum ImportError implements Exception {
  noBlock(
    'Kein Plan im App-Format gefunden (Trainingspläne, Wochenplan, Saisonplan oder Hinweise). Bitte die ganze Antwort der KI '
    'einfügen. Hilft das nicht: die KI bitten, das Ergebnis „als ironludi-Block wie in der Export-Datei“ auszugeben.',
  ),
  invalidJSON(
    'Der ironludi-Block ließ sich nicht lesen. Bitte die KI bitten, den Block noch einmal vollständig auszugeben.',
  );

  const ImportError(this._message);

  final String _message;
  String get message => tr(_message);

  @override
  String toString() => message;
}

/// Was mit einer vorgeschlagenen Routine passiert.
enum RoutineChoice implements RawEnum {
  /// Gleichnamige bestehende Routine überschreiben.
  replace('Bestehende ersetzen'),

  /// Zusätzlich anlegen; bestehende bleiben unverändert.
  add('Zusätzlich anlegen'),

  /// Nicht übernehmen.
  skip('Nicht übernehmen');

  const RoutineChoice(this._label);

  final String _label;
  String get label => tr(_label);

  @override
  String get rawValue => name;

  String get id => rawValue;
}

/// Entscheidung der Person, was aus dem Vorschlag übernommen wird.
final class ImportSelection {
  ImportSelection();

  Map<String, RoutineChoice> routines = {};

  /// Alle bisherigen Routinen löschen und nur die übernommenen behalten.
  bool replaceAllRoutines = false;
  bool schedule = true;
  ScheduleScope scheduleScope = ScheduleScope.permanent;

  /// Tage, deren Vorschlag übernommen wird (die anderen bleiben wie bisher).
  Set<Weekday> scheduleDays = {};

  /// Einheiten für die laufende Woche übernehmen.
  bool currentWeek = true;

  /// Indizes der übernommenen Hinweise.
  Set<int> notes = {};

  /// IDs der übernommenen Empfehlungen (eine bestehende mit derselben ID wird überschrieben).
  Set<String> insights = {};

  /// IDs bestehender Empfehlungen, die als verworfen markiert werden.
  Set<String> dismiss = {};

  /// IDs der übernommenen Saisonplan-Änderungen (`SeasonChangeProposal.id`).
  Set<String> seasonChanges = {};

  /// IDs der Rad-Workouts, die unter „Eigene Workouts“ gespeichert werden.
  Set<String> bikeWorkouts = {};

  /// IDs der übernommenen Wettkämpfe.
  Set<String> races = {};

  /// Vorschlag: gleichnamige Routinen ersetzen, neue hinzufügen; Wochenplan und Hinweise wie von der KI.
  static ImportSelection defaults(
    ImportPreview preview, {
    required List<Routine> existing,
    WeekSchedule? currentSchedule,
    List<Insight> existingInsights = const [],
  }) {
    final selection = ImportSelection();
    final names = {for (final routine in existing) routine.name};
    for (final routine in preview.routines) {
      selection.routines[routine.id] = names.contains(routine.name) ? RoutineChoice.replace : RoutineChoice.add;
    }
    selection
      ..replaceAllRoutines = preview.routineMode == RoutineMode.replace
      ..schedule = preview.schedule != null
      ..scheduleScope = preview.scheduleScope
      ..currentWeek = preview.currentWeek.isNotEmpty;
    if (preview.schedule case final schedule?) {
      selection.scheduleDays = CoachImport.changedDays(schedule, from: currentSchedule ?? WeekSchedule()).toSet();
    }
    selection.notes = {for (var index = 0; index < preview.notes.length; index++) index};
    // Empfehlungen: übernehmen, außer sie überschreiben eine noch gültige Empfehlung der Regeln (Regeln entscheiden –
    // überschreiben geht trotzdem, aber nur ausdrücklich). Verwerfen nur bei KI-Empfehlungen vorausgewählt.
    final byID = {for (final insight in existingInsights) insight.id: insight};
    selection.insights = {
      for (final insight in preview.insights)
        if (byID[insight.id]?.origin != InsightOrigin.rules) insight.id,
    };
    selection.dismiss = {
      for (final id in preview.dismiss)
        if (byID[id] case final existing? when existing.origin == InsightOrigin.ai) id,
    };
    selection.seasonChanges = {for (final proposal in preview.seasonChanges) proposal.id};
    selection.bikeWorkouts = {for (final workout in preview.bikeWorkouts) workout.id};
    selection.races = {for (final race in preview.races) race.id};
    return selection;
  }

  RoutineChoice choice(Routine routine) => routines[routine.id] ?? RoutineChoice.add;
}

/// Import der Antwort einer externen KI (ChatGPT, Gemini, Claude) aus dem Format, das `CoachExport` vorgibt: ein
/// Codeblock ```ironludi … ``` mit JSON. Die KI schlägt vor, die Regeln prüfen: nur bekannte Übungen der eigenen
/// Ausstattung, Grenzen für Sätze, Wiederholungen, Pausen und Gewicht, Wochenvolumen; Wochenplan nur im eigenen
/// Plan. Nichts wird übernommen, bevor die Vorschau bestätigt ist.
abstract final class CoachImport {
  /// Modellname, wenn die Antwort keinen nennt.
  static const externalModel = 'Externe KI';

  /// JSON der Antwort: bevorzugt der ```ironludi-Block, sonst jeder Block bzw. der ganze Text mit passenden
  /// Schlüsseln – nachsichtig gelesen ([ImportJson]: Kommentare, Kommas, „“, englische Schlüssel). Wirft [ImportError].
  static JsonValue block(String text) {
    final found = ImportJson.find(text);
    if (found.json case final json?) return JsonValue(json);
    // Kein JSON: Wochenplan als Markdown-Tabelle (z. B. eine .md-Datei aus Claude).
    if (!found.invalidTagged) {
      if (MarkdownPlan.parse(text) case final table?) return JsonValue(ImportJson.normalize(table));
    }
    if (found.invalidTagged) throw ImportError.invalidJSON;
    throw ImportError.noBlock;
  }

  /// Wirft [ImportError]. [season] nur im Modus Saisonplan: dann werden Änderungen im Block `saisonplan` geprüft.
  static ImportPreview preview(
    String text, {
    required UserProfile profile,
    required Set<Equipment> equipment,
    required List<ExerciseInfo> custom,
    SeasonExchange? season,
    DateTime? now,
  }) {
    final json = block(text);
    final preview = ImportPreview();

    final routines = json['routinen'];
    if (routines != null) {
      preview.routineMode = enumFromRaw(RoutineMode.values, routines['modus']?.stringValue ?? '') ?? RoutineMode.add;
      final list = routines['liste']?.arrayValue ?? routines.arrayValue ?? const <JsonValue>[];
      final weights = <String, double>{};
      final normalized = [
        for (final raw in list)
          if (raw.raw case final Map<dynamic, dynamic> routine)
            {
              ...routine.cast<String, Object?>(),
              if (routine['name'] == null && routine['titel'] != null) 'name': routine['titel'],
              'uebungen': [
                for (final entry in raw['uebungen']?.arrayValue ?? const <JsonValue>[])
                  if (entry.raw case final Map<dynamic, dynamic> item)
                    () {
                      final original = entry['id']?.stringValue ?? entry['name']?.stringValue ?? '';
                      final id = resolve(original, custom: custom);
                      if (id != original.trim()) {
                        if (ExerciseLibrary.info(id, custom: custom) case final info?
                            when info.name.toLowerCase() != original.trim().toLowerCase()) {
                          preview.corrections.add(tr('„{0}“ als {1} übernommen.', [original, info.label]));
                        }
                      }
                      final weight = entry['gewicht']?.doubleValue;
                      if (weight != null && weight >= 0 && weight <= 500) weights[id] = weight;
                      return {...item.cast<String, Object?>(), 'id': id};
                    }()
                  else
                    entry.raw,
              ],
            }
          else
            raw.raw,
      ];
      final request = PlanRequest()
        ..daysPerWeek = 10
        ..minutesPerSession = 120;
      final checked = GymCoach.validatePlan(
        JsonValue({'routinen': normalized}),
        request: request,
        equipment: equipment,
        custom: custom,
        lastWeights: weights,
      );
      preview
        ..routines = checked.routines
        ..corrections.addAll(checked.corrections)
        ..ruleNotes.addAll(checked.notes);
    }

    var plan = json['wochenplan'];
    var currentWeek = json['diese_woche'];
    // „gilt_fuer: diese_woche“ ohne eigenen Wochenplan: nur die laufende Woche.
    if (plan != null && currentWeek == null && _isCurrentWeek(plan['gilt_fuer']?.stringValue)) {
      currentWeek = plan;
      plan = null;
    }
    if ((plan != null || currentWeek != null) && profile.mode == ProfileMode.season) {
      preview.corrections.add(tr('Wochenplan ignoriert: Im Saisonplan stehen die Tage fest.'));
    } else {
      if (plan != null) {
        final scope = _plain(plan['gilt_fuer']?.stringValue ?? '');
        preview.scheduleScope = scope.contains('naechste') || scope.contains('next')
            ? ScheduleScope.nextWeek
            : ScheduleScope.permanent;
        // Vollständiger Plan (Tabelle oder „vollstaendig“: true): ersetzt alle Tage, nicht genannte sind frei.
        var schedule = plan['vollstaendig']?.boolValue ?? false ? WeekSchedule() : profile.schedule;
        for (final MapEntry(key: weekday, value: slots) in _weekDays(plan, preview.corrections).entries) {
          schedule = schedule.withSlots(slots, weekday);
        }
        preview.schedule = schedule;
      }
      if (currentWeek != null) {
        preview.currentWeek = _weekDays(currentWeek, preview.corrections, prefix: '${tr('Diese Woche')}, ');
        // Vollständig: die restlichen Tage ab heute sind frei (vergangene Tage bleiben, wie sie waren).
        if (currentWeek['vollstaendig']?.boolValue ?? false) {
          final today = CalendarDay.fromDate(now ?? DateTime.now()).weekdayIndex;
          preview.currentWeek = {
            for (final weekday in Weekday.values)
              if (preview.currentWeek[weekday] case final slots?)
                weekday: slots
              else if (weekday.index >= today)
                weekday: const <SessionSlot>[],
          };
        }
      }
      final planned = {
        for (final weekday in Weekday.values) ...?preview.schedule?.slots(weekday).map((slot) => slot.sport),
        for (final slots in preview.currentWeek.values) ...slots.map((slot) => slot.sport),
      };
      final missing = planned.difference(profile.sports.toSet()).toList()
        ..sort((a, b) => a.rawValue.compareTo(b.rawValue));
      for (final sport in missing) {
        preview.ruleNotes.add(tr('{0} steht im Plan, ist aber nicht in deinem Profil gewählt.', [sport.label]));
      }
      if (preview.schedule case final schedule?) {
        preview.ruleNotes.addAll(ScheduleCheck.hints(schedule, profile).map((hint) => hint.message));
      }
    }

    preview.notes = [for (final note in json['hinweise']?.arrayValue ?? const <JsonValue>[]) ?note.stringValue]
        .take(10)
        .map((note) => textPrefix(note, 400))
        .toList();

    if (json['modell']?.stringValue case final model? when model.trim().isNotEmpty) {
      preview.model = textPrefix(model.trim(), 40);
    }
    preview.insights = insights(
      json,
      model: preview.model,
      now: now ?? DateTime.now(),
      corrections: preview.corrections,
    );
    preview.dismiss = <String>{
      for (final entry in json['verwerfen']?.arrayValue ?? const <JsonValue>[])
        if (entry.stringValue case final id? when id.contains('.')) id.trim(),
    }.take(30).toList();
    if (json['saisonplan'] != null) {
      if (season == null || profile.mode != ProfileMode.season) {
        preview.corrections.add(tr('Saisonplan-Änderungen ignoriert: Es gibt sie nur im Modus Saisonplan.'));
      } else {
        preview.seasonChanges = SeasonPlanImport.read(
          json,
          season: season,
          model: preview.model,
          now: now ?? DateTime.now(),
          corrections: preview.corrections,
        );
      }
    }
    preview.races = Races.read(
      json,
      existing: profile.races,
      today: CalendarDay.fromDate(now ?? DateTime.now()),
      now: now ?? DateTime.now(),
      corrections: preview.corrections,
    );
    preview.bikeWorkouts = BikeWorkoutImport.read(json, corrections: preview.corrections);
    // Eigene Rad-Schritte im Saisonplan zusätzlich in die Bibliothek: auch nach der Woche wieder abrufbar.
    for (final proposal in preview.seasonChanges) {
      final blocks = proposal.change.bike;
      if (proposal.reset || blocks == null || blocks.isEmpty) continue;
      final workout = BikeWorkoutImport.workout(proposal.change.title, blocks);
      if (preview.bikeWorkouts.any((item) => item.id == workout.id)) continue;
      preview.bikeWorkouts.add(
        ImportedBikeWorkout(workout: workout, reason: proposal.change.reason, fromSeasonPlan: true),
      );
    }
    return preview;
  }

  /// Eigene Workouts nach dem Übernehmen: gewählte Rad-Workouts ersetzen ein Workout mit gleicher Kennung oder
  /// gleichem Titel (die Kennung bleibt, Verweise darauf gelten weiter), neue kommen dazu.
  static List<CustomWorkout> applyBikeWorkouts(
    ImportPreview preview, {
    required ImportSelection selection,
    required List<CustomWorkout> existing,
  }) {
    final result = [...existing];
    for (final incoming in preview.bikeWorkouts) {
      if (!selection.bikeWorkouts.contains(incoming.id)) continue;
      final title = incoming.title.toLowerCase();
      final index = result.indexWhere((item) => item.id == incoming.id || item.title.toLowerCase() == title);
      if (index < 0) {
        result.add(incoming.workout);
      } else {
        result[index] = result[index].copyWith(title: incoming.title, blocks: incoming.workout.blocks);
      }
    }
    return result;
  }

  /// Empfehlungen aus `empfehlungen`. Mit `id` („thema.betreff“) ersetzen sie die Empfehlung mit dieser ID; die
  /// Begründung der KI steht als Beleg dabei. Unvollständige Einträge fallen mit Hinweis weg.
  static List<Insight> insights(
    JsonValue json, {
    required String model,
    required DateTime now,
    List<String>? corrections,
  }) {
    final result = <Insight>[];
    final seen = <String>{};
    for (final item in (json['empfehlungen']?.arrayValue ?? const <JsonValue>[]).take(20)) {
      final id = item['id']?.stringValue?.trim() ?? '';
      final dot = id.indexOf('.');
      final topic =
          enumFromRaw(InsightTopic.values, item['thema']?.stringValue) ??
          (dot > 0 ? enumFromRaw(InsightTopic.values, id.substring(0, dot)) : null);
      final title = item['titel']?.stringValue?.trim() ?? '';
      final text = item['text']?.stringValue?.trim() ?? '';
      if (topic == null || title.isEmpty || text.isEmpty) {
        corrections?.add(tr('Empfehlung „{0}“ ignoriert: Thema, Titel oder Text fehlt.', [title.isEmpty ? id : title]));
        continue;
      }
      // Die ID gewinnt, damit die Empfehlung wirklich die gemeinte ersetzt.
      final subject = dot > 0 && id.substring(0, dot) == topic.rawValue
          ? id.substring(dot + 1)
          : item['betreff']?.stringValue ?? title;
      final reason = item['begruendung']?.stringValue?.trim() ?? '';
      final insight = Insight(
        topic: topic,
        subject: subject,
        title: textPrefix(title, 80),
        text: textPrefix(text, 400),
        direction: enumFromRaw(InsightDirection.values, item['richtung']?.stringValue) ?? InsightDirection.check,
        priority: item['prioritaet']?.clampedInt(1, 3) ?? 2,
        origin: InsightOrigin.ai,
        created: now,
        validUntil: now.add(Duration(days: item['gueltig_tage']?.clampedInt(1, 30) ?? 14)),
        basis: [
          if (reason.isNotEmpty) textPrefix(reason, 400) else tr('Import aus {0}', [model]),
        ],
        model: model,
      );
      if (!seen.add(insight.id)) continue;
      result.add(insight);
    }
    return result;
  }

  /// Empfehlungen nach der Auswahl: gewählte Verwerfungen markieren, gewählte Empfehlungen übernehmen (eine
  /// bestehende mit gleicher ID wird überschrieben, auch wenn sie von den Regeln stammt – nur auf ausdrücklichen
  /// Wunsch); Widersprüche zu übernommenen Empfehlungen werden ersetzt.
  static List<Insight> applyInsights(
    ImportPreview preview, {
    required ImportSelection selection,
    required List<Insight> existing,
    required DateTime now,
  }) {
    var result = [
      for (final insight in existing)
        if (selection.dismiss.contains(insight.id) && preview.dismiss.contains(insight.id))
          insight.copyWith(status: InsightStatus.dismissed, statusChanged: () => now)
        else
          insight,
    ];
    for (final incoming in preview.insights) {
      if (!selection.insights.contains(incoming.id)) continue;
      result = [
        for (final insight in result)
          if (insight.id != incoming.id &&
              !(insight.contradicts(incoming) &&
                  insight.isCurrent(now) &&
                  insight.origin == InsightOrigin.ai &&
                  insight.status != InsightStatus.dismissed))
            insight,
        incoming,
      ];
    }
    return InsightInbox.prune(result, now: now);
  }

  /// Englische und gängige Namen, die KIs gern verwenden (normalisiert, ohne Umlaute) → ID der Bibliothek.
  static const exerciseAliases = <String, String>{
    'bench press': 'bankdruecken',
    'barbell bench press': 'bankdruecken',
    'dumbbell bench press': 'kurzhantel_bankdruecken',
    'incline bench press': 'schraegbankdruecken',
    'incline dumbbell press': 'kurzhantel_schraegbankdruecken',
    'chest press': 'brustpresse',
    'chest fly': 'fliegende',
    'push up': 'liegestuetze',
    'pushup': 'liegestuetze',
    'pull up': 'klimmzug',
    'pullup': 'klimmzug',
    'chin up': 'klimmzug',
    'lat pulldown': 'latziehen',
    'barbell row': 'rudern_langhantel',
    'bent over row': 'rudern_langhantel',
    'dumbbell row': 'rudern_kurzhantel',
    'cable row': 'rudern_kabel',
    'seated row': 'rudern_kabel',
    'seated cable row': 'rudern_kabel',
    'overhead press': 'schulterdruecken',
    'shoulder press': 'schulterdruecken',
    'military press': 'schulterdruecken',
    'dumbbell shoulder press': 'kurzhantel_schulterdruecken',
    'lateral raise': 'seitheben',
    'front raise': 'frontheben',
    'rear delt fly': 'reverse_fly',
    'upright row': 'aufrechtes_rudern',
    'bicep curl': 'bizeps_curl',
    'biceps curl': 'bizeps_curl',
    'barbell curl': 'bizeps_curl',
    'dumbbell curl': 'kurzhantel_curl',
    'tricep pushdown': 'trizeps_pushdown',
    'triceps pushdown': 'trizeps_pushdown',
    'skull crusher': 'trizepsstrecken',
    'squat': 'kniebeuge',
    'back squat': 'kniebeuge',
    'leg press': 'beinpresse',
    'lunge': 'ausfallschritt',
    'walking lunge': 'ausfallschritt',
    'bulgarian split squat': 'bulgarische_kniebeuge',
    'romanian deadlift': 'rumaenisches_kreuzheben',
    'rdl': 'rumaenisches_kreuzheben',
    'deadlift': 'kreuzheben',
    'hip thrust': 'hueftstoss',
    'leg extension': 'beinstrecken',
    'leg curl': 'beinbeugen',
    'calf raise': 'wadenheben',
    'hanging leg raise': 'beinheben',
    'back extension': 'rueckenstrecker',
    'hyperextension': 'rueckenstrecker',
    'side plank': 'seitstuetz',
    'russian twist': 'rotation',
  };

  static String _plain(String text) => FoodSearch.normalized(text).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

  /// Wortstamm für den Vergleich: Umlaut-Ersatz zurück auf den Grundvokal, Plural- und Fallendungen ab
  /// („Klimmzüge“ ≈ „Klimmzug“, „Kniebeugen“ ≈ „Kniebeuge“, „Kurzhanteln“ ≈ „Kurzhantel“).
  static String _stem(String word) {
    var result = word.replaceAll('ae', 'a').replaceAll('oe', 'o').replaceAll('ue', 'u');
    for (final suffix in const ['en', 'n', 'e', 's']) {
      if (result.length > 4 && result.endsWith(suffix)) {
        result = result.substring(0, result.length - suffix.length);
        break;
      }
    }
    return result;
  }

  static Set<String> _stems(String text) => {
    for (final word in _plain(text.replaceAll(RegExp(r'\(.*?\)'), ' ')).split(' '))
      if (word.length > 2 && word != 'mit' && word != 'und' && word != 'am' && word != 'the' && word != 'with')
        _stem(word),
  };

  /// ID aus der Bibliothek bzw. den eigenen Übungen. Reihenfolge: genaue ID, gleicher Name, bekannter englischer
  /// Name, gleicher Name ohne Klammerzusatz/Plural, sonst die Übung, deren Namenswörter alle im Text vorkommen (die
  /// mit den meisten Wörtern gewinnt). Ohne Treffer bleibt der Text (die Regeln entfernen ihn dann mit Hinweis).
  static String resolve(String text, {required List<ExerciseInfo> custom}) {
    final trimmed = text.trim();
    if (ExerciseLibrary.info(trimmed, custom: custom) != null) return trimmed;
    final all = [...ExerciseLibrary.all, ...custom];
    final lower = trimmed.toLowerCase();
    if (all.firstWhereOrNull((exercise) => exercise.name.toLowerCase() == lower) case final exact?) return exact.id;
    final plain = _plain(trimmed);
    final withoutParens = _plain(trimmed.replaceAll(RegExp(r'\(.*?\)'), ' '));
    if (exerciseAliases[plain] ?? exerciseAliases[withoutParens] case final alias?) return alias;
    final idLike = plain.replaceAll(' ', '_');
    if (ExerciseLibrary.info(idLike, custom: custom) != null) return idLike;
    final stems = _stems(trimmed);
    if (stems.isEmpty) return trimmed;
    ExerciseInfo? best;
    var bestCount = 0;
    for (final exercise in all) {
      final own = _stems(exercise.name);
      if (own.isEmpty) continue;
      if (own.length == stems.length && own.containsAll(stems)) return exercise.id;
      if (stems.containsAll(own) && own.length > bestCount) {
        best = exercise;
        bestCount = own.length;
      }
    }
    return best?.id ?? trimmed;
  }

  static bool _isCurrentWeek(String? scope) {
    final value = _plain(scope ?? '');
    return value.contains('diese') || value.contains('this') || value.contains('aktuell') || value.contains('current');
  }

  static final _restWords = RegExp(r'\b(frei|ruhe|ruhetag|rest|off|pause|regeneration|erholung|restday)\b');

  /// Einheiten je genanntem Tag aus `tage` (oder direkt aus dem Objekt). Je Tag eine Liste, ein Objekt oder ein Text
  /// („Lockeres Schwimmen, 45 min“, „Schwimmen + Kraft“); Ruhetage ergeben eine leere Liste.
  static Map<Weekday, List<SessionSlot>> _weekDays(JsonValue plan, List<String> corrections, {String prefix = ''}) {
    final days = plan['tage'] ?? plan;
    const keys = ['mo', 'di', 'mi', 'do', 'fr', 'sa', 'so'];
    final result = <Weekday, List<SessionSlot>>{};
    for (var index = 0; index < keys.length; index++) {
      final value = days[keys[index]];
      if (value == null) continue;
      final weekday = Weekday.values[index];
      final slots = <SessionSlot>[];
      for (final entry in value.arrayValue ?? [value]) {
        if (entry.stringValue case final text?) {
          final parts = text.split(RegExp(r'\s*[+;&]\s*|\s+und\s+|\s+and\s+|\s+dann\s+'));
          final known = [
            for (final part in parts)
              if (_sport(part) case final sport?) SessionSlot(sport, _intensity(part, sport)),
          ];
          final whole = _sport(text);
          if (known.isEmpty && whole != null) known.add(SessionSlot(whole, _intensity(text, whole)));
          if (known.isEmpty && !_restWords.hasMatch(_plain(text))) {
            corrections.add(tr('{0}{1}: Einheit „{2}“ nicht erkannt.', [prefix, weekday.long, text]));
          }
          slots.addAll(known);
          continue;
        }
        final sportText = entry['sport']?.stringValue;
        final sport = _sport(sportText);
        if (sport == null) {
          if (!_restWords.hasMatch(_plain(sportText ?? ''))) {
            corrections.add(tr('{0}{1}: Sportart „{2}“ unbekannt.', [prefix, weekday.long, sportText ?? '?']));
          }
          continue;
        }
        slots.add(SessionSlot(sport, _intensity(entry['intensitaet']?.stringValue ?? sportText, sport)));
      }
      result[weekday] = slots.take(3).toList();
    }
    return result;
  }

  static TrainingSport? _sport(String? text) {
    final value = _plain(text ?? '');
    bool has(List<String> words) => words.any((word) => value == word || value.split(' ').contains(word));
    if (has([
      'run', 'running', 'laufen', 'lauf', 'laeufe', 'dauerlauf', 'koppellauf', 'joggen', 'intervalle', 'intervall', //
      'tempolauf', 'trailrun', 'laufeinheit',
    ])) {
      return TrainingSport.run;
    }
    if (has([
      'bike', 'cycling', 'ride', 'rad', 'radfahren', 'radfahrt', 'radeinheit', 'radtour', 'rennrad', 'rolle', //
      'rollentraining', 'zwift', 'spinning', 'ergometer', 'mtb',
    ])) {
      return TrainingSport.bike;
    }
    if (has(['swim', 'swimming', 'schwimmen', 'schwimmeinheit', 'schwimmtraining', 'kraulen', 'freiwasser'])) {
      return TrainingSport.swim;
    }
    if (has([
      'strength', 'kraft', 'krafttraining', 'krafteinheit', 'gym', 'weights', 'ganzkoerper', 'oberkoerper', //
      'unterkoerper', 'athletik', 'stabi',
    ])) {
      return TrainingSport.strength;
    }
    if (has(['other', 'anderes', 'yoga', 'mobilitaet', 'mobility', 'stretching', 'wandern', 'hiking', 'bouldern'])) {
      return TrainingSport.other;
    }
    return null;
  }

  /// Intensität aus dem Text. Krafttraining ohne Zusatz ist die normale Einheit, „leicht“ nur, wenn es dasteht.
  static SessionIntensity _intensity(String? text, TrainingSport sport) {
    final value = _plain(text ?? '');
    if (sport == TrainingSport.strength) {
      return RegExp(r'\b(easy|light|leicht|leichtes|locker|lockeres|technik|mobilitaet)\b').hasMatch(value)
          ? SessionIntensity.easy
          : SessionIntensity.hard;
    }
    if (RegExp('hard|hart|intensiv|intervall|tempo|schwelle|threshold|vo2').hasMatch(value)) {
      return SessionIntensity.hard;
    }
    if (RegExp('long|lang').hasMatch(value)) return SessionIntensity.long;
    return SessionIntensity.easy;
  }

  // Auswahl

  /// Routinen nach der Auswahl. Beim Hinzufügen bekommt ein schon vorhandener Name den Zusatz „(KI)“.
  static List<Routine> routines(
    ImportPreview preview, {
    required ImportSelection selection,
    required List<Routine> existing,
  }) {
    final result = selection.replaceAllRoutines ? <Routine>[] : [...existing];
    for (final routine in preview.routines) {
      switch (selection.choice(routine)) {
        case RoutineChoice.skip:
          continue;
        case RoutineChoice.replace:
          final index = result.indexWhere((item) => item.name == routine.name);
          if (index >= 0) {
            result[index] = routine;
          } else {
            result.add(routine);
          }
        case RoutineChoice.add:
          final copy = routine.copy();
          final names = {for (final item in result) item.name};
          if (names.contains(copy.name)) {
            var counter = 1;
            var name = '${routine.name} (KI)';
            while (names.contains(name)) {
              counter += 1;
              name = '${routine.name} (KI $counter)';
            }
            copy.name = name;
          }
          result.add(copy);
      }
    }
    return result;
  }

  /// Tage, an denen der Vorschlag vom bisherigen Plan abweicht.
  static List<Weekday> changedDays(WeekSchedule proposal, {required WeekSchedule from}) => [
    for (final weekday in Weekday.values)
      if (!const ListEquality<SessionSlot>().equals(proposal.slots(weekday), from.slots(weekday))) weekday,
  ];

  /// Wochenplan nach der Auswahl: gewählte Tage aus dem Vorschlag, die anderen wie bisher.
  static WeekSchedule? schedule(
    ImportPreview preview, {
    required ImportSelection selection,
    required WeekSchedule current,
  }) {
    final proposal = preview.schedule;
    if (!selection.schedule || proposal == null) return null;
    var result = current;
    for (final weekday in selection.scheduleDays) {
      result = result.withSlots(proposal.slots(weekday), weekday);
    }
    return result == current ? null : result;
  }

  /// Plan der laufenden Woche nach der Auswahl: [base] (der Plan dieser Woche, nach einem übernommenen dauerhaften
  /// Plan) mit den genannten Tagen. `null`, wenn nichts übernommen wird oder sich nichts ändert.
  static WeekSchedule? currentWeekSchedule(
    ImportPreview preview, {
    required ImportSelection selection,
    required WeekSchedule base,
  }) {
    if (!selection.currentWeek || preview.currentWeek.isEmpty) return null;
    var result = base;
    for (final MapEntry(key: weekday, value: slots) in preview.currentWeek.entries) {
      result = result.withSlots(slots, weekday);
    }
    return result == base ? null : result;
  }

  /// Übernommene Hinweise in der Reihenfolge der KI.
  static List<String> notes(ImportPreview preview, {required ImportSelection selection}) => [
    for (var index = 0; index < preview.notes.length; index++)
      if (selection.notes.contains(index)) preview.notes[index],
  ];

  /// Gibt es überhaupt etwas zu übernehmen?
  static bool hasChanges(ImportPreview preview, {required ImportSelection selection}) =>
      selection.replaceAllRoutines ||
      preview.routines.any((routine) => selection.choice(routine) != RoutineChoice.skip) ||
      (selection.schedule && preview.schedule != null && selection.scheduleDays.isNotEmpty) ||
      (selection.currentWeek && preview.currentWeek.isNotEmpty) ||
      selection.notes.isNotEmpty ||
      preview.insights.any((insight) => selection.insights.contains(insight.id)) ||
      preview.dismiss.any(selection.dismiss.contains) ||
      preview.seasonChanges.any((proposal) => selection.seasonChanges.contains(proposal.id)) ||
      preview.bikeWorkouts.any((workout) => selection.bikeWorkouts.contains(workout.id)) ||
      preview.races.any((race) => selection.races.contains(race.id));

  /// Wettkampfliste nach dem Übernehmen.
  static List<RaceEntry> races(
    ImportPreview preview, {
    required ImportSelection selection,
    required List<RaceEntry> existing,
  }) => Races.merge(existing, preview.races.where((race) => selection.races.contains(race.id)));
}
