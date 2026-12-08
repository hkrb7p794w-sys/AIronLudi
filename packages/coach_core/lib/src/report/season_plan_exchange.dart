import 'dart:convert';

import '../calendar/calendar_day.dart';
import '../coach/season_plan.dart';
import '../garmin/garmin_activity.dart';
import '../garmin/garmin_workout.dart';
import '../json/json_value.dart';
import '../plan/bike_workouts.dart';
import '../plan/season_adjustments.dart';
import '../plan/season_schedule.dart';
import '../plan/season_transfer.dart';
import '../plan/swim_budget.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import '../util/text_prefix.dart';

/// Was Export und Import vom Saisonplan brauchen.
final class SeasonExchange {
  const SeasonExchange({
    required this.base,
    required this.config,
    required this.settings,
    required this.today,
    this.done = const {},
  });

  /// Plan aus `season-plan.json` (ohne Anpassungen); Grundlage der Regeln.
  final SeasonSchedule base;
  final SeasonConfig config;
  final SeasonPlanSettings settings;
  final CalendarDay today;

  /// Schon erledigte Einheiten der laufenden Woche (`SeasonTransfer.id`): Die KI ändert sie nicht mehr.
  final Set<String> done;

  /// Erledigte Einheiten der laufenden Woche aus Aktivitäten und Gym-Tagen (für [done]).
  static Set<String> doneThisWeek(
    SeasonSchedule schedule, {
    required SeasonConfig config,
    required CalendarDay today,
    required List<GarminActivity> activities,
    required Iterable<CalendarDay> gymDays,
  }) {
    final week = schedule.week(today);
    if (week == null) return const {};
    return {
      for (final unit in PlanProgress.mark(
        schedule.units(week, config: config),
        week: week,
        activities: activities,
        gymDays: gymDays.toList(),
      ))
        if (unit.done) SeasonTransfer.id(week, unit.kind),
    };
  }

  /// Wirksamer Plan mit Anpassungen und Zeitrahmen.
  SeasonSchedule get effective => SeasonPlanRules.apply(base, config: config, settings: settings);

  CalendarDay get monday => today.adding(-today.weekdayIndex);
}

/// Lesbare Kurzfassung eines Rad-Workouts mit Platzhaltern für die Watt („3×10 min @ §W88§–§W90§ W, 5 min locker“).
abstract final class BikeText {
  static String _minutes(int seconds) => seconds % 60 == 0 ? '${seconds ~/ 60} min' : '$seconds s';

  static String _power(BikeStep step) {
    final low = (step.low * 100).round();
    final high = (step.high * 100).round();
    return low == high ? '§W$low§ W' : '§W$low§–§W$high§ W';
  }

  static String _step(BikeStep step) => switch (step.kind) {
    BikeStepKind.warmup => 'Einrollen ${_minutes(step.seconds)}',
    BikeStepKind.cooldown => 'Ausrollen ${_minutes(step.seconds)}',
    BikeStepKind.recovery => '${_minutes(step.seconds)} locker',
    BikeStepKind.interval => [
      '${_minutes(step.seconds)} @ ${_power(step)}',
      if (step.cadence case final cadence?) '$cadence U/min',
      if (step.note.isNotEmpty) step.note,
    ].join(' '),
  };

  static String summary(List<BikeBlock> blocks) => [
    for (final block in blocks)
      switch (block) {
        BikeStep() => _step(block),
        BikeRepeat(:final count, :final steps) =>
          steps.length == 1 ? '$count×${_step(steps.single)}' : '$count×(${steps.map(_step).join(', ')})',
      },
    '${BikeWorkouts.minutes(blocks)} min',
  ].join(' · ');
}

/// Vorgeschlagene Änderung samt Vergleich für die Vorschau.
final class SeasonChangeProposal {
  const SeasonChangeProposal({
    required this.change,
    required this.before,
    required this.after,
    this.reset = false,
    this.notes = const [],
  });

  final SeasonUnitChange change;

  /// Bisher und neu, mit eingesetzten Werten.
  final String before;
  final String after;

  /// Zurück zum ursprünglichen Plan (übernommene Anpassung entfernen).
  final bool reset;

  /// Hinweise der Regeln zu dieser Änderung (z. B. gekürzt).
  final List<String> notes;

  String get id => change.id;

  String get label => '${GermanFormat.date(CalendarDay.tryParse(change.week)!)} · ${change.kind.label}';
}

/// Abschnitt `saisonplan` der KI-Antwort: Änderungen an Schwimmen, Rad (Zwift) und Laufeinheiten einzelner Wochen.
/// Die KI schlägt vor, die Regeln prüfen (nur kommende Wochen, keine Rennwochen und Wettkampf-Einheiten 🏁, keine
/// neuen Einheiten, Grenzen für Umfang und Intensität, Zeitrahmen fürs Schwimmen). Nichts wird übernommen, bevor die
/// Person es in der Vorschau bestätigt.
abstract final class SeasonPlanImport {
  static const maxChanges = 30;

  /// Rad: Grenzen je Einheit.
  static const bikeMinMinutes = 20;
  static const bikeMaxMinutes = 180;
  static const bikeMaxGrowth = 1.25;
  static const bikeMaxAboveThreshold = 40.0; // min ≥ 95 % FTP
  static const bikeMaxAboveVo2 = 25.0; // min ≥ 106 % FTP
  static const bikeMaxTaperHard = 30.0; // min ≥ 88 % FTP im Taper

  /// Laufen: höchstens 25 % mehr Umfang als im Plan, Longrun höchstens 10 % länger.
  static const runMaxGrowth = 1.25;
  static const longRunMaxGrowth = 1.10;
  static const longRunMaxKm = 35.0;

