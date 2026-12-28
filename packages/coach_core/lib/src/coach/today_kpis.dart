import 'dart:math' as math;

import '../app/app_terms.dart';
import '../calendar/calendar_day.dart';
import '../garmin/daily_metrics.dart';
import '../json/json_value.dart';
import '../l10n/l10n.dart';
import '../util/enum_codec.dart';
import '../util/german_format.dart';
import 'daily_strain.dart';
import 'heart_rate_strain.dart';
import 'recovery_level.dart';

/// Ampel einer Kennzahl: Grün = im Zielbereich, Gelb = Aufmerksamkeit, Rot = kritisch bzw. hohe Belastung.
enum KpiStatus {
  good,
  moderate,
  critical,
  unknown;

  /// Die ungünstigere von beiden (unbekannt zählt nicht).
  KpiStatus worse(KpiStatus other) {
    if (this == unknown) return other;
    if (other == unknown) return this;
    return index >= other.index ? this : other;
  }
}

/// Eine Kennzahl für den Ring: Anteil 0–1, Wert in der Mitte, kurze Zeile darunter.
final class Kpi {
  const Kpi({
    required this.title,
    required this.value,
    required this.fraction,
    required this.status,
    required this.caption,
    this.secondaryFraction,
    this.valueStatus,
  });

  final String title;

  /// Text in der Ringmitte („82“, „7,4 h“, „11,3“, „–“).
  final String value;

  /// Gefüllter Anteil des Rings (0–1).
  final double fraction;

  /// Heller zweiter Abschnitt hinter [fraction] (beim Strain: noch geplant), ebenfalls 0–1 vom ganzen Ring.
  final double? secondaryFraction;
  final KpiStatus status;
  final String caption;

  /// Eigene Farbe für den Wert in der Mitte, wenn er etwas anderes aussagt als der Ring (beim Strain: noch nichts
  /// trainiert, aber viel geplant – die „0,0“ ist neutral, die Warnung gilt dem Geplanten). `null` = [status].
  final KpiStatus? valueStatus;
}

/// Die drei Kennzahlen oben auf „Heute“: Schlaf, Erholung, Strain (0–21). Regeln, keine KI; die Farbe der Erholung
/// folgt nie einer besseren Stufe als die Tagesampel der App.
abstract final class TodayKpis {
  /// Strain-Skala 0–21 aus Trainings-Stress-Punkten (TSS-artig): logarithmisch wie bei WHOOP, damit der Wert am
  /// oberen Ende immer schwerer steigt. 50 Punkte ≈ 8,9, 100 ≈ 14, 150 ≈ 17, 250 ≈ 19,7.
  static const strainMaximum = 21.0;
  static const strainScale = 91.0;

  static double strainOf(double points) =>
      points <= 0 ? 0 : (strainMaximum * (1 - math.exp(-points / strainScale)) * 10).roundToDouble() / 10;

  static String _decimal(double value) => GermanFormat.mark(value.toStringAsFixed(1));

  /// Schlaf: Schlafwert (0–100, Uhr oder WHOOP), sonst Schlafdauer gegen das Schlafziel.
  static Kpi sleep(DailyMetrics? metrics, {double targetHours = 8}) {
    final score = metrics?.sleepScore;
    final hours = metrics?.sleepHours;
    if (score != null) {
      return Kpi(
        title: tr('Schlaf'),
        value: '${score.round()}',
        fraction: (score / 100).clamp(0, 1),
        status: score >= 80
            ? KpiStatus.good
            : score >= 60
            ? KpiStatus.moderate
            : KpiStatus.critical,
        caption: hours == null ? tr('Schlafwert') : '${_decimal(hours)} h',
      );
    }
    if (hours != null) {
      final share = hours / targetHours;
      return Kpi(
        title: tr('Schlaf'),
        value: '${_decimal(hours)} h',
        fraction: share.clamp(0, 1),
        status: share >= 0.95
            ? KpiStatus.good
            : hours >= targetHours - 1
            ? KpiStatus.moderate
            : KpiStatus.critical,
        caption: metrics!.sleepIsReported ? tr('Deine Angabe') : tr('Ziel {0} h', [_decimal(targetHours)]),
      );
    }
    return Kpi(title: tr('Schlaf'), value: '–', fraction: 0, status: KpiStatus.unknown, caption: tr('keine Daten'));
  }

