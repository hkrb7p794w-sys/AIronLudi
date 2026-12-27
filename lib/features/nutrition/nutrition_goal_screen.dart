import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/prefilled_fields.dart';
import '../../ui/tokens.dart';
import '../settings/nutrition_settings_screen.dart';
import 'nutrition_controller.dart';

/// Wie die Person ihr Gewichtsziel erreichen will: Tempo-Stufe oder Zieldatum.
enum _Horizon { pace, date }

/// Ernährungsziel an einer Stelle (neu in AIronLudi, Rückmeldung vom 06.12.2026): Richtung, Zielgewicht mit Tempo
/// oder Zieldatum, Alltag und Anpassung aus dem Verlauf. Die Vorschau rechnet mit denselben Regeln wie die Tagesziele
/// (Korridor, Richtungsregel, Schutzgrenzen) – was hier steht, gilt nach „Sichern“ im Reiter Ernährung.
class NutritionGoalScreen extends ConsumerStatefulWidget {
  const NutritionGoalScreen({super.key});

  @override
  ConsumerState<NutritionGoalScreen> createState() => _NutritionGoalScreenState();
}

/// Entwurf: Profil und Ernährungseinstellungen, wie sie nach „Übernehmen“ gespeichert würden.
typedef _Draft = ({UserProfile profile, NutritionSettings nutrition, GoalAssessment assessment, BodyProfile body});

class _NutritionGoalScreenState extends ConsumerState<NutritionGoalScreen> {
  static const _quickWeeks = [8, 12, 16, 24];

  late NutritionGoal _goal;
  late _Horizon _horizon;
  late WeightPace _pace;
  CalendarDay? _date;
  final _target = TextEditingController();
  final _prefilled = PrefilledFields();
  late double _activityFactor;
  late double _adjustment;
  List<GarminActivity>? _activities;
  Object? _loadError;

  CalendarDay get _today => CalendarDay.today();

  @override
  void initState() {
    super.initState();
    final stored = _stored();
    _goal = stored.goal;
    _readWeightPlan();
    _target.addListener(() => setState(() {}));
    _activityFactor = stored.activityFactor;
    _adjustment = stored.adjustment;
    unawaited(_load());
  }

  ({NutritionGoal goal, String targets, double activityFactor, double adjustment}) _stored() {
    final settings = ref.read(coachSettingsProvider);
    final profile = settings.profile;
    final nutrition = settings.nutrition;
    return (
      goal: profile.mode == ProfileMode.personal ? profile.intendedNutritionGoal : nutrition.goal,
      targets: jsonEncode(profile.targets.toJson()),
      activityFactor: nutrition.activityFactor,
      adjustment: nutrition.energyAdjustmentKilocalories,
    );
  }

  void _readWeightPlan() {
    final settings = ref.read(coachSettingsProvider);
    final targets = settings.profile.targets;
    final weeks = targets.weeksToTarget(_today);
    _date = targets.targetWeightDate ?? (weeks == null ? null : _today.adding(weeks * 7));
    _horizon = targets.targetWeightKilograms != null && _date != null && targets.weightPace == null
        ? _Horizon.date
        : _Horizon.pace;
    _pace = targets.weightPace ?? _nearestPace(settings.nutrition.weeklyWeightChangePercent);
    _prefilled.fill(
      _target,
      targets.targetWeightKilograms,
      (kilograms) => GermanFormat.decimal(Units.fromKilograms(kilograms)),
    );
  }