  /// Art der Einheit aus dem Text der KI – auch mit den Namen aus dem Export („Rad (Zwift)“, „Lauf locker“,
  /// „Qualitätslauf“) und Varianten („Laufintervalle“, „lockerer Lauf“, „Zone 2“, „Long Run“).
  static PlannedUnitKind? kind(String? text) {
    final value = (text ?? '').toLowerCase().replaceAll(RegExp('[^a-z0-9äöüß]'), '');
    if (value.isEmpty) return null;
    bool has(List<String> parts) => parts.any(value.contains);
    if (has(['schwimm', 'swim'])) return PlannedUnitKind.swim;
    if (has(['rad', 'bike', 'zwift', 'ride', 'cycl'])) return PlannedUnitKind.bike;
    if (has(['longrun', 'long', 'langerlauf', 'langerdauerlauf', 'langer'])) return PlannedUnitKind.longRun;
    if (has(['qualit', 'intervall', 'interval', 'tempo', 'schwelle', 'threshold', 'quality'])) {
      return PlannedUnitKind.quality;
    }
    if (has(['locker', 'easy', 'zone2', 'z2', 'grundlage', 'dauerlauf', 'recovery'])) return PlannedUnitKind.easyRun;
    return null;
  }

  /// Montag der Woche aus „2027-01-11“ oder „11.01.2027“ (jeder Tag der Woche zählt).
  static CalendarDay? monday(String? text) {
    final value = (text ?? '').trim();
    var day = CalendarDay.tryParse(value.length >= 10 ? value.substring(0, 10) : value);
    if (day == null) {
      final match = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{4})').firstMatch(value);
      if (match != null) {
        day = CalendarDay(int.parse(match.group(3)!), int.parse(match.group(2)!), int.parse(match.group(1)!));
      }
    }
    return day?.adding(-day.weekdayIndex);
  }

  static List<JsonValue> _entries(JsonValue json) {
    final block = json['saisonplan'];
    if (block == null) return const [];
    return block['aenderungen']?.arrayValue ??
        block['changes']?.arrayValue ??
        block['liste']?.arrayValue ??
        block.arrayValue ??
        const [];
  }

  static String? _text(JsonValue entry, List<String> keys) {
    for (final key in keys) {
      if (entry[key]?.stringValue case final text? when text.trim().isNotEmpty) return text.trim();
    }
    return null;
  }

  /// Vorschläge aus dem Block; Verworfenes steht mit Grund in [corrections], Hinweise in [notes].
  static List<SeasonChangeProposal> read(
    JsonValue json, {
    required SeasonExchange season,
    required String model,
    required DateTime now,
    required List<String> corrections,
  }) {
    final result = <String, SeasonChangeProposal>{};
    final effective = season.effective;
    final tokens = PlanTokens(season.config);
    final entries = _entries(json);
    if (entries.length > maxChanges) {
      corrections.add('Saisonplan: nur die ersten $maxChanges Änderungen berücksichtigt.');
    }
    for (final entry in entries.take(maxChanges)) {
      final weekText = _text(entry, ['wochenplan', 'week', 'ab', 'montag', 'mo', 'datum', 'date']);
      final kind = SeasonPlanImport.kind(_text(entry, ['einheit', 'unit', 'art', 'kind', 'sport']));
      final day = monday(weekText);
      final label = '${weekText ?? '?'} · ${kind?.label ?? _text(entry, ['einheit', 'unit']) ?? '?'}';
      if (day == null) {
        corrections.add('Saisonplan $label: Woche nicht erkannt (Montag als JJJJ-MM-TT angeben).');
        continue;
      }
      if (kind == null) {
        corrections.add('Saisonplan $label: Einheit nicht erkannt (schwimmen, rad, qualitaet, lauf_locker, longrun).');
        continue;
      }
      final base = season.base.week(day);
      final current = effective.week(day);
      if (base == null || current == null) {
        corrections.add('Saisonplan $label: Diese Woche gibt es im Saisonplan nicht.');
        continue;
      }
      if (day < season.monday) {
        corrections.add('Saisonplan $label: Die Woche ist vorbei – geändert werden nur kommende Wochen.');
        continue;
      }
      if (base.key == 'marathon' || base.key == 'race') {
        corrections.add('Saisonplan $label: Rennwoche – sie bleibt, wie sie ist.');
        continue;
      }
      if ((kind == PlannedUnitKind.quality && base.qw != null) ||
          (kind == PlannedUnitKind.longRun && base.lw != null)) {
        corrections.add(
          'Saisonplan $label: Wettkampf-Einheit 🏁 – annehmen oder ablehnen geht im Reiter Training, ändern nicht.',
        );
        continue;
      }
      if (season.done.contains(SeasonTransfer.id(base, kind))) {
        corrections.add('Saisonplan $label: schon erledigt – geändert werden nur offene Einheiten.');
        continue;
      }
      if (isTest(base, kind)) {
        corrections.add('Saisonplan $label: Test-Einheit – sie bleibt, weil sich Tempi und Watt danach richten.');
        continue;
      }
      if (!_exists(base, kind)) {
        corrections.add(
          'Saisonplan $label: Diese Woche hat keine solche Einheit – neue Einheiten fügt die App nicht hinzu.',
        );
        continue;
      }
      final before = _describe(current, kind, tokens);
      final reason = textPrefix(_text(entry, ['begruendung', 'reason', 'grund', 'warum']) ?? '', 300);
      final reset = entry['zuruecksetzen']?.boolValue ?? entry['reset']?.boolValue ?? false;
      if (reset) {
        final change = SeasonUnitChange(week: day.iso, kind: kind, title: '', text: '', reason: reason, model: model);
        if (!season.settings.changes.any((existing) => existing.id == change.id)) {
          corrections.add('Saisonplan $label: keine Anpassung der KI zum Zurücksetzen.');
          continue;
        }
        result[change.id] = SeasonChangeProposal(
          change: change,
          before: before,
          after: 'wie im ursprünglichen Plan: ${_describe(_preview(base, season, const []), kind, tokens)}',
          reset: true,
        );
        continue;
      }
      final notes = <String>[];
      final change = switch (kind) {
        PlannedUnitKind.swim => _swim(entry, base, season, label, reason, model, now, corrections, notes),
        PlannedUnitKind.bike => _bike(entry, base, season, label, reason, model, now, corrections),
        PlannedUnitKind.longRun => _longRun(entry, base, season, label, reason, model, now, corrections),
        _ => _run(entry, kind, base, season, label, reason, model, now, corrections, notes),
      };
      if (change == null) continue;
      final after = _describe(_preview(base, season, [change]), kind, tokens);
      if (after == before) {
        corrections.add('Saisonplan $label: entspricht schon dem Plan – nichts zu ändern.');
        continue;
      }
      result[change.id] = SeasonChangeProposal(change: change, before: before, after: after, notes: notes);
    }
    final list = result.values.toList()
      ..sort((a, b) {
        final byWeek = a.change.week.compareTo(b.change.week);
        return byWeek != 0 ? byWeek : a.change.kind.index.compareTo(b.change.kind.index);
      });
    return list;
  }

  /// Woche aus dem ursprünglichen Plan mit nur diesen Änderungen (und dem Zeitrahmen, falls eingeschaltet).
  static PlanWeek _preview(PlanWeek base, SeasonExchange season, List<SeasonUnitChange> changes) =>
      SeasonPlanRules.apply(
        SeasonSchedule(weeks: [base], zw: season.base.zw, phases: season.base.phases),
        config: season.config,
        settings: SeasonPlanSettings(limitSwim: season.settings.limitSwim, changes: changes),
      ).weeks.single;

  static final _testWord = RegExp(r'\w*[Tt]est\b');

  /// Test-Einheiten (CSS-Test, 30-min-Lauftest, FTP-Rampentest, Halbmarathon-Test und die Lockerung davor): Sie
  /// bestimmen die Tempi und Watt der folgenden Wochen und bleiben deshalb, wie sie sind.
  static bool isTest(PlanWeek week, PlannedUnitKind kind) => switch (kind) {
    PlannedUnitKind.swim => SwimBudget.isTest(week.ss ?? const []) || _testWord.hasMatch(week.s),
    PlannedUnitKind.bike => week.zc == ZwiftLibrary.ramp || _testWord.hasMatch(week.z),
    PlannedUnitKind.quality => _testWord.hasMatch(week.q),
    PlannedUnitKind.easyRun => _testWord.hasMatch(week.e),
    PlannedUnitKind.longRun => _testWord.hasMatch(week.l),
    _ => false,
  };

  static bool _exists(PlanWeek week, PlannedUnitKind kind) => switch (kind) {
    PlannedUnitKind.swim => week.s.isNotEmpty,
    PlannedUnitKind.bike => week.z.isNotEmpty,
    PlannedUnitKind.quality => week.q.isNotEmpty && week.q != '–',
    PlannedUnitKind.easyRun => week.e.isNotEmpty,
    PlannedUnitKind.longRun => week.l.isNotEmpty && week.lr > 0,
    _ => false,
  };

  /// Einheit als Text mit eingesetzten Werten (für Vorschau und Export).
  static String _describe(PlanWeek week, PlannedUnitKind kind, PlanTokens tokens) => switch (kind) {
    PlannedUnitKind.swim =>
      '${tokens.fill(week.s)}'
          '${week.ss == null ? '' : ' (${SwimEstimate.meters(week.ss!)} m, ≈ ${SwimEstimate.minutes(week.ss!, css: tokens.config.cssSecondsPer100m)} min)'}',
    PlannedUnitKind.bike => '${tokens.fill(week.z)}${week.zb == null ? '' : ' (eigenes Workout)'}',
    PlannedUnitKind.quality => tokens.fill(week.q),
    PlannedUnitKind.easyRun => tokens.fill(week.e),
    PlannedUnitKind.longRun => tokens.fill(week.l),
    _ => '',
  };

  // Schwimmen

  static String? _swimProblem(SwimStep step, {required bool nested}) {
    switch (step.t) {
      case 'rep':
        if (nested) return 'Wiederholungen nur eine Ebene tief';
        final count = step.n ?? 0;
        if (count < 1 || count > 40) return 'Wiederholungen 1–40';
        final inner = step.steps ?? const [];
        if (inner.isEmpty) return 'Wiederholung ohne Schritte';
        for (final item in inner) {
          if (_swimProblem(item, nested: true) case final problem?) return problem;
        }
        return null;
      case 'rest':
        final seconds = step.s ?? -1;
        return seconds < 0 || seconds > 300 ? 'Pausen 0–300 s' : null;
      case 'rec':
        return null;
      case 'warmup' || 'cool' || 'int':
        final meters = step.m ?? 0;
        if (meters < 25 || meters > 3000 || meters % 25 != 0) return 'Strecken 25–3000 m in 25-m-Schritten';
        if ((step.lo, step.hi) case (final low?, final high?)) {
          if (low > high || low < -10 || high > 20) return 'Tempo CSS −10 bis +20 s/100 m (lo ≤ hi)';
        }
        return null;
      default:
        return 'unbekannte Schrittart „${step.t}“ (warmup, int, rest, rec, rep, cool)';
    }
  }

  static const _swimKinds = {
    'warmup': ['warmup', 'warm', 'einschwimm', 'aufwaerm', 'aufwärm'],
    'cool': ['cool', 'ausschwimm', 'abschwimm', 'ausklang'],
    'rest': ['rest', 'pause'],
    'rec': ['rec', 'erholung', 'locker'],
    'rep': ['rep', 'wiederhol', 'serie', 'set', 'block'],
    'int': ['int', 'haupt', 'main', 'technik', 'drill', 'swim', 'schwimm', 'belastung'],
  };

  static Object? _firstOf(Map<dynamic, dynamic> json, List<String> keys) {
    for (final key in keys) {
      if (json[key] case final value?) return value;
    }
    return null;
  }

  static int? _int(Object? value) => switch (value) {
    num() => value.round(),
    String() => switch (RegExp(r'-?\d+').firstMatch(value)) {
      final match? => int.tryParse(match.group(0)!),
      null => null,
    },
    _ => null,
  };

  /// Schwimmschritt der KI ins Format des Plans: auch `typ`/`type`, `meter`/`distance`, `sekunden`, `wdh`/`count`,
  /// verschachtelte `schritte` und Zahlen als Text.
  static Object? _swimJson(Object? json) {
    if (json is! Map) return json;
    final type = '${_firstOf(json, const ['t', 'typ', 'type', 'art', 'kind']) ?? ''}'.toLowerCase();
    final t =
        _swimKinds.entries.where((entry) => entry.key == type).firstOrNull?.key ??
        _swimKinds.entries.where((entry) => entry.value.any(type.startsWith)).firstOrNull?.key ??
        (type.isEmpty ? null : type);
    final inner = _firstOf(json, const ['steps', 'schritte', 'liste']);
    final n = _int(
      _firstOf(json, const ['n', 'wdh_min', 'saetze', 'anzahl', 'count', 'repeat', 'repeats', 'mal', 'x']),
    );
    // Mit Unterschritten ist es immer eine Wiederholung („Hauptserie“ mit 6×…).
    final rep = t == 'rep' || inner is List;
    return {
      't': rep ? 'rep' : t,
      'm': ?_int(_firstOf(json, const ['m', 'meter', 'distanz', 'distance', 'strecke', 'dist'])),
      's': ?_int(_firstOf(json, const ['s', 'sek', 'sekunden', 'seconds', 'pause', 'dauer'])),
      'n': ?n,
      'lo': ?_int(json['lo']),
      'hi': ?_int(json['hi']),
      if (_firstOf(json, const ['note', 'notiz', 'hinweis', 'hinweise', 'beschreibung']) case final String note)
        'note': note,
      if (_firstOf(json, const ['eq', 'ausruestung', 'equipment']) case final String eq) 'eq': eq,
      if (inner is List) 'steps': [for (final item in inner) _swimJson(item)],
    };
  }

  /// Titel aus der Hauptserie, wenn die KI keinen mitschickt („CSS 8×100“), damit kein alter Titel über neuem
  /// Inhalt steht. Ohne Serie mit Strecke bleibt [fallback].
  static String swimTitle(List<SwimStep> steps, {required String fallback}) {
    SwimStep? main;
    SwimStep? work;
    var best = 0;
    for (final step in steps) {
      final inner = (step.steps ?? const <SwimStep>[]).where((item) => item.t == 'int' && item.m != null).firstOrNull;
      if (step.t != 'rep' || inner == null) continue;
      final meters = SwimEstimate.meters([step]);
      if (meters > best) (best, main, work) = (meters, step, inner);
    }
    if (main == null || work == null) return fallback;
    final kind = switch (work.lo) {
      null => 'Serie',
      final low when low < 0 => 'Tempo',
      final low when low <= 3 => 'CSS',
      _ => 'Ausdauer',
    };
    return '$kind ${main.n}×${work.m}';
  }

  static SeasonUnitChange? _swim(
    JsonValue entry,
    PlanWeek base,
    SeasonExchange season,
    String label,
    String reason,
    String model,
    DateTime now,
    List<String> corrections,
    List<String> notes,
  ) {
    final raw = entry['schritte']?.raw ?? entry['steps']?.raw ?? entry['ss']?.raw;
    final steps = raw is List ? listStrict(raw, (item) => SwimStep.fromJson(_swimJson(item))) : null;
    if (steps == null || steps.isEmpty) {
      corrections.add('Saisonplan $label: Schwimmen braucht „schritte“ im Format der Export-Datei.');
      return null;
    }
    for (final step in steps) {
      if (_swimProblem(step, nested: false) case final problem?) {
        corrections.add('Saisonplan $label: $problem.');
        return null;
      }
    }
    final meters = SwimEstimate.meters(steps);
    if (meters < 300 || meters > 4000) {
      corrections.add('Saisonplan $label: Gesamtstrecke $meters m – erlaubt sind 300–4000 m.');
      return null;
    }
    var fitted = steps;
    if (season.settings.limitSwim) {
      final fit = SwimBudget.fit(steps, css: season.config.cssSecondsPer100m, budgetMinutes: SwimBudget.minutes(base));
      if (fit.changed) {
        fitted = fit.steps;
        notes.add('Auf den Zeitrahmen der Phase gekürzt (${fit.budgetMinutes} min): ${fit.changes.join(', ')}.');
      }
    }
    final title = textPrefix(_text(entry, ['titel', 'name']) ?? swimTitle(fitted, fallback: base.sc), 40);
    return SeasonUnitChange(
      week: base.w,
      kind: PlannedUnitKind.swim,
      title: title,
      text: SwimStepText.summary(fitted),
      swim: fitted,
      reason: reason,
      model: model,
      created: now,
    );
  }

  // Rad

  static SeasonUnitChange? _bike(
    JsonValue entry,
    PlanWeek base,
    SeasonExchange season,
    String label,
    String reason,
    String model,
    DateTime now,
    List<String> corrections,
  ) {
    final named = _text(entry, ['zwift', 'workout', 'code'])?.toUpperCase();
    final code = named == null ? null : RegExp(r'\b(Z\d{2}|RAMP)\b').firstMatch(named)?.group(1) ?? named;
    final raw = entry['schritte']?.raw ?? entry['steps']?.raw;
    List<BikeBlock>? blocks;
    String title;
    String text;
    if (code != null && ZwiftLibrary.isKnown(code)) {
      final known = season.base.zw.where((workout) => workout.c == code).firstOrNull;
      // Wie im Plan: „Z07 Schwelle 3×10“.
      title = known == null ? code : '$code ${known.n}';
      text = known?.t ?? code;
      if (code != ZwiftLibrary.ramp) blocks = ZwiftLibrary.blocks(code);
    } else if (raw is List) {
      blocks = listStrict(raw, BikeBlock.fromJson);
      if (blocks == null || blocks.isEmpty) {
        corrections.add(
          'Saisonplan $label: Rad-Schritte nicht lesbar (art, min, ftp, ftp_bis; Wiederholung n + schritte).',
        );
        return null;
      }
      title = textPrefix(_text(entry, ['titel', 'name']) ?? 'Rad', 40);
      text = BikeText.summary(blocks);
    } else {
      corrections.add(
        'Saisonplan $label: Rad braucht ein Zwift-Workout aus der Liste (${code ?? 'ohne Kürzel'} unbekannt) oder '
        '„schritte“.',
      );
      return null;
    }
    if (blocks != null) {
      if (_bikeProblem(blocks, base) case final problem?) {
        corrections.add('Saisonplan $label: $problem');
        return null;
      }
    }
    final custom = code == null || !ZwiftLibrary.isKnown(code);
    return SeasonUnitChange(
      week: base.w,
      kind: PlannedUnitKind.bike,
      title: title,
      text: text,
      zwiftCode: custom ? null : code,
      bike: custom ? blocks : null,
      reason: reason,
      model: model,
      created: now,
    );
  }

  static String? _bikeProblem(List<BikeBlock> blocks, PlanWeek base) {
    for (final block in blocks) {
      final steps = switch (block) {
        BikeStep() => [block],
        BikeRepeat(:final count, :final steps) => count < 1 || count > 20 ? null : steps,
      };
      if (steps == null || steps.isEmpty) return 'Wiederholungen 1–20 mit mindestens einem Schritt.';
      for (final step in steps) {
        if (step.seconds < 30 || step.seconds > 7200) return 'Abschnitte 30 s bis 120 min.';
        if (step.low < 0.3 || step.high > 1.5) return 'Leistung 30–150 % FTP.';
      }
    }
    final minutes = BikeWorkouts.minutes(blocks);
    if (minutes < bikeMinMinutes || minutes > bikeMaxMinutes) {
      return 'Dauer $minutes min – erlaubt sind $bikeMinMinutes–$bikeMaxMinutes min.';
    }
    if (ZwiftLibrary.blocks(base.zc) case final original?) {
      final limit = (BikeWorkouts.minutes(original) * bikeMaxGrowth).round();
      if (minutes > limit && minutes > 60) return 'Dauer $minutes min – höchstens 25 % mehr als im Plan ($limit min).';
    }
    if (base.ph == 'Regeneration' && BikeWorkouts.maxPower(blocks) > 0.75) {
      return 'In der Regenerationsphase höchstens 75 % FTP.';
    }
    if (base.ph.endsWith('Taper') && BikeWorkouts.minutesAbove(blocks, 0.88) > bikeMaxTaperHard) {
      return 'Im Taper höchstens ${bikeMaxTaperHard.round()} min ab 88 % FTP.';
    }
    if (BikeWorkouts.minutesAbove(blocks, 0.95) > bikeMaxAboveThreshold) {
      return 'Höchstens ${bikeMaxAboveThreshold.round()} min an oder über der Schwelle (≥ 95 % FTP).';
    }
    if (BikeWorkouts.minutesAbove(blocks, 1.06) > bikeMaxAboveVo2) {
      return 'Höchstens ${bikeMaxAboveVo2.round()} min über 105 % FTP.';
    }
    return null;
  }

  // Laufen

  static final _pace = RegExp(r'(\d{1,2}):(\d{2})\s*(?:min)?\s*/\s*km');
  static final _tokens = RegExp('§([^§]*)§');
  static const _runTokens = {'T', 'I', 'E', 'MP', 'R'};

  /// Arbeitsumfang aus dem Text: Meter bzw. Sekunden der Belastung (`4×2 km`, `10 km am Stück`, `4×4 min`).
  static ({int? meters, int? seconds})? workVolume(String text) {
    if (GarminWorkout.repeatsPattern(text) case final repeats?) {
      return switch (repeats.work) {
        EndMeters(:final meters) => (meters: repeats.count * meters, seconds: null),
        EndSeconds(:final seconds) => (meters: null, seconds: repeats.count * seconds),
        _ => null,
      };
    }
    if (GarminWorkout.firstNumber(text, unit: 'km') case final km?) return (meters: (km * 1000).round(), seconds: null);
    if (GarminWorkout.firstNumber(text, unit: 'min') case final minutes?) {
      return (meters: null, seconds: (minutes * 60).round());
    }
    return null;
  }

  static String? _paceProblem(String text, SeasonConfig config) {
    for (final match in _tokens.allMatches(text)) {
      final token = match.group(1)!;
      if (!_runTokens.contains(token)) {
        return 'Platzhalter §$token§ gibt es fürs Laufen nicht (§T§, §I§, §E§, §MP§, §R§).';
      }
    }
    final fastest = config.thresholdPaceSecondsPerKm - 30;
    for (final match in _pace.allMatches(text)) {
      final seconds = int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
      if (seconds < fastest) {
        return 'Tempo ${match.group(1)}:${match.group(2)} /km ist schneller als die Intervall-Pace '
            '(höchstens ${GermanFormat.minutesSeconds(fastest)} /km).';
      }
    }
    return null;
  }

  /// Titel aus dem Text, wenn die KI keinen mitschickt: „Titel: …“ am Anfang, sonst Art nach Platzhalter und die
  /// Wiederholungen („Schwelle 5×1 km“), damit kein alter Titel über neuem Inhalt steht.
  static String qualityTitle(String text) {
    if (RegExp(r'^([^:§@]{3,40}):').firstMatch(text) case final match?) return match.group(1)!.trim();
    final kind = text.contains('§MP§')
        ? 'Marathontempo'
        : text.contains('§R§')
        ? 'Renntempo'
        : text.contains('§T§')
        ? 'Schwelle'
        : 'Intervall';
    final repeats = RegExp(r'(\d+)\s*[×x]\s*(\d+(?:[.,]\d+)?)\s*(km|m|min)\b').firstMatch(text);
    return repeats == null ? kind : '$kind ${repeats.group(1)}×${repeats.group(2)} ${repeats.group(3)}';
  }

  static SeasonUnitChange? _run(
    JsonValue entry,
    PlannedUnitKind kind,
    PlanWeek base,
    SeasonExchange season,
    String label,
    String reason,
    String model,
    DateTime now,
    List<String> corrections,
    List<String> notes,
  ) {
    final text = _text(entry, ['text', 'beschreibung', 'description', 'inhalt']);
    if (text == null) {
      corrections.add('Saisonplan $label: „text“ fehlt.');
      return null;
    }
    final clean = textPrefix(text, 300);
    if (_paceProblem(clean, season.config) case final problem?) {
      corrections.add('Saisonplan $label: $problem');
      return null;
    }
    final original = kind == PlannedUnitKind.quality ? SeasonSchedule.split(base.q, fallbackTitle: base.qc).$2 : base.e;
    final proposed = workVolume(PlanTokens(season.config).fill(clean));
    final before = workVolume(PlanTokens(season.config).fill(original));
    if (proposed != null && before != null) {
      final grow = switch ((proposed, before)) {
        ((meters: final a?, seconds: _), (meters: final b?, seconds: _)) => a > b * runMaxGrowth,
        ((meters: _, seconds: final a?), (meters: _, seconds: final b?)) => a > b * runMaxGrowth,
        _ => false,
      };
      if (grow) {
        corrections.add('Saisonplan $label: mehr als 25 % mehr Umfang als im Plan.');
        return null;
      }
    }
    if (kind == PlannedUnitKind.quality && proposed == null) {
      notes.add('Ohne erkennbare Wiederholungen – auf der Uhr ein Schritt mit dem Text als Notiz.');
    }
    if (kind == PlannedUnitKind.easyRun && (proposed?.seconds ?? 0) > 120 * 60) {
      corrections.add('Saisonplan $label: lockerer Lauf höchstens 120 min.');
      return null;
    }
    final title = kind == PlannedUnitKind.quality
        ? textPrefix(_text(entry, ['titel', 'name']) ?? qualityTitle(clean), 40)
        : 'Lauf Zone 2';
    final body = kind == PlannedUnitKind.quality && clean.startsWith('$title:')
        ? clean.substring(title.length + 1).trim()
        : clean;
    return SeasonUnitChange(
      week: base.w,
      kind: kind,
      title: title,
      text: body,
      reason: reason,
      model: model,
      created: now,
    );
  }

  static SeasonUnitChange? _longRun(
    JsonValue entry,
    PlanWeek base,
    SeasonExchange season,
    String label,
    String reason,
    String model,
    DateTime now,
    List<String> corrections,
  ) {
    final text = _text(entry, ['text', 'beschreibung', 'description']);
    final km = entry['km']?.doubleValue ?? (text == null ? null : GarminWorkout.firstNumber(text, unit: 'km'));
    if (km == null || text == null) {
      corrections.add('Saisonplan $label: Longrun braucht „km“ und „text“.');
      return null;
    }
    if (_paceProblem(text, season.config) case final problem?) {
      corrections.add('Saisonplan $label: $problem');
      return null;
    }
    final limit = base.ph == 'Marathon-Taper' ? base.lr : base.lr * longRunMaxGrowth;
    if (km < 5 || km > longRunMaxKm || km > limit + 1e-9) {
      corrections.add(
        'Saisonplan $label: ${GermanFormat.decimal(km)} km – erlaubt sind 5 km bis ${GermanFormat.decimal(limit > longRunMaxKm ? longRunMaxKm : limit)} km '
        '(höchstens 10 % mehr als geplant, im Taper nicht mehr).',
      );
      return null;
    }
    return SeasonUnitChange(
      week: base.w,
      kind: PlannedUnitKind.longRun,
      title: 'Longrun',
      text: textPrefix(text, 300),
      longRunKm: km,
      reason: reason,
      model: model,
      created: now,
    );
  }

  /// Übernommene Vorschläge (gleiche Woche und Art ersetzt die bisherige Anpassung, „zurücksetzen“ entfernt sie).
  static SeasonPlanSettings apply(
    SeasonPlanSettings settings,
    List<SeasonChangeProposal> proposals, {
    required Set<String> selected,
  }) {
    final result = settings.copy();
    for (final proposal in proposals) {
      if (!selected.contains(proposal.id)) continue;
      result.changes.removeWhere((change) => change.id == proposal.id);
      if (!proposal.reset) result.changes.add(proposal.change);
    }
    result.changes.sort((a, b) => a.id.compareTo(b.id));
    return result;
  }
}