  static KpiStatus _levelStatus(RecoveryLevel? level) => switch (level) {
    RecoveryLevel.normal => KpiStatus.good,
    RecoveryLevel.locker => KpiStatus.moderate,
    RecoveryLevel.pause => KpiStatus.critical,
    null => KpiStatus.unknown,
  };

  /// Erholung: Erholungswert 0–100 (WHOOP-Recovery bzw. Training Readiness), sonst Body Battery beim Aufwachen,
  /// sonst nur die Tagesampel. Schwellen wie bei WHOOP: ab 67 grün, ab 34 gelb.
  static Kpi recovery(DailyMetrics? metrics, RecoveryLevel? level, {bool isReported = false}) {
    final ruled = _levelStatus(level);
    final (score, caption) = switch ((metrics?.trainingReadiness, metrics?.bodyBatteryAtWake)) {
      (final readiness?, _) => (readiness, ''),
      (_, final battery?) => (battery, AppTerms.bodyBattery),
      _ when level == null => (null, tr('keine Daten')),
      _ => (null, isReported ? tr('Deine Angabe') : tr('Tagesampel')),
    };
    if (score != null) {
      final measured = score >= 67
          ? KpiStatus.good
          : score >= 34
          ? KpiStatus.moderate
          : KpiStatus.critical;
      return Kpi(
        title: tr('Erholung'),
        value: GermanFormat.percent(score.round()),
        fraction: (score / 100).clamp(0, 1),
        status: measured.worse(ruled),
        caption: caption.isNotEmpty
            ? caption
            : switch (measured) {
                KpiStatus.good => tr('gut'),
                KpiStatus.moderate => tr('mittel'),
                _ => tr('niedrig'),
              },
      );
    }
    return Kpi(
      title: tr('Erholung'),
      value: switch (level) {
        RecoveryLevel.normal => tr('Gut'),
        RecoveryLevel.locker => tr('Mäßig'),
        RecoveryLevel.pause => tr('Pause'),
        null => '–',
      },
      fraction: switch (level) {
        RecoveryLevel.normal => 1,
        RecoveryLevel.locker => 0.6,
        RecoveryLevel.pause => 0.3,
        null => 0,
      },
      status: ruled,
      caption: caption,
    );
  }

  /// Belastungspunkte → gewichtete Pulsminuten, um Geplantes auf einen gemessenen Strain aufzuschlagen
  /// (100 Punkte ≈ 1 h an der Schwelle ≈ 250 gewichtete Minuten).
  static const pulseMinutesPerPoint = 2.5;

  /// Strain-Ring 0–21: gemessen (WHOOP bzw. Puls über den ganzen Tag) oder – ohne Pulsverlauf – aus den Trainings
  /// geschätzt; noch Geplantes hell obendrauf. Beim Strain aus dem Puls kommt Krafttraining obendrauf, weil der Puls
  /// Muskelarbeit kaum zeigt (sonst stünde nach einer Krafteinheit fast nichts im Ring).
  ///
  /// Farbe aus der Einordnung gegen den üblichen Tag. Rot nur, wenn es wirklich zu viel ist: sehr hoch, hoch an einem
  /// Pausetag oder hoch an einem lockeren Tag, an dem noch etwas geplant ist. Ist das Geplante schon erledigt, bleibt
  /// „hoch“ an einem lockeren Tag ein Hinweis (orange) – die Empfehlung „nichts mehr nachlegen“ steht in „Jetzt dran“.
  static Kpi strain(DailyStrain strain) {
    final pulse = strain.measured;
    final withStrength = pulse != null && strain.addsStrength;
    final measured = withStrength
        ? HeartRateStrain.strainOf(HeartRateStrain.loadOf(pulse) + strain.strengthDone * pulseMinutesPerPoint)
        : pulse;
    final done = measured ?? strainOf(strain.done);
    final total = measured == null
        ? strainOf(strain.total)
        : HeartRateStrain.strainOf(HeartRateStrain.loadOf(measured) + strain.planned * pulseMinutesPerPoint);
    final status = switch (strain.level) {
      StrainLevel.rest || StrainLevel.light || StrainLevel.moderate => KpiStatus.good,
      StrainLevel.high => switch (strain.recovery) {
        RecoveryLevel.pause => KpiStatus.critical,
        RecoveryLevel.locker when strain.planned > 0 => KpiStatus.critical,
        _ => KpiStatus.moderate,
      },
      StrainLevel.veryHigh => KpiStatus.critical,
    };
    return Kpi(
      title: tr('Belastung'),
      value: AppTerms.strain(done),
      fraction: done / strainMaximum,
      secondaryFraction: total > done ? total / strainMaximum : null,
      status: status,
      caption: total > done
          ? tr('+{0} geplant', [AppTerms.strainText(AppTerms.strainShown(total) - AppTerms.strainShown(done))])
          : withStrength
          ? tr('Puls + Kraft')
          : (measured == null ? tr('von {0}', [AppTerms.strainMaximum]) : strain.source.label),
      // Noch (fast) nichts trainiert: der Wert ist neutral, die Einordnung betrifft nur das Geplante.
      valueStatus: total <= 0 || done < 1 && total > done ? KpiStatus.unknown : null,
    );
  }
}

