import 'package:collection/collection.dart';

import '../ai/insights.dart';
import '../analysis/activity_details.dart';
import '../analysis/activity_report.dart';
import '../analysis/activity_source.dart';
import '../app/app_terms.dart';
import '../calendar/calendar_day.dart';
import '../coach/morning_check.dart';
import '../endurance/endurance_plan.dart';
import '../evidence/user_sources.dart';
import '../fit/fit_decoder.dart';
import '../garmin/daily_metrics.dart';
import '../garmin/garmin_activity.dart';
import '../gym/exercise_library.dart';
import '../gym/gym_session.dart';
import '../gym/routine.dart';
import '../l10n/l10n.dart';
import '../nutrition/meal.dart';
import '../nutrition/nutrient.dart';
import '../nutrition/weight_trend.dart';
import '../profile/race_entry.dart';
import '../profile/user_profile.dart';
import '../profile/week_schedule.dart';
import 'bike_workout_import.dart';
import 'season_plan_exchange.dart';

/// Eine Mahlzeit, wie sie exportiert wird (die App liest sie aus der Datenbank).
final class ExportMeal {
  const ExportMeal({required this.day, required this.category, required this.title, required this.items});

  final CalendarDay day;
  final String category;
  final String title;
  final List<MealItem> items;
}

/// Alles, was ein Export braucht.
final class CoachExportInput {
  CoachExportInput({
    required this.profile,
    required this.schedule,
    required this.routines,
    required this.custom,
    required this.equipment,
    required this.metrics,
    required this.activities,
    required this.gym,
    required this.meals,
    required this.weights,
    this.userSources = const [],
    this.reports = const [],
    this.insights = const [],
    this.season,
    this.now,
    this.reportedToday,
    this.includesReportedNumbers = false,
  });

  final UserProfile profile;
  final WeekSchedule schedule;
  final List<Routine> routines;
  final List<ExerciseInfo> custom;
  final Set<Equipment> equipment;
  final List<DailyMetrics> metrics;
  final List<GarminActivity> activities;
  final List<GymSession> gym;
  final List<ExportMeal> meals;
  final List<WeightEntry> weights;
  final List<UserSource> userSources;

  /// Vollständige Berichte aus den Aufzeichnungen der Uhr (Runden, Auswertung), soweit übertragen.
  List<ActivityReport> reports;

  /// Empfehlungen aus dem Bereich „KI“ (Regeln und KI), die die externe KI prüfen und verbessern soll.
  final List<Insight> insights;

  /// Saisonplan mit Anpassungen (nur im Modus Saisonplan): Abschnitt zum Prüfen und Anpassen durch die KI.
  final SeasonExchange? season;

  /// Zeitpunkt des Exports (welche Empfehlungen noch gelten); ohne Angabe gibt es keinen Abschnitt dazu.
  final DateTime? now;

  final DailyMetrics? reportedToday;
  final bool includesReportedNumbers;

  String? reported({
    required CalendarDay from,
    required CalendarDay to,
    bool includesSleep = true,
    bool includesFeeling = true,
  }) {
    final day = reportedToday?.day;
    if (day == null || day < from || day > to) return null;
    return reportedToday!.reportedContext(
      includesNumbers: includesReportedNumbers,
      includesSleep: includesSleep,
      includesFeeling: includesFeeling,
    );
  }

  /// Saisonplan nur, wenn die Person ihn nutzt.
  SeasonExchange? get seasonPlan => profile.mode == ProfileMode.season ? season : null;

  /// Offene, noch gültige Empfehlungen (neu oder gelesen), wichtigste zuerst.
  List<Insight> get openInsights {
    final time = now;
    if (time == null) return const [];
    final open = [
      for (final insight in insights)
        if (insight.isCurrent(time) &&
            (insight.status == InsightStatus.newInsight || insight.status == InsightStatus.read))
          insight,
    ];
    mergeSort(open, compare: (a, b) => a.priority.compareTo(b.priority));
    return open.take(30).toList();
  }
}

final class ExportPreset {
  const ExportPreset(this._label, this.days);

  final String _label;
  String get label => tr(_label);
  final int days;

  int get id => days;
}

