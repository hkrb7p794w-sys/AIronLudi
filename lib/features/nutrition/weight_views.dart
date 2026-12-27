import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/repositories/meal_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/chart_axes.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/platform_names.dart';
import '../../ui/tokens.dart';
import 'nutrition_controller.dart';
import 'nutrition_goal_screen.dart';

String _signed(double value) => (value > 0 ? '+' : (value < 0 ? '−' : '')) + GermanFormat.number(value.abs());

String _shortDate(CalendarDay day) => dateFormat('d. MMM').format(day.referenceDate);

/// Gewichtsverlauf: Wägungen eintragen (oder von Garmin), Trend über 28 Tage und Vorschlag, die Tagesenergie
/// nachzusteuern. Die Anpassung übernimmt die Person selbst; die App ändert nichts ohne Zustimmung
/// (Port von `WeightTrendView.swift`).
class WeightTrendScreen extends ConsumerStatefulWidget {
  const WeightTrendScreen({super.key});

  @override
  ConsumerState<WeightTrendScreen> createState() => _WeightTrendScreenState();
}

class _WeightTrendScreenState extends ConsumerState<WeightTrendScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  DateTime _date = DateTime.now();
  List<StoredMeal> _meals = const [];
  List<GarminActivity> _activities = const [];

  CalendarDay get _today => CalendarDay.today();

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    unawaited(_load());
    // Ansehen zählt als Wochen-Check-in (`NutritionCheckIn`) – nach dem ersten Bild, nicht während des Aufbaus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final settings = ref.read(coachSettingsProvider);
      if (settings.nutrition.lastCheckInDay != _today) {
        settings.nutrition = settings.nutrition.copy()..lastCheckInDay = _today;
      }
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final results = await (ref.read(mealRepositoryProvider).all(), ref.read(activityRepositoryProvider).all()).wait;
    if (!mounted) return;
    setState(() {
      _meals = results.$1;
      _activities = results.$2;
    });
  }

  double? get _parsedInput {
    final entered = parseNumber(_input.text);
    final value = entered == null ? null : Units.toKilograms(entered);
    return value != null && value >= 30 && value <= 250 ? value : null;
  }

  void _change(CoachSettings settings, void Function(NutritionSettings nutrition) update) {
    final copy = settings.nutrition.copy();
    update(copy);
    settings.nutrition = copy;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final model = ref.watch(appModelProvider);
    final garmin = model.sync.profile;
    final today = _today;
    final entries = WeightTrend.merged(model.allWeights);
    final nutrition = settings.nutrition;
    final body = nutrition.profile(garmin, on: today);
    final safety = GoalRules.weightGuard(nutrition, body);
    final result = WeightTrend.trend(entries, today: today);
    final expenditure = _expenditure(settings, garmin, entries, body);
    final currentWeight = entries.lastOrNull?.kilograms ?? body.weightKilograms;
    // Prognose aus den Tageszielen der kommenden Woche – dieselben Zahlen wie im Reiter Ernährung, deshalb in beiden
    // Richtungen stimmig mit dem Ziel (zählt auch Trainingstage ohne Defizit mit).
    final forecast = safety == WeightGoalGuard.noTargets
        ? null
        : GoalForecast.compute(
            goal: nutrition.goal,
            week: DayTargets.week(today, activities: _activities, settings: settings, profile: garmin),
            currentKilograms: currentWeight,
            heightCentimeters: body.heightCentimeters,
            targetKilograms: nutrition.goal.hasPace ? settings.profile.targets.targetWeightKilograms : null,
            today: today,
          );
    // Verglichen wird mit dem Tempo, das die Tagesziele tatsächlich ergeben (nicht mit dem Wunschtempo).
    final planKnown = nutrition.goal == NutritionGoal.maintain || forecast != null;
    final plannedPercent = nutrition.goal == NutritionGoal.maintain
        ? null
        : forecast?.weeklyPercent ?? nutrition.weeklyWeightChangePercent;
    final theme = Theme.of(context);
    TextStyle? secondary([Color? color]) =>
        theme.textTheme.bodyMedium?.copyWith(color: color ?? theme.colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: Text(tr('Gewichtsverlauf'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Wägung eintragen'),
            footer: tr(
              'Wägungen aus deinen Datenquellen (Waage, Uhr, Gesundheitsdaten) kommen beim Abruf dazu; deine Eingabe hat Vorrang.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _input,
                  focusNode: _focus,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Gewicht'), suffixText: Units.weightUnit),
                ),
              ),
              ListTile(
                title: Text(tr('Tag')),
                trailing: Text(GermanFormat.date(CalendarDay.fromDate(_date))),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) setState(() => _date = picked);
                },
              ),
              ListTile(
                leading: const Icon(Icons.add_circle),
                title: Text(tr('Eintragen')),
                enabled: _parsedInput != null,
                onTap: () {
                  final value = _parsedInput;
                  if (value == null) return;
                  settings.logWeight(value, on: CalendarDay.fromDate(_date));
                  model.refreshGoalGuards();
                  _input.clear();
                  _focus.unfocus();
                },
              ),
            ],
          ),
          if (result != null)
            _trendSection(result, entries, settings, expenditure, safety, planKnown, plannedPercent)
          else
            FormSection(
              children: [
                ListTile(
                  title: Text(
                    tr(
                      'Für einen Trend braucht die App mindestens {0} Wägungen über '
                      '{1} Tage. Am besten täglich morgens nach dem Aufstehen wiegen.',
                      [WeightTrend.minimumEntries, WeightTrend.minimumSpanDays],
                    ),
                    style: secondary(),
                  ),
                ),
              ],
            ),
          if (forecast != null) _forecastSection(forecast),
          if (safety != WeightGoalGuard.noTargets)
            if (_intakeForecast(settings, garmin, body, expenditure, currentWeight) case final intakeForecast?)
              _intakeForecastSection(
                intakeForecast,
                measured: expenditure?.$1.plausible ?? false,
                hint: forecast == null
                    ? null
                    : GoalForecast.intakeHint(
                        goal: nutrition.goal,
                        averageIntake: intakeForecast.averageIntake,
                        averageTarget: forecast.averageTarget,
                        maintenance: intakeForecast.maintenance,
                      ),
              ),
          if (expenditure != null && safety != WeightGoalGuard.noTargets)
            _expenditureSection(expenditure.$1, expenditure.$2, settings, safety),
          if (nutrition.energyAdjustmentKilocalories != 0)
            FormSection(
              footer: tr(
                'Die Anpassung gilt für alle Tagesziele. Die Untergrenze für die Energieverfügbarkeit bleibt bestehen.',
              ),
              children: [
                LabeledRow(
                  label: tr('Aktuelle Anpassung'),
                  value: tr(
                    '{0}'
                    '{1} kcal pro Tag',
                    [
                      nutrition.energyAdjustmentKilocalories > 0 ? '+' : '−',
                      GermanFormat.grouped(nutrition.energyAdjustmentKilocalories.abs()),
                    ],
                  ),
                ),
                ListTile(
                  title: Text(tr('Zurücksetzen'), style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: () => _change(settings, (value) {
                    value
                      ..energyAdjustmentKilocalories = 0
                      ..energyAdjustedDay = null;
                  }),
                ),
              ],
            ),
          FormSection(
            header: tr('Verlauf'),
            children: [
              if (entries.isEmpty) ListTile(title: Text(tr('Noch keine Wägungen.'), style: secondary())),
              for (final entry in entries.reversed.take(60))
                Dismissible(
                  key: ValueKey(entry.id),
                  direction: entry.source == WeightSource.manual ? DismissDirection.endToStart : DismissDirection.none,
                  background: Container(color: AppColors.of(context).alert),
                  onDismissed: (_) {
                    settings.removeWeight(entry.day);
                    model.refreshGoalGuards();
                  },
                  child: ListTile(
                    title: Text(GermanFormat.date(entry.day)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          Units.text('${GermanFormat.number(entry.kilograms)} kg'),
                          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          weightSourceIcon(entry.source),
                          size: 18,
                          color: theme.colorScheme.onSurfaceVariant,
                          semanticLabel: weightSourceLabel(entry.source),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Verbrauch laut Ernährung und Gewicht mit dem Bedarf laut Formel an denselben Tagen.
  Map<CalendarDay, double> _intake() {
    final intake = <CalendarDay, double>{};
    for (final meal in _meals) {
      intake[meal.day] = (intake[meal.day] ?? 0) + (NutritionSummary.totals(meal.items)[Nutrient.kcal] ?? 0);
    }
    return intake;
  }

  /// Bedarf laut Formel ohne Ziel, Anpassungen und eigene Makros (Grundumsatz × Alltag + Training des Tages), Schnitt
  /// über die Tage mit Einträgen seit [start].
  double? _formulaMaintenance(CoachSettings settings, GarminProfile? garmin, Iterable<CalendarDay> days) {
    final values = [
      for (final day in days)
        NutritionPlanner.compute(
          activities: _activities.where((activity) => activity.day == day).toList(),
          planItems: const [],
          settings: settings.nutrition,
          garminProfile: garmin,
          day: day,
          hasGarminData: true,
        ).maintenanceKilocalories,
    ];
    return values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;
  }

  (ExpenditureResult, double)? _expenditure(
    CoachSettings settings,
    GarminProfile? garmin,
    List<WeightEntry> entries,
    BodyProfile body,
  ) {
    final today = _today;
    final intake = _intake();
    final result = Expenditure.estimate(
      intake: intake,
      weights: entries,
      today: today,
      basalMetabolicRate: NutritionPlanner.mifflinStJeor(body),
    );
    if (result == null) return null;
    final start = today.adding(-Expenditure.windowDays);
    final formula = _formulaMaintenance(settings, garmin, intake.keys.where((day) => day >= start && day < today));
    return formula == null ? null : (result, formula);
  }

  /// „Wenn du weiter so isst“: gegen den gemessenen Verbrauch, sonst gegen die Formel.
  IntakeForecastResult? _intakeForecast(
    CoachSettings settings,
    GarminProfile? garmin,
    BodyProfile body,
    (ExpenditureResult, double)? expenditure,
    double weight,
  ) {
    final today = _today;
    final intake = _intake();
    final measured = expenditure != null && expenditure.$1.plausible ? expenditure.$1.kilocalories : null;
    final start = today.adding(-IntakeForecast.windowDays);
    // Ohne gemessenen Verbrauch: Formel plus Anpassung aus dem Verlauf – derselbe Bedarf wie in den Tageszielen.
    final formula = _formulaMaintenance(settings, garmin, intake.keys.where((day) => day >= start && day < today));
    final maintenance =
        measured ?? (formula == null ? null : formula + settings.nutrition.energyAdjustmentKilocalories);
    if (maintenance == null) return null;
    return IntakeForecast.compute(intake: intake, maintenance: maintenance, weightKilograms: weight, today: today);
  }

  Widget _intakeForecastSection(IntakeForecastResult result, {required bool measured, String? hint}) {
    final balance = result.dailyBalance.round();
    return FormSection(
      header: tr('Wenn du weiter so isst'),
      footer: tr(
        'Geglätteter Schnitt der letzten {0} erfassten Tage gegen deinen {1}'
        'Bedarf. Realistisch heißt: höchstens 1 % des Körpergewichts pro Woche ab- bzw. 0,5 % zunehmen – mehr ist '
        'kein Fett- oder Muskelgewebe, sondern Wasser und Glykogen. Die ersten Tage zeigt die Waage deshalb oft '
        'mehr oder weniger als hier. Der Körper passt sich an; die App rechnet nicht weiter als 4 Wochen.',
        [result.days, measured ? tr('gemessenen ') : ''],
      ),
      children: [
        ListTile(title: Text(IntakeForecast.sentence(result))),
        // Essen und Ziel passen nicht zusammen (z. B. Zunehmen, aber unter dem Bedarf): sagen, was fehlt.
        if (hint != null)
          ListTile(
            leading: Icon(Icons.info_outline, color: AppColors.of(context).info),
            title: Text(hint),
          ),
        LabeledRow(
          label: tr('Im Schnitt gegessen'),
          value: tr('{0} kcal', [GermanFormat.grouped(result.averageIntake)]),
        ),
        LabeledRow(label: tr('Bedarf'), value: tr('{0} kcal', [GermanFormat.grouped(result.maintenance)])),
        LabeledRow(
          label: tr('Bilanz'),
          value: tr('{0}{1} kcal pro Tag', [
            balance > 0
                ? '+'
                : balance < 0
                ? '−'
                : '',
            balance.abs(),
          ]),
        ),
        LabeledRow(
          label: tr('Pro Woche'),
          value: Units.text(
            '${result.weeklyKilograms > 0
                ? '+'
                : result.weeklyKilograms < 0
                ? '−'
                : ''}${GermanFormat.decimal(result.weeklyKilograms.abs())} kg',
          ),
        ),
        if (result.capped)
          ListTile(
            leading: Icon(Icons.info_outline, color: AppColors.of(context).caution),
            title: Text(
              tr(
                'Rechnerisch wären es {0} kg pro Woche. So schnell '
                'geht es als Körpergewebe nicht – ein großer Teil wäre Wasser, und bei starkem Defizit leidet die '
                'Muskulatur.',
                [GermanFormat.decimal(result.rawWeeklyKilograms.abs())],
              ),
            ),
          ),
      ],
    );
  }

  Widget _trendSection(
    WeightTrendResult result,
    List<WeightEntry> entries,
    CoachSettings settings,
    (ExpenditureResult, double)? expenditure,
    WeightGoalGuard safety,
    bool planKnown,
    double? plannedPercent,
  ) {
    final theme = Theme.of(context);
    final today = _today;
    final start = today.adding(-(WeightTrend.windowDays - 1));
    final recent = entries.where((entry) => entry.day >= start).toList();
    final secondary = TextStyle(color: theme.colorScheme.onSurfaceVariant);
    final List<Widget> advice;
    if (expenditure != null && expenditure.$1.plausible && safety != WeightGoalGuard.noTargets) {
      advice = [
        ListTile(
          title: Text(tr('Die Anpassung ergibt sich aus deinem gemessenen Verbrauch (siehe unten).'), style: secondary),
        ),
      ];
    } else if (planKnown) {
      final value = WeightTrend.adviceAfter(
        advice: WeightTrend.advice(
          result: result,
          plannedPercent: plannedPercent,
          currentAdjustment: settings.nutrition.energyAdjustmentKilocalories,
          safety: safety,
        ),
        adjusted: settings.nutrition.energyAdjustedDay,
        today: CalendarDay.today(),
      );
      advice = [
        ListTile(
          leading: Icon(
            value.kind == WeightAdviceKind.onTrack ? Icons.check_circle : Icons.sync,
            color: switch (value.kind) {
              WeightAdviceKind.tooFast => AppColors.of(context).caution,
              WeightAdviceKind.onTrack => AppColors.of(context).good,
              _ => AppColors.of(context).info,
            },
          ),
          title: Text(value.message),
        ),
        if (value.kilocalories != 0)
          ListTile(
            leading: const Icon(Icons.check),
            title: Text(
              tr('Übernehmen ({0}{1} kcal pro Tag)', [
                value.kilocalories > 0 ? '+' : '−',
                GermanFormat.grouped(value.kilocalories.abs()),
              ]),
            ),
            onTap: () => _change(settings, (nutrition) {
              nutrition
                ..energyAdjustmentKilocalories += value.kilocalories
                ..energyAdjustedDay = CalendarDay.today();
            }),
          ),
      ];
    } else {
      advice = [
        ListTile(
          title: Text(
            tr(
              'Lege unter „Ernährungsziel“ ein Tempo fest, dann vergleicht die App deinen Verlauf damit und schlägt '
              'Anpassungen vor.',
            ),
            style: secondary,
          ),
        ),
      ];
    }
    final values = [for (final entry in recent) Units.fromKilograms(entry.kilograms)];
    final minY = values.isEmpty ? 0.0 : (values.reduce((a, b) => a < b ? a : b) - 1).floorToDouble();
    final maxY = values.isEmpty ? 1.0 : (values.reduce((a, b) => a > b ? a : b) + 1).ceilToDouble();
    return FormSection(
      header: tr('Trend ({0} Wägungen, {1} Tage)', [result.entries, result.spanDays]),
      children: [
        Semantics(
          label: tr('Wägungen der letzten vier Wochen'),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
            child: SizedBox(
              height: 160,
              child: ScatterChart(
                ScatterChartData(
                  gridData: const FlGridData(drawVerticalLine: false),
                  minX: 0,
                  maxX: (WeightTrend.windowDays - 1).toDouble(),
                  minY: minY,
                  maxY: maxY,
                  scatterSpots: [
                    for (final entry in recent)
                      ScatterSpot(
                        start.daysUntil(entry.day).toDouble(),
                        Units.fromKilograms(entry.kilograms),
                        dotPainter: FlDotCirclePainter(
                          radius: 4,
                          color: entry.source == WeightSource.manual
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: AxisLabel.reservedSize(context),
                        interval: 7,
                        getTitlesWidget: (value, meta) =>
                            isCrowdedEdge(
                              value,
                              min: meta.min,
                              max: meta.max,
                              interval: meta.appliedInterval,
                              minGap: 1.1,
                            )
                            ? const SizedBox.shrink()
                            : SideTitleWidget(
                                meta: meta,
                                fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                                child: AxisLabel(_shortDate(start.adding(value.round()))),
                              ),
                      ),
                    ),
                    leftTitles: valueAxis(reservedSize: 36),
                  ),
                  borderData: FlBorderData(show: false),
                ),
              ),
            ),
          ),
        ),
        LabeledRow(
          label: tr('Trendgewicht heute'),
          value: Units.text('${GermanFormat.number(result.trendKilograms)} kg'),
        ),
        LabeledRow(label: tr('Änderung pro Woche'), value: GermanFormat.percent(_signed(result.weeklyPercent))),
        ...advice,
      ],
    );
  }

  /// Prognose aus den Tageszielen der kommenden Woche (Ab- und Zunehmen, Halten).
  Widget _forecastSection(GoalForecastResult forecast) {
    final balance = forecast.dailyBalance;
    final colors = AppColors.of(context);
    final reduced = GoalForecast.reducedNote(forecast);
    return FormSection(
      header: tr('Prognose mit deinen Tageszielen'),
      footer: tr(
        'Ø Tagesziel der kommenden 7 Tage gegen deinen Bedarf. Gesund: höchstens 1 % des Körpergewichts pro Woche '
        'ab, 0,5 % zu, nie unter BMI 18,5 ({0} kg). 7.700 kcal je kg '
        'sind eine Näherung – Wasser und Anpassung des Stoffwechsels verschieben den Verlauf, deshalb steuert die App '
        'anhand deiner Wägungen nach.'
        '{1}',
        [GermanFormat.number(forecast.floorKilograms), reduced == null ? '' : ' $reduced'],
      ),
      children: [
        ListTile(title: Text(GoalForecast.sentence(forecast))),
        LabeledRow(label: tr('Ziel'), value: forecast.goal.shortLabel),
        LabeledRow(
          label: balance >= 0 ? tr('Überschuss') : tr('Defizit'),
          value: tr('etwa {0} kcal pro Tag', [formatKilocalories(balance.abs())]),
        ),
        for (final point in forecast.points)
          LabeledRow(
            label: tr('In {0} Wochen ({1})', [point.weeks, _shortDate(point.day)]),
            value: Units.text('${GermanFormat.number(point.kilograms)} kg'),
          ),
        if ((forecast.target, forecast.weeksToTarget, forecast.targetDay) case (
          final target?,
          final weeks?,
          final day?,
        ))
          LabeledRow(
            label: tr('Ziel {0} kg', [GermanFormat.number(target)]),
            value: tr('in etwa {0} Wochen ({1})', [weeks, dateFormat('EEE, d. MMM').format(day.referenceDate)]),
          ),
        if (forecast.safetyLimited)
          ListTile(
            leading: Icon(Icons.info_outline, color: colors.info),
            title: Text(
              tr(
                'An manchen Tagen hebt eine Untergrenze (Grundumsatz, Energie fürs Training) das Ziel auf den Bedarf.',
              ),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.flag_outlined),
          title: Text(tr('Ernährungsziel anpassen')),
          trailing: const DisclosureChevron(),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NutritionGoalScreen())),
        ),
      ],
    );
  }

  Widget _expenditureSection(ExpenditureResult result, double formula, CoachSettings settings, WeightGoalGuard safety) {
    final current = settings.nutrition.energyAdjustmentKilocalories;
    final proposal = result.plausible
        ? Expenditure.adjustment(result, formulaMaintenance: formula, current: current, safety: safety)
        : null;
    return FormSection(
      header: tr('Gemessener Verbrauch'),
      footer: tr(
        'Aus {0} Tagen mit erfassten Mahlzeiten'
        '{1}'
        ' und dem Gewichtstrend. Nur so genau wie deine Erfassung.',
        [
          result.loggedDays,
          result.excludedDays > 0 ? tr(' ({0} unvollständige Tage nicht gezählt)', [result.excludedDays]) : '',
        ],
      ),
      children: [
        LabeledRow(
          label: tr('Verbrauch laut Verlauf'),
          value: tr('{0} kcal', [GermanFormat.grouped(result.kilocalories)]),
        ),
        LabeledRow(label: tr('Laut Formel'), value: tr('{0} kcal', [formatKilocalories(formula)])),
        LabeledRow(
          label: tr('Im Schnitt gegessen'),
          value: tr('{0} kcal', [GermanFormat.grouped(result.averageIntake)]),
        ),
        if (!result.plausible)
          ListTile(
            leading: Icon(Icons.warning, color: AppColors.of(context).caution),
            title: Text(
              tr(
                'Das Ergebnis ist unplausibel – vermutlich fehlen Mahlzeiten. Erfasse alles, was du isst, auch Getränke '
                'und Snacks.',
              ),
              style: TextStyle(color: AppColors.of(context).caution),
            ),
          )
        else if (proposal != null)
          ListTile(
            leading: const Icon(Icons.check),
            title: Text(
              proposal == 0
                  ? tr('Anpassung zurücksetzen (Formel passt)')
                  : tr('Tagesziele um {0}{1} kcal anpassen', [
                      proposal > 0 ? '+' : '−',
                      GermanFormat.grouped(proposal.abs()),
                    ]),
            ),
            onTap: () => _change(settings, (nutrition) => nutrition.energyAdjustmentKilocalories = proposal),
          )
        else
          ListTile(
            leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
            title: Text(
              tr('Deine Tagesziele passen zu deinem Verbrauch.'),
              style: TextStyle(color: AppColors.of(context).good),
            ),
          ),
      ],
    );
  }
}

IconData weightSourceIcon(WeightSource source) => switch (source) {
  WeightSource.manual => Icons.edit,
  WeightSource.garmin => Icons.watch,
  WeightSource.health => Icons.favorite,
};

String weightSourceLabel(WeightSource source) => switch (source) {
  WeightSource.manual => tr('eigene Eingabe'),
  WeightSource.garmin => tr('Garmin'),
  WeightSource.health => healthStoreName,
};