/// Abschnitt „Saisonplan“ im Export: kommende Wochen mit eingesetzten Werten, Planerfüllung der letzten Wochen,
/// Zwift-Bibliothek, Zeitrahmen und Grenzen – damit die KI Schwimmen, Laufintervalle und Rad prüfen und im Block
/// `saisonplan` anpassen kann.
abstract final class SeasonPlanExport {
  static const weeksAhead = 8;
  static const weeksBack = 4;

  static List<String> section(
    SeasonExchange season, {
    required List<GarminActivity> activities,
    required Set<CalendarDay> gymDays,
  }) {
    final schedule = season.effective;
    final tokens = PlanTokens(season.config);
    final config = season.config;
    final start = schedule.index(season.today);
    if (start == null) return const [];
    final lines = <String>[
      '## Saisonplan Ausdauer (bitte prüfen und bei Bedarf anpassen)',
      '',
      '- Testwerte: FTP ${config.ftpWatts} W, CSS ${GermanFormat.minutesSeconds(config.cssSecondsPer100m)} /100 m, '
          'Lauf-Schwelle ${GermanFormat.minutesSeconds(config.thresholdPaceSecondsPerKm)} /km, Marathonpace '
          '${GermanFormat.minutesSeconds(config.marathonPaceSecondsPerKm)} /km, Renn-Laufpace '
          '${GermanFormat.minutesSeconds(config.racePaceSecondsPerKm)} /km.',
      '- Wettkämpfe: Marathon am ${config.marathonDate.iso}, ${config.mainRaceDescription} am '
          '${config.mainRaceDate.iso} (Ziel: ${config.raceGoal}).',
      '- Platzhalter in Texten: §T§ Schwelle, §I§ Intervallband, §E§ locker, §MP§ Marathonpace, §R§ Renn-Laufpace '
          '(alle /km), §S0§/§S+2§/§S-4§ CSS ± Sekunden je 100 m, §W88§ = 88 % FTP in Watt.',
      '- Zeitrahmen Schwimmen je Phase (Regel der App, kürzt den Hauptteil): '
          '${SwimBudget.phaseMinutes.entries.map((entry) => '${entry.key} ${entry.value} min').join(', ')}; '
          'Entlastungswochen ${(SwimBudget.deloadFactor * 100).round()} %. Dauer geschätzt aus der CSS.',
      '',
    ];
    // Planerfüllung der letzten Wochen
    final done = <String>[];
    for (var index = start - weeksBack; index < start; index++) {
      if (index < 0) continue;
      final week = schedule.weeks[index];
      final units = PlanProgress.mark(
        schedule.units(week, config: config),
        week: week,
        activities: activities,
        gymDays: gymDays.toList(),
      ).where((unit) => adjustableKinds.contains(unit.kind));
      done.add(
        '- ${week.w} (${week.ph}): ${units.map((unit) => '${unit.kind.label} ${unit.done ? '✓' : '✗'}').join(', ')}',
      );
    }
    if (done.isNotEmpty) lines.addAll(['### Planerfüllung der letzten Wochen (✓ erledigt, ✗ offen)', ...done, '']);
    // Laufende Woche: Erledigtes markieren, damit die KI es nicht mehr ändert.
    final current = SeasonExchange.doneThisWeek(
      schedule,
      config: config,
      today: season.today,
      activities: activities,
      gymDays: gymDays,
    ).union(season.done);
    for (var index = start; index < schedule.weeks.length && index < start + weeksAhead; index++) {
      final week = schedule.weeks[index];
      final base = season.base.weeks.where((item) => item.w == week.w).firstOrNull ?? week;
      final phase = schedule.phases[week.ph];
      lines.add(
        '### Woche ab ${week.w} – ${week.ph}${week.f.isEmpty ? '' : ' – ${week.f}'}'
        '${index == start ? ' (laufende Woche)' : ''}${week.key == 'marathon' || week.key == 'race' ? ' – Rennwoche, nicht ändern' : ''}',
      );
      if (index == start && phase != null) {
        lines.add('- Musterwoche: ${phase.mw}');
        lines.add('- Priorität: ${phase.prio}');
      }
      for (final unit in schedule.units(week, config: config)) {
        if (!adjustableKinds.contains(unit.kind)) continue;
        final competition = [
          if (unit.isCompetition) ' 🏁 Wettkampf-Einheit (nicht ändern)',
          if (SeasonPlanImport.isTest(base, unit.kind)) ' – Test (nicht ändern)',
          if (current.contains(SeasonTransfer.id(week, unit.kind))) ' – ✓ erledigt (nicht ändern)',
        ].join();
        switch (unit.kind) {
          case PlannedUnitKind.swim:
            final steps = week.ss ?? const <SwimStep>[];
            lines.add(
              '- Schwimmen: ${unit.title} – ${unit.detail} (${SwimEstimate.meters(steps)} m, ≈ '
              '${SwimEstimate.minutes(steps, css: config.cssSecondsPer100m)} min, Rahmen ${SwimBudget.minutes(week)} min)'
              '$competition',
            );
            lines.add('  - schritte: `${jsonEncode([for (final step in steps) step.toJson()])}`');
          case PlannedUnitKind.bike:
            final blocks = unit.bikeBlocks;
            lines.add(
              '- Rad (Zwift${unit.zwiftCode == null ? ', eigenes Workout' : ' ${unit.zwiftCode}'}): ${unit.title} – '
              '${unit.detail}${blocks == null || unit.detail.endsWith(' min') ? '' : ' (${BikeWorkouts.minutes(blocks)} min)'}'
              '$competition',
            );
          default:
            lines.add('- ${unit.kind.label}: ${unit.title} – ${unit.detail}$competition');
            // Vorlage mit Platzhaltern: So bleiben geänderte Läufe nach einem neuen Test richtig.
            final template = switch (unit.kind) {
              PlannedUnitKind.quality => week.q,
              PlannedUnitKind.easyRun => week.e,
              PlannedUnitKind.longRun => week.l,
              _ => '',
            };
            if (template.contains('§') && competition.isEmpty) lines.add('  - vorlage: `$template`');
        }
        if (unit.adjustment case final note?) lines.add('  - $note');
      }
      if (week.z2.isNotEmpty) lines.add('- Zweite Radeinheit (nicht änderbar): ${tokens.fill(week.z2)}');
      lines.add('');
    }
    lines
      ..add('### Zwift-Workouts der App (Kürzel für `zwift`)')
      ..addAll([
        for (final workout in schedule.zw)
          '- ${workout.c} ${workout.n}: ${tokens.fill(workout.t)}'
              '${ZwiftLibrary.blocks(workout.c) == null ? '' : ' (${BikeWorkouts.minutes(ZwiftLibrary.blocks(workout.c)!)} min)'}',
      ])
      ..add('');
    return lines;
  }