/// Export für den „manuellen KI-Coach“: alle Daten eines Zeitraums als eine Markdown-Datei, die sich in ChatGPT,
/// Gemini oder Claude hochladen lässt. Oben steht die Anleitung für die KI samt Antwortformat (`CoachImport`),
/// damit ihre Vorschläge wieder in die App übernommen werden können.
abstract final class CoachExport {
  static const presets = [
    ExportPreset('7 Tage', 7),
    ExportPreset('30 Tage', 30),
    ExportPreset('90 Tage', 90),
    ExportPreset('1 Jahr', 365),
  ];

  static const replyInEnglish =
      'Please answer in English, including every text inside the JSON block. Keep the JSON keys, ids and codes exactly '
      'as they are.';

  static String markdown(CoachExportInput input, {required CalendarDay from, required CalendarDay to}) {
    final text = L10n.inGerman(() => _markdown(input, from: from, to: to));
    return L10n.isEnglish ? '$replyInEnglish\n\n$text' : text;
  }

  static String _markdown(CoachExportInput input, {required CalendarDay from, required CalendarDay to}) {
    bool inRange(CalendarDay? day) => day != null && from <= day && day <= to;
    List<T> sorted<T>(Iterable<T> items, int Function(T, T) compare) {
      final list = items.toList();
      mergeSort(list, compare: compare);
      return list;
    }

    return [
      '# ${AppTerms.appName} – Trainingsdaten ${from.iso} bis ${to.iso}',
      '',
      ...instructions(input),
      ...recommendations(input),
      ...profile(input),
      ...seasonPlan(input),
      ...metrics(sorted(input.metrics.where((m) => inRange(m.day)), (a, b) => a.day.compareTo(b.day))),
      ...reported(input, input.reported(from: from, to: to)),
      ...activities(
        sorted(
          input.activities.where((a) => inRange(a.day)),
          (a, b) => (a.startLocal ?? '').compareTo(b.startLocal ?? ''),
        ),
      ),
      ...reports(
        sorted(input.reports.where((r) => inRange(r.day)), (a, b) {
          final byDay = a.day.compareTo(b.day);
          return byDay != 0 ? byDay : a.id.compareTo(b.id);
        }),
      ),
      ...gym(sorted(input.gym.where((s) => inRange(s.day)), (a, b) => a.start.compareTo(b.start))),
      ...meals(input.meals.where((meal) => inRange(meal.day)).toList()),
      ...weights(sorted(input.weights.where((w) => inRange(w.day)), (a, b) => a.day.compareTo(b.day))),
      ...sources(input.userSources),
      ...exerciseList(input),
    ].join('\n');
  }

  // Abschnitte