/// Bereiche der Seite „Heute“ zum Ein- und Ausblenden (Schlüssel `coach.todayDashboard`).
enum TodayModule implements RawEnum {
  kpis('kpis', 'Schlaf, Erholung, Belastung'),
  training('training', 'Training heute'),
  nutrition('nutrition', 'Ernährung heute'),
  ai('ai', 'KI-Empfehlungen'),
  suggestions('suggestions', 'Vorschläge zum Plan'),
  morningReport('morningReport', 'Morgenbericht (bis 12 Uhr)'),
  strainDetails('strainDetails', 'Belastung im Detail'),
  postWorkout('postWorkout', 'Nach dem Training'),
  weeklyReview('weeklyReview', 'Wochenrückblick'),
  motivation('motivation', 'Motivation und Begleiter'),
  hints('hints', 'Hinweise'),
  habits('habits', 'Gewohnheiten (offene Fragen)'),
  supplements('supplements', 'Supplemente (noch offen)'),
  week('week', 'Woche und Ziele');

  const TodayModule(this.rawValue, this._label);

  @override
  final String rawValue;
  final String _label;
  String get label => tr(_label);
}

/// Was auf „Heute“ zu sehen ist. Standard: das Wesentliche – Kennzahlen, Training, Empfehlungen, Vorschläge, Woche.
/// Gespeichert werden die ausgeblendeten Bereiche; neue Bereiche aus späteren Versionen erscheinen nach [standardHidden].
final class TodayDashboard {
  TodayDashboard({Set<TodayModule>? hidden}) : hidden = hidden ?? {...standardHidden};

  Set<TodayModule> hidden;

  static const standardHidden = {
    TodayModule.morningReport,
    TodayModule.strainDetails,
    TodayModule.postWorkout,
    TodayModule.motivation,
    TodayModule.hints,
  };

  bool shows(TodayModule module) => !hidden.contains(module);

  void set(TodayModule module, {required bool visible}) {
    hidden = visible ? ({...hidden}..remove(module)) : {...hidden, module};
  }

  Map<String, Object?> toJson() => {
    'hidden': [
      for (final module in TodayModule.values)
        if (hidden.contains(module)) module.rawValue,
    ],
  };

  static TodayDashboard? fromJson(Object? json) {
    final list = JsonValue(json)['hidden']?.arrayValue;
    if (list == null) return null;
    return TodayDashboard(hidden: {for (final item in list) ?enumFromRaw(TodayModule.values, item.raw)});
  }

  @override
  bool operator ==(Object other) =>
      other is TodayDashboard && other.hidden.length == hidden.length && other.hidden.containsAll(hidden);

  @override
  int get hashCode => Object.hashAllUnordered(hidden);
}

/// Hinweis „Verbinde eine Datenquelle“ auf „Heute“: nur ohne verbundene Quelle **und** ohne Tageswerte der letzten
/// sieben Tage (Werte können auch aus einer Sicherung oder von Hand stammen).
bool showsConnectSourceHint({
  required bool hasSource,
  required Iterable<CalendarDay> metricDays,
  required CalendarDay today,
}) => !hasSource && !metricDays.any((day) => !(day < today.adding(-7)));