  /// Antwortformat für den Block (Ausschnitt im JSON-Beispiel der Anleitung).
  static const example = [
    '  "saisonplan": {',
    '    "aenderungen": [',
    '      {"woche": "2027-01-11", "einheit": "schwimmen", "titel": "CSS 100er", "begruendung": "…", "schritte": [',
    '        {"t": "warmup", "m": 200}, {"t": "rep", "n": 10, "steps": [{"t": "int", "m": 100, "lo": 0, "hi": 0}, '
        '{"t": "rest", "s": 15}]}, {"t": "cool", "m": 200}]},',
    '      {"woche": "2027-01-11", "einheit": "rad", "zwift": "Z07", "begruendung": "…"},',
    '      {"woche": "2027-01-18", "einheit": "rad", "titel": "Sweet Spot 4×8", "schritte": [',
    '        {"art": "warmup", "min": 10, "ftp": 0.5, "ftp_bis": 0.75}, {"n": 4, "schritte": [',
    '        {"min": 8, "ftp": 0.88, "ftp_bis": 0.92}, {"art": "erholung", "min": 4, "ftp": 0.55}]},',
    '        {"art": "ausklang", "min": 5, "ftp": 0.45, "ftp_bis": 0.65}]},',
    '      {"woche": "2027-01-18", "einheit": "qualitaet", "titel": "Schwelle 3×2 km", '
        '"text": "3×2 km @ §T§ /km, 2 min Trab"},',
    '      {"woche": "2027-01-18", "einheit": "lauf_locker", "text": "45 min Zone 2 (Richtwert §E§ /km)"},',
    '      {"woche": "2027-01-25", "einheit": "longrun", "km": 15, "text": "15 km locker (§E§ bzw. HF Zone 2)"},',
    '      {"woche": "2027-02-01", "einheit": "schwimmen", "zuruecksetzen": true}',
    '    ]',
    '  },',
  ];

