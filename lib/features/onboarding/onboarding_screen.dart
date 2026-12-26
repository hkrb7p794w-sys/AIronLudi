import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_model.dart';
import '../../app/edition.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/liquid.dart';
import '../../ui/platform_names.dart';
import '../../ui/sport_style.dart';
import '../../ui/symbols.dart';
import '../../ui/weekday_picker.dart';
import '../settings/backup_screen.dart';
import 'onboarding_step.dart';
import 'personalization_widgets.dart';
import 'schedule_editor.dart';

export 'onboarding_step.dart';

/// Einrichtung und späteres Bearbeiten des Profils: Sportarten, Ziel, Fokus, Erfahrung, Körperdaten mit
/// Sicherheitscheck und Wochenplan. Die App passt Pläne, Ernährung und Empfehlungen daran an.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key, this.isEditing = false, this.initial});

  /// Beim Bearbeiten gibt es ein Schließen-Kreuz, beim ersten Start nicht.
  final bool isEditing;

  /// Ausgangswerte; `null` = neues Profil.
  final UserProfile? initial;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  OnboardingStep _step = OnboardingStep.sports;
  late UserProfile _draft;
  late PersonalGoals _goals;
  late TrackerSetup _tracker;

  bool _eventEnabled = false;
  final _eventName = TextEditingController();
  late DateTime _eventDate;
  EventKind _eventKind = EventKind.run10k;
  final _eventTarget = TextEditingController();
  final _runDistance = TextEditingController();
  final _runPace = TextEditingController();
  final _restingHeartRate = TextEditingController();
  final _targetWeight = TextEditingController();
  final _weeks = TextEditingController();
  final _currentRunKilometers = TextEditingController();

  final _weight = TextEditingController();
  final _height = TextEditingController();
  final _age = TextEditingController();

  /// Ohne Vorauswahl: Der Kalorienbedarf hängt daran, eine übersehene Vorgabe läge um gut 150 kcal daneben.
  bool? _isFemale;
  bool _goalsTouched = false;
  bool _scheduleTouched = false;
  Diet _diet = Diet.omnivore;

  Set<Weekday> _availableDays = {};

  AppModel get _model => ref.read(appModelProvider);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _eventDate = DateTime(now.year, now.month + 4, now.day);
    final initial = widget.initial?.copy() ?? UserProfile();
    final today = CalendarDay.today();
    _draft = initial;
    _goals = initial.effectiveGoals(today);
    _tracker = initial.tracker;
    if (initial.event case final event?) {
      _eventEnabled = true;
      _eventName.text = event.name;
      _eventDate = DateTime(event.date.year, event.date.month, event.date.day, 12);
      _eventKind = event.kind;
      _eventTarget.text = event.targetSeconds == null ? '' : TimeText.hms(event.targetSeconds!);
    }
    final targets = initial.targets;
    _runDistance.text = targets.runDistanceKilometers == null
        ? ''
        : GermanFormat.decimal(Units.fromKilometers(targets.runDistanceKilometers!));
    _runPace.text = targets.runPaceSecondsPerKilometer == null
        ? ''
        : GermanFormat.minutesSeconds(Units.fromPace(targets.runPaceSecondsPerKilometer!).round());
    _restingHeartRate.text = targets.restingHeartRate?.toString() ?? '';
    _targetWeight.text = targets.targetWeightKilograms == null
        ? ''
        : GermanFormat.decimal(Units.fromKilograms(targets.targetWeightKilograms!));
    _weeks.text = targets.weeksToTargetWeight?.toString() ?? '';
    _currentRunKilometers.text = initial.currentRunKilometersPerWeek == null
        ? ''
        : GermanFormat.decimal(Units.fromKilometers(initial.currentRunKilometersPerWeek!));
    _availableDays = initial.schedule.trainingDays.toSet();

    final model = _model;
    final known = model.settings.nutrition;
    final garmin = model.sync.profile;
    final body = known.profile(garmin, on: today);
    if (known.weightKilograms != null || garmin != null || widget.isEditing) {
      _weight.text = GermanFormat.decimal(Units.fromKilograms(body.weightKilograms));
      _height.text = '${Units.fromCentimeters(body.heightCentimeters).round()}';
      _age.text = '${body.age}';
      _isFemale = body.isFemale;
      _diet = known.diet;
    }
    for (final controller in [_weight, _height, _age, _targetWeight, _weeks, _eventTarget, _runPace]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _eventName,
      _eventTarget,
      _runDistance,
      _runPace,
      _restingHeartRate,
      _targetWeight,
      _weeks,
      _currentRunKilometers,
      _weight,
      _height,
      _age,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  // Daten

  /// Zahl aus einem Feld, umgerechnet in die metrische Einheit.
  static double? _number(TextEditingController field, double Function(double value) metric) =>
      switch (parseNumber(field.text)) {
        final value? => metric(value),
        null => null,
      };

  int? get _pace => switch (TimeText.seconds(_runPace.text)) {
    final seconds? => Units.toPace(seconds).round(),
    null => null,
  };

  BodyProfile? get _body {
    final (weight, height, age) = (
      _number(_weight, Units.toKilograms),
      _number(_height, Units.toCentimeters),
      int.tryParse(_age.text.trim()),
    );
    final isFemale = _isFemale;
    if (weight == null || height == null || age == null || isFemale == null) return null;
    return BodyProfile(weightKilograms: weight, heightCentimeters: height, age: age, isFemale: isFemale);
  }

  bool get _bodyIsValid {
    final body = _body;
    if (body == null) return false;
    return body.weightKilograms >= 30 &&
        body.weightKilograms <= 250 &&
        body.heightCentimeters >= 120 &&
        body.heightCentimeters <= 230 &&
        body.age >= 14 &&
        body.age <= 100;
  }

  /// Eingabeprüfung: Körperdaten bei Tippfehlern, sonst Ziele gegen Körperdaten und die Prognose der Uhr.
  List<InputIssue> get _inputIssues {
    final body = _body;
    if (body == null) return const [];
    if (!_bodyIsValid) return InputCheck.body(body);
    return InputCheck.goals(
      profile: _draft,
      body: body,
      predictions: _model.sync.racePredictions,
      today: CalendarDay.today(),
    );
  }

  GoalAssessment? get _assessment {
    final body = _body;
    if (!_bodyIsValid || body == null) return null;
    return GoalRules.assess(_draft, body, today: CalendarDay.today());
  }

  /// Übernimmt die Eingaben eines Schritts ins Profil.
  void _commit(OnboardingStep step) {
    switch (step) {
      case OnboardingStep.focus:
        _draft.event = _eventEnabled
            ? EventGoal(
                name: _eventName.text.trim().isEmpty ? _eventKind.label : _eventName.text,
                date: CalendarDay.fromDate(_eventDate),
                kind: _eventKind,
                targetSeconds: TimeText.seconds(_eventTarget.text),
              )
            : null;
        final previous = _draft.targets;
        final weeks = int.tryParse(_weeks.text.trim());
        _draft.targets = ImprovementTargets(
          runDistanceKilometers: _eventEnabled ? null : _number(_runDistance, Units.toKilometers),
          runPaceSecondsPerKilometer: _eventEnabled ? null : _pace,
          restingHeartRate: int.tryParse(_restingHeartRate.text.trim()),
          targetWeightKilograms: _number(_targetWeight, Units.toKilograms),
          weeksToTargetWeight: weeks,
          // Zieldatum und Tempo aus dem Ernährungsziel bleiben, bis hier ein neuer Zeitraum eingetragen wird.
          targetWeightDate: weeks == null || weeks == previous.weeksToTargetWeight ? previous.targetWeightDate : null,
          weightPace: previous.weightPace,
        );
      case OnboardingStep.level:
        _draft.currentRunKilometersPerWeek = _number(_currentRunKilometers, Units.toKilometers);
      default:
        break;
    }
  }

  /// Beim ersten Start nur, was der Plan braucht. Prioritäten und freie Ziele stehen später unter Ich › Profil.
  List<OnboardingStep> get _steps => [
    for (final step in OnboardingStep.values)
      if (widget.isEditing ||
          switch (step) {
            OnboardingStep.priorities => false,
            OnboardingStep.focus => _eventEnabled || _draft.weightGoal.losesWeight || _draft.weightGoal.gainsWeight,
            _ => true,
          })
        step,
  ];

  void _go(int direction) {
    // Tage gewählt, aber noch kein Plan: „Weiter“ schlägt ihn vor, wie es der Fußtext verspricht.
    if (direction > 0 && _step == OnboardingStep.schedule && _draft.schedule.isEmpty) _suggestSchedule();
    if (direction > 0) _commit(_step);
    if (direction > 0 && _step == OnboardingStep.sports && !widget.isEditing && !_goalsTouched) {
      _setGoals(_goals.copyWith(primary: Personalization.suggestedGoal(_draft.sports)));
    }
    final steps = _steps;
    final index = steps.indexOf(_step) + direction;
    if (index < 0 || index >= steps.length) return;
    setState(() => _step = steps[index]);
  }

  void _setGoals(PersonalGoals goals) {
    _goals = goals;
    // Neue Ziele bestimmen auch die Ernährungsrichtung (bleibt unter „Ernährungsziel“ änderbar).
    _draft
      ..goal = Personalization.fitnessGoal(goals)
      ..nutritionGoal = null;
    if (goals.has(TrainingGoal.competition)) _eventEnabled = true;
  }

  void _suggestSchedule() => _draft.schedule = SchedulePlanner.suggest(
    profile: _draft,
    availableDays: Weekday.values.where(_availableDays.contains).toList(),
  );

  bool get _canContinue => switch (_step) {
    OnboardingStep.sports => _draft.sports.isNotEmpty,
    OnboardingStep.body => _bodyIsValid,
    OnboardingStep.schedule => !_draft.schedule.isEmpty || (_availableDays.isNotEmpty && _draft.sports.isNotEmpty),
    _ => true,
  };

  void _finish() {
    _commit(OnboardingStep.focus);
    _commit(OnboardingStep.level);
    final model = _model;
    final today = CalendarDay.today();
    final before = _draft.effectiveGoals(today);
    _draft
      ..mode = ProfileMode.personal
      ..onboardingDone = true
      ..updateGoals(_goals, on: today)
      ..tracker = _tracker;
    final body = _body;
    model.settings.nutrition = model.settings.nutrition.copy()
      ..weightKilograms = body?.weightKilograms
      ..heightCentimeters = body?.heightCentimeters
      ..age = body?.age
      ..isFemale = body?.isFemale ?? model.settings.nutrition.isFemale
      ..diet = _diet;
    // Einmal am Ende der Einrichtung, sobald die App offen ist (`RootShell`).
    if (!widget.isEditing && ref.read(editionProvider) == AppEdition.store) {
      unawaited(ref.read(settingsStoreProvider).setBool(SettingsKeys.introducesPlus, true));
    }
    model.settings.profile = _draft;
    model.settings.applyProfileToNutrition(model.sync.profile);
    PersonalizationApply.applyDefaults(goals: _goals, before: before, tracker: _tracker, model: model);
    final providers = _tracker.providers;
    if (providers.contains(DataProvider.appleHealth) ||
        providers.contains(DataProvider.whoop) ||
        providers.contains(DataProvider.polar)) {
      model.health.isEnabled = true;
      unawaited(model.health.importNow(garminConnected: model.garmin.isConfigured));
    }
    if (widget.isEditing && mounted) Navigator.of(context).pop();
  }

  // Oberfläche

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: widget.isEditing,
      child: Scaffold(
        appBar: AppBar(
          title: CompactText(_step.title),
          automaticallyImplyLeading: false,
          leading: _step == OnboardingStep.sports
              ? null
              : IconButton(tooltip: tr('Zurück'), icon: const BackButtonIcon(), onPressed: () => _go(-1)),
          actions: [
            if (widget.isEditing)
              IconButton(
                tooltip: tr('Schließen'),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
          ],
        ),
        // Je Schritt ein eigener Schlüssel: Sonst übernimmt die nächste Liste die Scrollposition der vorigen.
        body: KeyedSubtree(
          key: ValueKey(_step),
          child: switch (_step) {
            OnboardingStep.sports => _sportsStep(),
            OnboardingStep.goal => _goalStep(),
            OnboardingStep.priorities => _prioritiesStep(),
            OnboardingStep.tracker => _trackerStep(),
            OnboardingStep.focus => _focusStep(),
            OnboardingStep.level => _levelStep(),
            OnboardingStep.body => _bodyStep(),
            OnboardingStep.schedule => _scheduleStep(),
            OnboardingStep.summary => _summaryStep(),
          },
        ),
        bottomNavigationBar: _bottomBar(),
      ),
    );
  }

  Widget _intro(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
  );

  Widget _sportsStep() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _intro(tr('Wähle alles, was du regelmäßig machst oder machen möchtest. Die App richtet sich danach.')),
      // Nach einer Neuinstallation: Daten zurückholen statt neu einzurichten.
      if (!widget.isEditing)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(Icons.settings_backup_restore),
            label: Text(tr('Sicherung einspielen')),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BackupScreen())),
          ),
        ),
      for (final sport in TrainingSport.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SelectionCard(
            title: sport.label,
            symbol: sport.symbol,
            color: sport.color,
            isSelected: _draft.sports.contains(sport),
            onTap: () => setState(() {
              final sports = [..._draft.sports];
              if (!sports.remove(sport)) sports.add(sport);
              _draft.sports = sports;
            }),
          ),
        ),
    ],
  );

  Widget _goalStep() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _intro(tr('Das Hauptziel bestimmt Plan-Vorschlag, Ernährung und worauf Empfehlungen achten.')),
      GoalsPicker(
        goals: _goals,
        onChanged: (goals) => setState(() {
          _goalsTouched = true;
          _setGoals(goals);
        }),
      ),
    ],
  );

  Widget _prioritiesStep() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _intro(tr('Bis zu drei, das Wichtigste zuerst. Optional – ohne Auswahl gelten die Standards zu deinem Ziel.')),
      PrioritiesPicker(goals: _goals, onChanged: (goals) => setState(() => _goals = goals)),
    ],
  );

  Widget _trackerStep() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      _intro(tr('Damit die App weiß, woher Schlaf, Puls und Trainings kommen. Verbinden geht auch später.')),
      TrackerPicker(setup: _tracker, onChanged: (setup) => setState(() => _tracker = setup)),
    ],
  );

  Widget _field(TextEditingController controller, String label, {TextInputType? keyboard}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label),
    ),
  );

  static const _decimal = TextInputType.numberWithOptions(decimal: true);
  static const _digits = TextInputType.number;
  static const _time = TextInputType.datetime;

  Widget _focusStep() => ListView(
    children: [
      FormSection(
        children: [
          RadioGroup<bool>(
            groupValue: _eventEnabled,
            onChanged: (value) => setState(() => _eventEnabled = value ?? false),
            child: Column(
              children: [
                RadioListTile(value: false, title: Text(tr('Allgemein besser werden'))),
                RadioListTile(value: true, title: Text(tr('Wettkampf oder Lauf'))),
              ],
            ),
          ),
        ],
      ),
      if (_eventEnabled)
        FormSection(
          header: tr('Wettkampf'),
          children: [
            _field(_eventName, tr('Name (z. B. Stadtlauf)')),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: DropdownButtonFormField<EventKind>(
                initialValue: _eventKind,
                decoration: InputDecoration(labelText: tr('Art')),
                items: [for (final kind in EventKind.values) DropdownMenuItem(value: kind, child: Text(kind.label))],
                onChanged: (kind) => setState(() => _eventKind = kind ?? _eventKind),
              ),
            ),
            ListTile(
              title: Text(tr('Datum')),
              trailing: Text(dateFormat('d. MMM y').format(_eventDate)),
              onTap: () async {
                final now = DateTime.now();
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _eventDate.isBefore(now) ? now : _eventDate,
                  firstDate: now,
                  lastDate: DateTime(now.year + 5),
                );
                if (picked != null) setState(() => _eventDate = picked);
              },
            ),
            _field(_eventTarget, tr('Zielzeit (optional, z. B. 1:45:00)'), keyboard: _time),
          ],
        )
      else
        FormSection(
          header: tr('Ziele (alles optional)'),
          footer: _draft.weightGoal.losesWeight || _draft.weightGoal.gainsWeight
              ? tr(
                  'Das Tempo beim Gewicht begrenzt die App auf einen gesunden Bereich, auch wenn der Wunsch schneller '
                  'wäre.',
                )
              : null,
          children: [
            if (_draft.sports.contains(TrainingSport.run)) ...[
              _field(
                _runDistance,
                Units.isImperial ? tr('Strecke am Stück in Meilen (z. B. 6)') : tr('Strecke am Stück in km (z. B. 10)'),
                keyboard: _decimal,
              ),
              _field(
                _runPace,
                Units.isImperial
                    ? tr('Wunschtempo in Minuten je Meile (z. B. 9:15)')
                    : tr('Wunschtempo in min/km (z. B. 5:45)'),
                keyboard: _time,
              ),
            ],
            _field(_restingHeartRate, tr('Ruhepuls senken auf … bpm'), keyboard: _digits),
            if (_draft.weightGoal.losesWeight || _draft.weightGoal.gainsWeight) ...[
              _field(
                _targetWeight,
                Units.isImperial ? tr('Zielgewicht in Pfund') : tr('Zielgewicht in kg'),
                keyboard: _decimal,
              ),
              _field(_weeks, tr('In wie vielen Wochen? (optional)'), keyboard: _digits),
            ],
          ],
        ),
    ],
  );

  Widget _levelStep() => ListView(
    children: [
      for (final sport in _draft.sports.where((sport) => sport != TrainingSport.other))
        FormSection(
          header: sport.label,
          children: [
            RadioGroup<ExperienceLevel>(
              groupValue: _draft.level(sport),
              onChanged: (level) => setState(() {
                if (level != null) _draft.setLevel(level, sport);
              }),
              child: Column(
                children: [
                  for (final level in ExperienceLevel.values)
                    RadioListTile(value: level, title: Text(level.label), subtitle: Text(level.detail)),
                ],
              ),
            ),
          ],
        ),
      if (_draft.sports.contains(TrainingSport.run))
        FormSection(
          header: tr('Aktuell gelaufen'),
          footer: tr('Leer lassen: Dann nutzt die App die Daten deiner Uhr bzw. Gesundheitsdaten der letzten Wochen.'),
          children: [
            _field(
              _currentRunKilometers,
              Units.isImperial ? tr('Meilen pro Woche') : tr('Kilometer pro Woche'),
              keyboard: _decimal,
            ),
          ],
        ),
    ],
  );

  Widget _bodyStep() {
    final assessment = _assessment;
    return ListView(
      children: [
        FormSection(
          header: tr('Körperdaten'),
          footer: tr('Daraus berechnet die App deinen Kalorien- und Proteinbedarf. Du kannst alles später ändern.'),
          children: [
            _field(_weight, Units.isImperial ? tr('Gewicht in Pfund') : tr('Gewicht in kg'), keyboard: _decimal),
            _field(
              _height,
              Units.isImperial ? tr('Größe in Zoll (5 Fuß 7 = 67)') : tr('Größe in cm'),
              keyboard: _digits,
            ),
            _field(_age, tr('Alter'), keyboard: _digits),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: true, label: SegmentLabel(tr('Weiblich'))),
                  ButtonSegment(value: false, label: SegmentLabel(tr('Männlich'))),
                ],
                selected: {?_isFemale},
                emptySelectionAllowed: _isFemale == null,
                onSelectionChanged: (selection) => setState(() => _isFemale = selection.first),
              ),
            ),
          ],
        ),
        // Eigene Frage statt einer Auswahlliste: Die Ernährungsweise soll bewusst gewählt werden.
        FormSection(
          header: tr('Wie isst du?'),
          footer: tr(
            'Danach richten sich Rezepte, Kochplan und Essensvorschläge. Später unter Ich › Ernährung änderbar.',
          ),
          children: [
            RadioGroup<Diet>(
              groupValue: _diet,
              onChanged: (diet) => setState(() => _diet = diet ?? _diet),
              child: Column(
                children: [
                  for (final diet in Diet.values)
                    RadioListTile(key: ValueKey('ernaehrung:${diet.rawValue}'), value: diet, title: Text(diet.label)),
                ],
              ),
            ),
          ],
        ),
        FormSection(
          header: tr('Sicherheits-Check'),
          footer: tr(
            'Bei diesen Angaben ist die App vorsichtiger und setzt keine Gewichtsziele. Sie ersetzt keine ärztliche '
            'Beratung.',
          ),
          children: [
            for (final flag in HealthFlag.values)
              SwitchListTile.adaptive(
                title: Text(flag.label),
                value: _draft.health.contains(flag),
                onChanged: (on) => setState(() {
                  _draft.health = on
                      ? [..._draft.health, flag]
                      : _draft.health.where((other) => other != flag).toList();
                }),
              ),
          ],
        ),
        if (assessment != null && assessment.notes.isNotEmpty)
          FormSection(
            header: tr('Hinweise zu deinem Ziel'),
            children: [for (final note in assessment.notes) ListTile(title: Text(note))],
          ),
        InputIssuesSection(issues: _inputIssues),
      ],
    );
  }

  Widget _scheduleStep() {
    return ListView(
      children: [
        FormSection(
          header: tr('An welchen Tagen hast du Zeit?'),
          footer: tr('Die App verteilt passende Einheiten auf diese Tage. Danach kannst du alles frei ändern.'),
          children: [
            WeekdayPicker(
              selected: _availableDays,
              onChanged: (days) => setState(() {
                _availableDays = days;
                // Der Vorschlag wächst mit den Tagen, bis jemand selbst etwas ändert.
                if (!widget.isEditing && !_scheduleTouched) _suggestSchedule();
              }),
            ),
            ListTile(
              leading: Icon(AppSymbols.of('wand.and.stars')),
              title: Text(tr('Wochenplan vorschlagen')),
              enabled: _availableDays.isNotEmpty && _draft.sports.isNotEmpty,
              onTap: () => setState(_suggestSchedule),
            ),
          ],
        ),
        FormSection(
          header: tr('Was machst du an welchem Tag?'),
          children: [
            ScheduleEditor(
              schedule: _draft.schedule,
              sports: _draft.sports,
              onChanged: (schedule) => setState(() {
                _scheduleTouched = true;
                _draft.schedule = schedule;
              }),
            ),
          ],
        ),
        ScheduleHintsSection(hints: ScheduleCheck.hints(_draft.schedule, _draft)),
      ],
    );
  }

  Widget _summaryStep() {
    final assessment = _assessment;
    final model = ref.watch(appModelProvider);
    final event = _draft.event;
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return ListView(
      children: [
        FormSection(
          header: tr('Dein Profil'),
          children: [
            LabeledRow(label: tr('Sportarten'), value: _draft.sports.map((sport) => sport.shortLabel).join(', ')),
            LabeledRow(label: tr('Hauptziel'), value: _goals.primary.label),
            if (_goals.secondary.isNotEmpty)
              LabeledRow(label: tr('Nebenziele'), value: _goals.secondary.map((goal) => goal.label).join(', ')),
            if (_steps.contains(OnboardingStep.priorities))
              LabeledRow(
                label: tr('Prioritäten'),
                value: _goals.effectivePriorities.map((area) => area.label).join(', '),
              ),
            if (event != null)
              LabeledRow(label: tr('Wettkampf'), value: '${event.name} · ${GermanFormat.date(event.date)}'),
            LabeledRow(label: tr('Trainingstage'), value: tr('{0} pro Woche', [_draft.schedule.trainingDays.length])),
            LabeledRow(label: tr('Ernährung'), value: _diet.label),
          ],
        ),
        if (assessment != null && assessment.notes.isNotEmpty)
          FormSection(
            header: tr('Gut zu wissen'),
            children: [for (final note in assessment.notes) ListTile(title: Text(note))],
          ),
        InputIssuesSection(issues: _inputIssues),
        if (_tracker.usesTracker == true && _tracker.providers.isNotEmpty)
          FormSection(
            header: tr('Verbinden'),
            children: [
              for (final provider in _tracker.providers)
                if (switch (provider) {
                      DataProvider.garmin
                          when ref.watch(editionProvider).hasGarminAccess && !model.garmin.isConfigured =>
                        tr('Garmin: nach dem Start unter Ich › Training und Fitness › Garmin-Konto anmelden.'),
                      DataProvider.appleHealth => tr(
                        '{0}: Der Import wird eingeschaltet; das Gerät fragt gleich nach den Daten.',
                        [healthStoreName],
                      ),
                      DataProvider.whoop when !model.isWhoopConnected => tr(
                        'WHOOP: nach dem Start unter Ich › Training und Fitness › WHOOP verbinden. Bis dahin '
                        'kommen Schlaf, Ruhepuls und Trainings über {0}.',
                        [healthStoreName],
                      ),
                      DataProvider.polar => tr('{0}: kommt über {1} – schalte dort die Weitergabe ein.', [
                        provider.label,
                        healthStoreName,
                      ]),
                      DataProvider.fitbit => tr('Fitbit: derzeit keine Verbindung möglich.'),
                      _ => null,
                    }
                    case final text?)
                  ListTile(title: Text(text)),
            ],
          ),
        FormSection(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                tr(
                  'Die App prüft täglich deine Erholung (Uhr bzw. Gesundheitsdaten) gegen deinen Wochenplan und schlägt vor, Einheiten zu '
                  'verschieben oder lockerer zu machen. Ruhetage und Ziele kannst du jederzeit in den Einstellungen '
                  'ändern.',
                ),
                style: muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _bottomBar() {
    final steps = _steps;
    final number = steps.indexOf(_step) + 1;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: tr('Schritt {0} von {1}', [number, steps.length]),
              child: SizedBox(
                width: double.infinity,
                child: LiquidProgressBar(value: number / steps.length),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: _canContinue ? () => _step == OnboardingStep.summary ? _finish() : _go(1) : null,
                child: Text(_step == OnboardingStep.summary ? tr('Los geht’s') : tr('Weiter')),
              ),
            ),
            if (_step == OnboardingStep.priorities || _step == OnboardingStep.tracker)
              TextButton(
                onPressed: () {
                  setState(() {
                    if (_step == OnboardingStep.priorities) {
                      _goals = _goals.copyWith(priorities: const []);
                    } else {
                      _tracker = const TrackerSetup();
                    }
                  });
                  _go(1);
                },
                child: Text(tr('Überspringen')),
              ),
          ],
        ),
      ),
    );
  }
}