  static List<String> instructions(CoachExportInput input) {
    final personal = input.profile.mode == ProfileMode.personal;
    final season = input.seasonPlan != null;
    return [
      '## Anleitung für die KI',
      '',
      'Du bist mein Trainings- und Ernährungscoach. Analysiere die Daten unten: Erholung (Ruhepuls, HRV, Schlaf), '
          'Trainingsumfang und -verteilung, Fortschritt im Krafttraining, Ernährung und Gewicht. Nenne die '
          'wichtigsten Erkenntnisse und konkrete Verbesserungen. Stütze dich auf anerkannte sportwissenschaftliche '
          'Empfehlungen und nenne Zahlen nur, wenn sie aus den Daten folgen.',
      '',
      'Wenn du Änderungen an meinen Trainingsplänen vorschlägst, gib sie zusätzlich am Ende in genau einem '
          'Codeblock mit der Sprache `ironludi` aus (JSON, nur die Teile, die du ändern willst). Die App prüft den '
          'Block mit ihren Regeln, bevor sie ihn übernimmt:',
      '',
      '```ironludi',
      '{',
      '  "routinen": {',
      '    "modus": "ergaenzen",',
      '    "liste": [',
      '      {"name": "Push", "uebungen": [',
      '        {"id": "bankdruecken", "saetze": 3, "wdh_min": 6, "wdh_max": 10, "pause": 120, "gewicht": 55}',
      '      ]}',
      '    ]',
      '  },',
      if (personal) ...[
        '  "wochenplan": {',
        '    "gilt_fuer": "dauerhaft",',
        '    "tage": {"mo": [{"sport": "strength", "intensitaet": "hard"}], "di": [], "mi": '
            '[{"sport": "run", "intensitaet": "easy"}]}',
        '  },',
      ],
      if (season) ...SeasonPlanExport.example,
      '  "rad_workouts": [',
      '    {"titel": "Sweet Spot 3×12", "begruendung": "…", "schritte": [{"art": "warmup", "min": 10, "ftp": 0.5, '
          '"ftp_bis": 0.75}, {"n": 3, "schritte": [{"min": 12, "ftp": 0.9}, {"art": "erholung", "min": 4, '
          '"ftp": 0.55}]}, {"art": "ausklang", "min": 8, "ftp": 0.6, "ftp_bis": 0.4}]}',
      '  ],',
      '  "wettkaempfe": [{"name": "Stadtlauf Halbmarathon", "datum": "2027-04-11", "art": "halfMarathon", '
          '"prioritaet": "C", "zielzeit": "1:45"}],',
      '  "hinweise": ["Kurzer Hinweis, der in der App angezeigt wird"],',
      '  "empfehlungen": [',
      '    {"id": "erholung.schlaf", "thema": "erholung", "betreff": "schlaf", "titel": "Vor harten Tagen 8 h schlafen",',
      '     "text": "Konkrete Empfehlung in 1–3 Sätzen.", "richtung": "mehr", "prioritaet": 1, "gueltig_tage": 14,',
      '     "begruendung": "Welche Daten oben das belegen"}',
      '  ],',
      '  "verwerfen": ["training.bankdruecken"],',
      '  "modell": "Name des Modells, z. B. Claude oder ChatGPT"',
      '}',
      '```',
      '',
      '- `routinen.modus`: `ergaenzen` (zu meinen Routinen hinzufügen bzw. gleichnamige ersetzen) oder `ersetzen` '
          '(alle Routinen ersetzen). Übungen nur mit einer `id` aus der Liste „Erlaubte Übungen“ am Ende. '
          '`saetze` 1–5, `pause` in Sekunden, `gewicht` in kg (optional), bei Übungen mit Sekunden sind '
          '`wdh_min`/`wdh_max` Sekunden.',
      if (personal)
        '- `wochenplan.gilt_fuer`: `dauerhaft` oder `naechste_woche`. Tage `mo`–`so`; `sport`: run, bike, swim, '
            'strength, other; `intensitaet`: easy, hard, long. Nicht genannte Tage bleiben unverändert, `[]` = frei.'
      else if (season)
        SeasonPlanExport.rules
      else
        '- Mein Ausdauerplan ist ein fester Saisonplan; schlage dafür keine Wochenplan-Änderungen vor.',
      '- `rad_workouts`: Rad-Workouts, die ich in ${AppTerms.indoor} (Smart-Trainer) jederzeit fahren kann – die App speichert '
          'sie unter „Eigene Workouts“ (gleicher `titel` ersetzt das frühere). `schritte` wie bei Rad im Saisonplan: '
          '`art` (warmup, intervall, erholung, ausklang), `min`, `ftp` als Anteil der FTP, `ftp_bis` für einen Bereich '
          'bzw. eine Rampe; Wiederholung mit `n` und `schritte`. Abschnitte 30 s bis 120 min, 30–200 % FTP, höchstens '
          '${BikeWorkoutImport.maxWorkouts} Workouts. Rad-Einheiten mit eigenen `schritte` im Saisonplan speichert die App zusätzlich dort.',
      '- `wettkaempfe`: nur wenn ich dir neue Wettkämpfe nenne oder du sie aus meinen Angaben kennst – die App nimmt '
          'sie in meine Wettkampfliste auf (gleicher Name und Tag aktualisiert). `art`: '
          '${EnduranceEvent.values.map((event) => event.rawValue).join(', ')}; `prioritaet` A (Saisonhöhepunkt), B '
          '(wichtig) oder C (Trainingswettkampf); `zielzeit` h:mm (optional). Berücksichtige alle Wettkämpfe im Profil '
          'bei Belastung, Entlastung und Plan.',
      '- Ernährungsziele berechnet die App selbst (mit Schutzgrenzen); Vorschläge dazu bitte nur als Text.',
      '- `empfehlungen`: deine Empfehlungen für den Bereich „KI“ der App. Mit der `id` einer Empfehlung aus '
          '„Empfehlungen der App“ ersetzt du diese (bestätigen, korrigieren oder schärfen); ohne `id` ist sie neu. '
          '`thema`: ${InsightTopic.values.map((topic) => topic.rawValue).join(', ')}. `richtung`: '
          '${InsightDirection.values.map((direction) => direction.rawValue).join(', ')}. `prioritaet` 1 (wichtig) '
          'bis 3, `gueltig_tage` 1–30.',
      '- `verwerfen`: IDs von Empfehlungen der App, die du für falsch oder überholt hältst.',
      '- Ich entscheide in der App je Empfehlung, was übernommen und was überschrieben wird.',
      '',
    ];
  }