  Future<void> _openDetails() async {
    final before = _stored();
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NutritionSettingsScreen()));
    if (!mounted) return;
    final after = _stored();
    setState(() {
      if (after.goal != before.goal) _goal = after.goal;
      if (after.targets != before.targets) _readWeightPlan();
      if (after.activityFactor != before.activityFactor) _activityFactor = after.activityFactor;
      if (after.adjustment != before.adjustment) _adjustment = after.adjustment;
    });
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final activities = await ref.read(activityRepositoryProvider).all();
      if (mounted) setState(() => _activities = activities);
    } on Object catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  /// Tempo-Stufe, die dem bisher geplanten Tempo am nächsten liegt (Saisonplan, ältere Profile).
  WeightPace _nearestPace(double? rate) {
    final goal = _goal.hasPace ? _goal : NutritionGoal.lose;
    if (rate == null) return WeightPace.moderate;
    return WeightPace.values.reduce(
      (best, pace) => (pace.percent(goal)! - rate.abs()).abs() < (best.percent(goal)! - rate.abs()).abs() ? pace : best,
    );
  }

  double? get _targetKilograms {
    final value = _prefilled.metric(_target, Units.toKilograms);
    return value != null && GoalRules.isTargetWeight(value) ? value : null;
  }

  bool get _targetInvalid => _target.text.trim().isNotEmpty && _targetKilograms == null;

  ImprovementTargets _targetsDraft(ImprovementTargets current) {
    // Halten und Umformen haben kein Tempo: Zielgewicht und Zeitraum bleiben, wie sie sind.
    if (!_goal.hasPace) return current;
    final target = _targetKilograms;
    final byDate = _horizon == _Horizon.date && target != null && _date != null;
    return current.withWeightPlan(
      targetWeightKilograms: target,
      targetWeightDate: byDate ? _date : null,
      weightPace: byDate ? null : _pace,
    );
  }

  _Draft _draft(CoachSettings settings, GarminProfile? garmin) {
    final derived = settings.profile.copy()..nutritionGoal = null;
    final profile = settings.profile.copy()
      // Gleich wie aus den Trainingszielen: nichts festschreiben, damit spätere Zieländerungen weiter wirken.
      ..nutritionGoal = _goal == derived.intendedNutritionGoal ? null : _goal
      ..targets = _targetsDraft(settings.profile.targets);
    final nutrition = settings.nutrition.copy()
      ..activityFactor = _activityFactor
      ..energyAdjustmentKilocalories = _adjustment;
    final body = nutrition.profile(garmin, on: _today);
    final assessment = GoalRules.assess(profile, body, today: _today);
    GoalRules.apply(assessment, nutrition);
    return (profile: profile, nutrition: nutrition, assessment: assessment, body: body);
  }

  /// Prüfung von Zielgewicht und Zieldatum (nur im Modus „Zieldatum“).
  GoalTimelineCheck? _timelineCheck(_Draft draft) {
    final target = _targetKilograms;
    final weeks = draft.profile.targets.weeksToTarget(_today);
    if (!_goal.hasPace || _horizon != _Horizon.date || target == null || weeks == null) return null;
    return GoalTimeline.check(
      goal: _goal,
      currentKilograms: draft.body.weightKilograms,
      targetKilograms: target,
      weeks: weeks,
      heightCentimeters: draft.body.heightCentimeters,
      today: _today,
    );
  }

  void _apply(_Draft draft) {
    final settings = ref.read(coachSettingsProvider);
    settings
      ..nutrition = draft.nutrition
      ..profile = draft.profile;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final garmin = ref.watch(appModelProvider).sync.profile;
    final draft = _draft(settings, garmin);
    final check = _timelineCheck(draft);
    final withheld = draft.nutrition.weightTargetsWithheld;
    final save = _goal.hasPace && _targetInvalid ? null : () => _apply(draft);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Ernährungsziel')),
        // Kurz, damit der Titel auch bei großer Schrift auf kleinen Geräten ganz bleibt.
        actions: [if (!withheld) BarTextButton(tr('Sichern'), onPressed: save)],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: withheld
            ? [
                FormSection(
                  children: [
                    for (final note in draft.assessment.notes) ListTile(title: Text(note)),
                    ListTile(title: Text(tr('Die App gibt dir keine Gewichts- oder Kalorienziele vor.'))),
                  ],
                ),
              ]
            : [
                _goalSection(settings),
                if (_goal.hasPace) _weightPlanSection(draft, check),
                _previewSection(draft, settings, garmin, check),
                _everydaySection(),
                if (_adjustment != 0 || draft.nutrition.energyAdjustmentKilocalories != _adjustment)
                  _adjustmentSection(draft),
                FormSection(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.pie_chart_outline),
                      title: Text(tr('Makroziele, Protein und Körperwerte')),
                      trailing: const DisclosureChevron(),
                      onTap: _openDetails,
                    ),
                  ],
                ),
                if (save == null) const Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 0), child: MarkedInputNote()),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: FilledButton(onPressed: save, child: Text(tr('Sichern'))),
                ),
              ],
      ),
    );
  }

  static String _goalDetail(NutritionGoal goal) => switch (goal) {
    NutritionGoal.lose => tr('300–700 kcal unter deinem Bedarf, höchstens 1 % des Körpergewichts pro Woche.'),
    NutritionGoal.recomposition => tr('Fett ab, Muskeln auf: 100–300 kcal unter deinem Bedarf, viel Protein.'),
    NutritionGoal.maintain => tr('Essen wie dein Bedarf an diesem Tag.'),
    NutritionGoal.gain => tr('200–500 kcal über deinem Bedarf, höchstens 0,5 % des Körpergewichts pro Woche.'),
  };

  Widget _goalSection(CoachSettings settings) {
    final profile = settings.profile;
    final derived = (profile.copy()..nutritionGoal = null).intendedNutritionGoal;
    final personal = profile.mode == ProfileMode.personal;
    return FormSection(
      header: tr('Ziel'),
      footer: personal && _goal != derived
          ? tr(
              'Deine Trainingsziele würden „{0}“ ergeben. Deine Wahl hier gilt nur für die Ernährung; '
              'das Training bleibt, wie es ist.',
              [derived.shortLabel],
            )
          : tr(
              'Die Tagesziele liegen immer auf der Seite deines Ziels: beim Zunehmen über dem Bedarf, beim Abnehmen '
              'darunter – auch mit eigenen Makros.',
            ),
      children: [
        for (final goal in const [
          NutritionGoal.lose,
          NutritionGoal.recomposition,
          NutritionGoal.maintain,
          NutritionGoal.gain,
        ])
          ListTile(
            title: Text(goal.shortLabel),
            subtitle: Text(_goalDetail(goal)),
            selected: goal == _goal,
            trailing: goal == _goal ? const Icon(Icons.check) : null,
            onTap: () => setState(() => _goal = goal),
          ),
      ],
    );
  }

  Widget _weightPlanSection(_Draft draft, GoalTimelineCheck? check) {
    final weight = draft.body.weightKilograms;
    final target = _targetKilograms;
    final colors = AppColors.of(context);
    // Zielgewicht auf der falschen Seite (z. B. noch vom Abnehmen): Die App hielte sonst nur das Gewicht.
    final wrongSide = target != null && (target - weight).sign != _goal.direction;
    return FormSection(
      header: tr('Zielgewicht und Tempo'),
      footer: tr(
        'Aktuell {0} kg. Mit Zielgewicht hält die App dein Gewicht, sobald du es '
        'erreicht hast; ohne plant sie nur mit dem Tempo.',
        [GermanFormat.decimal(weight)],
      ),
      children: [
        StackingTile(
          title: Text(tr('Zielgewicht')),
          subtitle: _targetInvalid
              ? Text(GoalRules.targetWeightHint, style: TextStyle(color: Theme.of(context).colorScheme.error))
              : null,
          trailing: SizedBox(
            width: hasLargeText(context) ? null : 130,
            child: TextField(
              controller: _target,
              textAlign: hasLargeText(context) ? TextAlign.start : TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: tr('optional'),
                suffixText: Units.weightUnit,
                border: InputBorder.none,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<_Horizon>(
              segments: [
                ButtonSegment(value: _Horizon.pace, label: SegmentLabel(tr('Tempo'))),
                ButtonSegment(value: _Horizon.date, label: SegmentLabel(tr('Zieldatum'))),
              ],
              selected: {_horizon},
              showSelectedIcon: false,
              onSelectionChanged: (selection) => setState(() {
                _horizon = selection.first;
                if (_horizon == _Horizon.date) _date ??= _today.adding(12 * 7);
              }),
            ),
          ),
        ),
        if (wrongSide && check == null)
          ListTile(
            leading: Icon(Icons.warning_amber_rounded, color: colors.caution),
            title: Text(
              tr(
                'Dein Zielgewicht ({0} kg) liegt nicht '
                '{1} deinem Gewicht. Ändere es oder lass es leer – sonst hält die '
                'App nur dein Gewicht.',
                [GermanFormat.decimal(target), _goal.direction < 0 ? tr('unter') : tr('über')],
              ),
            ),
          ),
        if (_horizon == _Horizon.pace)
          for (final pace in WeightPace.values) _paceTile(pace, weight)
        else ...[
          if (target == null)
            ListTile(
              leading: Icon(Icons.info_outline, color: colors.info),
              title: Text(tr('Trag ein Zielgewicht ein, dann rechnet die App das Tempo bis zum Datum aus.')),
            ),
          ListTile(
            title: Text(tr('Zieldatum')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _date == null ? tr('wählen') : GermanFormat.date(_date!),
                  style: TextStyle(color: AppColors.muted(context)),
                ),
                const DisclosureChevron(),
              ],
            ),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: (_date ?? _today.adding(12 * 7)).referenceDate,
                firstDate: _today.adding(7).referenceDate,
                lastDate: _today.adding(2 * 365).referenceDate,
              );
              if (picked != null) setState(() => _date = CalendarDay.fromDate(picked));
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final weeks in _quickWeeks)
                  ChoiceChip(
                    label: Text(tr('{0} Wochen', [weeks])),
                    selected: _date == _today.adding(weeks * 7),
                    onSelected: (_) => setState(() => _date = _today.adding(weeks * 7)),
                  ),
              ],
            ),
          ),
          if (check != null && check.isFine)
            ListTile(
              leading: Icon(Icons.check_circle, color: colors.good),
              title: Text(
                tr(
                  'Passt: etwa {0} kcal '
                  '{1} am Tag '
                  '({2} % pro Woche).',
                  [
                    formatKilocalories(check.plannedDailyKilocalories.abs()),
                    _goal == NutritionGoal.lose ? tr('Defizit') : tr('Überschuss'),
                    GermanFormat.number((check.plannedWeeklyPercent.abs() * 100).roundToDouble() / 100),
                  ],
                ),
              ),
            )
          else if (check != null) ...[
            ListTile(
              leading: Icon(Icons.warning_amber_rounded, color: colors.caution),
              title: Text(check.message),
            ),
            if (check.verdict == TimelineVerdict.tooFast && check.realisticDay != null)
              ListTile(
                leading: const Icon(Icons.event_available),
                title: Text(tr('Realistisches Datum übernehmen ({0})', [GermanFormat.date(check.realisticDay!)])),
                onTap: () => setState(() => _date = check.realisticDay),
              ),
          ],
        ],
      ],
    );
  }

  Widget _paceTile(WeightPace pace, double weight) {
    final kcal = EnergyCorridor.balance(
      _goal,
      weeklyChangePercent: pace.weeklyChangePercent(_goal),
      weightKilograms: weight,
      fallbackKilocalories: 0,
    );
    final kilograms = kcal * 7 / EnergyCorridor.kilocaloriesPerKilogram;
    final sign = kilograms > 0 ? '+' : '−';
    return ListTile(
      title: Text(pace.label),
      subtitle: Text(
        tr(
          'etwa {0}{1} kg pro Woche · '
          '{2} kcal {3} am Tag',
          [
            sign,
            GermanFormat.number((kilograms.abs() * 100).roundToDouble() / 100),
            formatKilocalories(kcal.abs()),
            kcal < 0 ? tr('Defizit') : tr('Überschuss'),
          ],
        ),
      ),
      selected: pace == _pace,
      trailing: pace == _pace ? const Icon(Icons.check) : null,
      onTap: () => setState(() => _pace = pace),
    );
  }

  Widget _previewSection(_Draft draft, CoachSettings settings, GarminProfile? garmin, GoalTimelineCheck? check) {
    final activities = _activities;
    if (_loadError != null) {
      return FormSection(
        header: tr('So rechnet die App'),
        children: [
          ListTile(
            title: Text(
              tr('Die Vorschau konnte deine Aktivitäten nicht laden. Deine Auswahl kannst du trotzdem übernehmen.'),
            ),
          ),
          ListTile(leading: const Icon(Icons.refresh), title: Text(tr('Erneut versuchen')), onTap: _load),
        ],
      );
    }
    if (activities == null) {
      return FormSection(
        header: tr('So rechnet die App'),
        children: [ListTile(leading: Icon(Icons.hourglass_empty), title: Text(tr('Vorschau wird berechnet …')))],
      );
    }
    final week = DayTargets.week(
      _today,
      activities: activities,
      settings: settings,
      profile: garmin,
      nutrition: draft.nutrition,
    );
    final result = GoalForecast.compute(
      goal: draft.nutrition.goal,
      week: week,
      currentKilograms: draft.body.weightKilograms,
      heightCentimeters: draft.body.heightCentimeters,
      targetKilograms: draft.nutrition.goal.hasPace ? draft.profile.targets.targetWeightKilograms : null,
      today: _today,
    );
    if (result == null) {
      return FormSection(
        header: tr('So rechnet die App'),
        children: [
          ListTile(
            title: Text(
              tr(
                'Für eine Vorschau fehlen Körperwerte. Trag dein Gewicht unter „Makroziele, Protein und Körperwerte“ ein.',
              ),
            ),
          ),
        ],
      );
    }
    double average(Nutrient nutrient) => week.fold(0.0, (sum, day) => sum + (day.values[nutrient] ?? 0)) / week.length;
    final balance = result.dailyBalance;
    // Der Zeitplan-Hinweis steht schon beim Zieldatum. Ist das Ziel „Passt“, kommt aber laut Tageszielen deutlich
    // später, sagt die Vorschau es – sonst widersprächen sich die beiden Daten.
    final chosen = draft.profile.targets.targetWeightDate;
    final late = check != null && check.verdict != TimelineVerdict.tooFast && chosen != null
        ? GoalForecast.lateNote(result, chosen: chosen)
        : null;
    final notes = [
      ?late,
      for (final note in draft.assessment.notes)
        if (note != check?.message) note,
    ];
    final colors = AppColors.of(context);
    final reduced = GoalForecast.reducedNote(result);
    return FormSection(
      header: tr('So rechnet die App (nächste 7 Tage)'),
      footer: tr(
        '{2}{0}. '
        '7.700 kcal je kg sind eine Näherung; die App steuert anhand deiner Wägungen nach.'
        '{1}',
        [
          draft.nutrition.energyAdjustmentKilocalories != 0 ? tr(', mit der Anpassung aus deinem Verlauf') : '',
          reduced == null ? '' : ' $reduced',
          _countsTraining
              ? tr('Bedarf: Grundumsatz × Alltag plus Training aus Uhr und Plan')
              : tr('Bedarf: Grundumsatz × Alltag; Training zählt im Abo mit'),
        ],
      ),
      children: [
        LabeledRow(label: tr('Bedarf (Ø)'), value: tr('{0} kcal', [formatKilocalories(result.averageMaintenance)])),
        LabeledRow(label: tr('Tagesziel (Ø)'), value: tr('{0} kcal', [formatKilocalories(result.averageTarget)])),
        LabeledRow(
          label: balance.abs() < 5 ? tr('Bilanz') : (balance > 0 ? tr('Überschuss') : tr('Defizit')),
          value: balance.abs() < 5
              ? tr('ausgeglichen')
              : tr('{0}{1} kcal am Tag', [balance > 0 ? '+' : '−', formatKilocalories(balance.abs())]),
        ),
        LabeledRow(
          label: tr('Protein · Kohlenhydrate · Fett'),
          value:
              '${average(Nutrient.protein).round()} · ${average(Nutrient.carbs).round()} · '
              '${average(Nutrient.fat).round()} g',
        ),
        ListTile(title: Text(GoalForecast.sentence(result), style: AppText.headline(context))),
        // Bleibt das Gewicht gleich, sagt der Satz alles; die Zeilen wären dreimal dieselbe Zahl.
        if (result.weeklyKilograms.abs() >= 0.05)
          for (final point in result.points)
            LabeledRow(
              label: tr('In {0} Wochen ({1})', [point.weeks, dateFormat('d. MMM').format(point.day.referenceDate)]),
              value: Units.text('${GermanFormat.decimal(point.kilograms)} kg'),
            ),
        if ((result.target, result.targetDay) case (final target?, final day?))
          LabeledRow(
            label: tr('Ziel {0} kg', [GermanFormat.decimal(target)]),
            value: tr('etwa {0}', [GermanFormat.date(day)]),
          ),
        if (result.safetyLimited)
          ListTile(
            leading: Icon(Icons.info_outline, color: colors.info),
            title: Text(
              tr(
                'An manchen Tagen hebt eine Untergrenze (Grundumsatz, Energie fürs Training) das Ziel auf den Bedarf – '
                'dort gibt es kein Defizit.',
              ),
            ),
          ),
        for (final note in notes)
          ListTile(
            leading: Icon(Icons.info_outline, color: colors.info),
            title: Text(note),
          ),
      ],
    );
  }

  /// Ohne Abo gilt jeden Tag dasselbe Ziel.
  bool get _countsTraining => ref.read(coachSettingsProvider).access().hasTrainingTargets;

  Widget _everydaySection() {
    final colors = AppColors.of(context);
    void step(double delta) => setState(() => _activityFactor = ((_activityFactor + delta) * 10).round() / 10);
    return FormSection(
      header: tr('Alltag'),
      footer: _countsTraining
          ? tr(
              'Nur Alltag und Beruf: 1,4 sitzend, 1,6 viel auf den Beinen, 1,8 körperliche Arbeit. Training rechnet die App '
              'aus Uhr und Plan selbst dazu.',
            )
          : tr(
              '1,4 sitzend, 1,6 viel auf den Beinen, 1,8 körperliche Arbeit. Machst du viel Sport, stell etwas höher.',
            ),
      children: [
        ListTile(
          title: Text(tr('Aktivitätsfaktor ohne Sport {0}', [GermanFormat.decimal(_activityFactor)])),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: tr('Weniger'),
                icon: const Icon(Icons.remove),
                onPressed: _activityFactor <= 1.2 ? null : () => step(-0.1),
              ),
              IconButton(
                tooltip: tr('Mehr'),
                icon: const Icon(Icons.add),
                onPressed: _activityFactor >= 2.0 ? null : () => step(0.1),
              ),
            ],
          ),
        ),
        if (_activityFactor > 1.6)
          ListTile(
            leading: Icon(Icons.warning_amber_rounded, color: colors.caution),
            title: Text(
              tr(
                'Über 1,6 passt nur zu körperlicher Arbeit. Wer Sport in den Faktor einrechnet, zählt das Training doppelt '
                '– der Bedarf wirkt dann zu hoch.',
              ),
            ),
          ),
      ],
    );
  }

  Widget _adjustmentSection(_Draft draft) {
    final applied = draft.nutrition.energyAdjustmentKilocalories;
    final value = tr('{0}{1} kcal am Tag', [
      applied > 0 ? '+' : (applied < 0 ? '−' : ''),
      GermanFormat.grouped(applied.abs()),
    ]);
    return FormSection(
      header: tr('Anpassung aus dem Verlauf'),
      footer: applied != _adjustment
          ? tr('Neue Richtung: Die Anpassung beginnt neu – sie wurde am bisherigen Tempo gemessen.')
          : tr(
              'Aus deinem Gewichtsverlauf. Sie verschiebt den Bedarf; das Tagesziel bleibt auf der Seite deines Ziels.',
            ),
      children: [
        LabeledRow(label: tr('Anpassung'), value: value),
        if (applied != 0)
          ListTile(
            title: Text(tr('Zurücksetzen'), style: TextStyle(color: AppColors.of(context).alert)),
            onTap: () => setState(() => _adjustment = 0),
          ),
      ],
    );
  }
}