  /// Erklärung des Blocks in der Anleitung.
  static const rules =
      '- `saisonplan.aenderungen`: Prüfe Schwimmen, Laufintervalle (Qualitätslauf), lockere Läufe, Longrun und '
      'Rad/Zwift der kommenden Wochen anhand aller Daten (Erholung, Belastung, erledigte Einheiten, Auswertungen) und '
      'ändere nur, was sich begründen lässt – sonst nichts. Je Eintrag `woche` (Montag, JJJJ-MM-TT), `einheit` '
      '(schwimmen, rad, qualitaet, lauf_locker, longrun), `begruendung` und ein kurzer `titel`. Schwimmen mit `schritte` im Format oben '
      '(t: warmup, int, rest, rec, rep, cool; m in Metern, s in Sekunden, lo/hi = Sekunden je 100 m relativ zur CSS). '
      'Rad mit `zwift` (Kürzel aus der Liste) oder eigenen `schritte` (art, min, ftp als Anteil der FTP, ftp_bis; '
      'Wiederholung mit n). Laufen mit `text` und Platzhaltern statt fester Zeiten (siehe `vorlage`); Longrun '
      'zusätzlich `km`. '
      '`zuruecksetzen: true` stellt den ursprünglichen Plan wieder her. Regeln der App: nur kommende Wochen, keine '
      'Rennwochen, keine 🏁-Einheiten, keine Tests und nichts Erledigtes, keine neuen Einheiten, Laufumfang höchstens '
      '+25 %, Longrun höchstens +10 % '
      '(im Taper nicht länger), Rad 20–180 min und höchstens 40 min ab 95 % FTP, Schwimmen im Zeitrahmen der Phase. '
      'Geänderte Rad- und Schwimmeinheiten überträgt die App automatisch an Zwift bzw. die Uhr.';
}