  /// Empfehlungen der App zur Prüfung durch die externe KI. Die bisherigen KI-Empfehlungen stammen von kleineren,
  /// frei verfügbaren Modellen über den Worker – ein stärkeres Modell soll sie bestätigen, korrigieren oder ersetzen.
  static List<String> recommendations(CoachExportInput input) {
    final open = input.openInsights;
    if (open.isEmpty) return [];
    return [
      '## Empfehlungen der App (bitte prüfen)',
      '',
      'Diese Empfehlungen zeigt die App gerade an. „Regeln“ sind feste, getestete Regeln der App; „KI“ stammt von '
          'einem kleineren, frei verfügbaren Modell. Prüfe jede gegen die Daten unten: Bestätige oder verbessere sie '
          'unter `empfehlungen` mit derselben `id`, nenne falsche oder überholte unter `verwerfen` und ergänze, was '
          'fehlt.',
      '',
      for (final insight in open) ...[
        '- `${insight.id}` (${insight.origin == InsightOrigin.rules ? 'Regeln' : 'KI${insight.model == null ? '' : ', ${insight.model}'}'}, '
            'Priorität ${insight.priority}, Richtung ${insight.direction.rawValue}'
            '${insight.uncertain ? ', unsichere Datenlage' : ''}): **${insight.title}** – ${insight.text}',
        if (_basis(insight) case final basis when basis.isNotEmpty) '  - Belege: ${basis.take(4).join('; ')}',
      ],
      '',
    ];
  }

  static List<String> _basis(Insight insight) => [
    for (final line in insight.basis)
      if (!MorningCheck.isReason(line)) MorningCheck.withoutValues(line),
  ];

  static List<String> reported(CoachExportInput input, String? context) =>
      context == null ? [] : ['## Eigene Angabe', '', '- ${input.reportedToday!.day.iso}: $context', ''];

  /// Saisonplan der kommenden Wochen zum Prüfen (Abschnitt von [SeasonPlanExport]).
  static List<String> seasonPlan(CoachExportInput input) {
    final season = input.seasonPlan;
    if (season == null) return const [];
    return SeasonPlanExport.section(
      season,
      activities: input.activities,
      gymDays: {for (final session in input.gym) session.day},
    );
  }

  static List<String> profile(CoachExportInput input) {
    final profile = input.profile;
    final event = profile.event;
    return [
      '## Profil',
      '',
      '- Planart: ${profile.mode == ProfileMode.season ? 'fester Saisonplan (Triathlon, Krafttraining nach Routinen)' : 'eigener Wochenplan'}',
      '- Ziel: ${profile.goal.label}',
      '- Sportarten: ${profile.sports.map((sport) => '${sport.label} (${profile.level(sport).label})').join(', ')}',
      if (event != null) '- Wettkampf: ${event.name} am ${event.date.iso}',
      for (final race in Races.sorted(profile.races))
        '- ${race.priority == RacePriority.a ? 'Wettkampf' : 'Weiterer Wettkampf'}: ${race.summary}',
      if (profile.health.isNotEmpty) '- Gesundheit: ${profile.health.map((flag) => flag.label).join('; ')}',
      '- Ausstattung: ${Equipment.values.where(input.equipment.contains).map((item) => item.label).join(', ')}',
      if (profile.mode == ProfileMode.personal) ...[
        '',
        '### Wochenplan',
        for (final weekday in Weekday.values)
          '- ${weekday.long}: ${input.schedule.slots(weekday).isEmpty ? 'frei' : input.schedule.slots(weekday).map((slot) => slot.title).join(', ')}',
      ],
      if (input.routines.isNotEmpty) ...[
        '',
        '### Krafttraining-Routinen',
        for (final routine in input.routines)
          '- ${routine.name}: ${routine.items.map((item) {
            var text = '${item.name} [${item.exerciseID}] ${item.sets}×${item.lowerReps}–${item.upperReps}';
            if (item.weightKg case final weight?) text += ' @ ${number(weight)} kg';
            return text;
          }).join('; ')}',
      ],
      '',
    ];
  }

  static String _cell(double? value) => value == null ? '–' : number(value);

  static List<String> metrics(List<DailyMetrics> days) {
    if (days.isEmpty) return [];
    return [
      '## Tageswerte',
      '',
      '| Datum | Ruhepuls | HRV (ms) | Schlaf (h) | Schlaf-Score | ${AppTerms.bodyBattery} max | Stress | Schritte | '
          'aktive kcal | VO2max |',
      '|---|---|---|---|---|---|---|---|---|---|',
      for (final day in days)
        '| ${day.day.iso} | ${[day.restingHeartRate, day.hrvLastNightAverage, day.sleepHours, day.sleepScore, day.bodyBatteryHigh, day.stressAverage, day.steps, day.activeKilocalories, day.vo2Max].map(_cell).join(' | ')} |',
      '',
    ];
  }

  /// Herkunft für den Export: Gerät bzw. Dienst; eine Zweitaufzeichnung (dieselbe Einheit von einem zweiten Gerät,
  /// z. B. WHOOP neben Garmin) ist gekennzeichnet, damit eine KI sie nicht doppelt zählt.
  static String source(GarminActivity activity) {
    final label = ActivitySource.ofActivity(activity).label;
    return activity.counts ? label : '$label (Zweitaufzeichnung)';
  }

  static List<String> activities(List<GarminActivity> activities) {
    if (activities.isEmpty) return [];
    final hasParallel = activities.any((activity) => !activity.counts);
    return [
      '## Ausdauer und andere Aktivitäten',
      '',
      '| Start | Sport | Name | Dauer (min) | Distanz (km) | Ø HF | Max HF | Belastung | Aerober TE | Quelle |',
      '|---|---|---|---|---|---|---|---|---|---|',
      for (final activity in activities)
        '| ${[
          activity.startLocal ?? '–',
          activity.typeKey ?? '–',
          activity.name ?? '–',
          ...[activity.durationSeconds == null ? null : (activity.durationSeconds! / 60).roundToDouble(), activity.distanceMeters == null ? null : (activity.distanceMeters! / 10).roundToDouble() / 100, activity.averageHeartRate, activity.maxHeartRate, activity.trainingLoad, activity.aerobicTrainingEffect].map(_cell),
          source(activity),
        ].map((cell) => cell.replaceAll('|', '/')).join(' | ')} |',
      if (hasParallel) ...[
        '',
        'Zweitaufzeichnung: dieselbe Einheit, von einem zweiten Gerät aufgezeichnet – für Summen nur einmal zählen.',
      ],
      '',
    ];
  }

  /// Je Aktivität die Aussagen der Regeln und die Runden der Uhr (höchstens 30 je Einheit).
  static List<String> reports(List<ActivityReport> reports) {
    if (reports.isEmpty) return [];
    final lines = ['## Auswertung und Runden der Aufzeichnungen', ''];
    for (final report in reports) {
      lines
        ..add('### ${report.name ?? 'Aktivität'} (${report.day.iso})')
        ..addAll([for (final finding in ActivityFindings.findings(report)) '- ${finding.text}']);
      final laps = report.laps.take(30).toList();
      if (laps.length > 1) {
        lines
          ..addAll(['', '| Runde | Art | Zeit (s) | Distanz (m) | Ø Tempo | Ø HF | Max HF |'])
          ..add('|---|---|---|---|---|---|---|');
        for (var index = 0; index < laps.length; index++) {
          final lap = laps[index];
          var speed = lap.averageSpeed;
          final (seconds, meters) = (lap.timerSeconds, lap.distanceMeters);
          if (speed == null && seconds != null && meters != null && seconds > 0 && meters > 0) speed = meters / seconds;
          var kind = '–';
          if (lap.intensity case final intensity?) {
            kind = lap.isWork
                ? 'Belastung'
                : intensity == FitLapIntensity.warmup
                ? 'Einlaufen'
                : 'Pause';
          }
          final cells = [
            '${index + 1}',
            kind,
            _cell(lap.timerSeconds),
            _cell(lap.distanceMeters),
            speed == null ? '–' : ActivityDetails.speed(speed, report.sport),
            _cell(lap.averageHeartRate),
            _cell(lap.maxHeartRate),
          ];
          lines.add('| ${cells.join(' | ')} |');
        }
      }
      lines.add('');
    }
    return lines;
  }

  static List<String> gym(List<GymSession> sessions) {
    if (sessions.isEmpty) return [];
    final lines = ['## Krafttraining (Gewicht × Wiederholungen je Satz)', ''];
    for (final session in sessions) {
      final minutes = switch (session.end) {
        final end? => (end.difference(session.start).inMicroseconds / 1e6 / 60).round(),
        null => null,
      };
      lines.add('### ${session.day.iso} – ${session.title}${minutes == null ? '' : ' ($minutes min)'}');
      for (final exercise in session.exercises) {
        final sets = [
          for (final set in exercise.doneSets)
            '${set.weightKg > 0 ? '${number(set.weightKg)}×${set.reps}' : '${set.reps}'}'
                '${set.rir == null ? '' : ' (RIR ${set.rir})'}',
        ];
        if (sets.isEmpty) continue;
        lines.add('- ${exercise.name} [${exercise.exerciseID}]: ${sets.join(', ')}');
      }
      lines.add('');
    }
    return lines;
  }

  static List<String> meals(List<ExportMeal> meals) {
    if (meals.isEmpty) return [];
    final lines = ['## Ernährung', ''];
    final byDay = groupBy(meals, (ExportMeal meal) => meal.day);
    for (final day in byDay.keys.toList()..sort()) {
      final entries = byDay[day]!;
      final total = <Nutrient, double>{};
      for (final item in entries.expand((meal) => meal.items)) {
        for (final nutrient in const [Nutrient.kcal, Nutrient.protein, Nutrient.carbs, Nutrient.fat]) {
          total[nutrient] = (total[nutrient] ?? 0) + (item.amounts[nutrient] ?? 0);
        }
      }
      String rounded(Nutrient nutrient) => number((total[nutrient] ?? 0).roundToDouble());
      lines.add(
        '### ${day.iso}: ${rounded(Nutrient.kcal)} kcal, Protein ${rounded(Nutrient.protein)} g, Kohlenhydrate '
        '${rounded(Nutrient.carbs)} g, Fett ${rounded(Nutrient.fat)} g',
      );
      for (final meal in entries) {
        final items = meal.items.map((item) => '${item.name} ${number(item.grams.roundToDouble())} g').join(', ');
        lines.add('- ${meal.category}: ${meal.title}${items.isEmpty ? '' : ' – $items'}');
      }
      lines.add('');
    }
    return lines;
  }

  static List<String> weights(List<WeightEntry> entries) {
    final merged = WeightTrend.merged(entries);
    if (merged.isEmpty) return [];
    return ['## Gewicht', '', for (final entry in merged) '- ${entry.day.iso}: ${number(entry.kilograms)} kg', ''];
  }

  /// Eigene Quellen, damit die externe KI sie ebenfalls berücksichtigt.
  static List<String> sources(List<UserSource> sources) {
    final valid = sources.where((source) => source.isValid).toList();
    if (valid.isEmpty) return [];
    return [
      '## Eigene wissenschaftliche Quellen (bitte berücksichtigen)',
      '',
      for (final source in valid)
        '- ${source.citation}${source.reference.isEmpty ? '' : ' (${source.reference})'}: ${source.statement}',
      '',
    ];
  }

  static List<String> exerciseList(CoachExportInput input) => [
    '## Erlaubte Übungen (id – Name – Muskel)',
    '',
    for (final exercise in [...ExerciseLibrary.all, ...input.custom])
      if (exercise.isAvailable(input.equipment))
        '- ${exercise.id} – ${exercise.name} – ${exercise.group.rawValue}'
            '${exercise.tracking == ExerciseTracking.time ? ' (Sekunden)' : ''}',
    '',
  ];

  /// Ganze Zahl ohne Nachkommastelle, sonst eine Stelle (wie `String(format: "%.1f")`).
  static String number(double value) =>
      value == value.roundToDouble() ? value.truncate().toString() : value.toStringAsFixed(1);
}
