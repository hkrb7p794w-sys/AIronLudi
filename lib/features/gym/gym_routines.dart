part of 'gym_library.dart';

/// Routine bearbeiten: Übungen, Reihenfolge, Sätze, Wiederholungs- bzw. Sekundenbereich, Pause, Supersatz und
/// Startgewicht. Gibt die geänderte Kopie zurück.
class RoutineEditor extends ConsumerStatefulWidget {
  const RoutineEditor({super.key, required this.routine});

  final Routine routine;

  @override
  ConsumerState<RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends ConsumerState<RoutineEditor> {
  late final Routine _routine = widget.routine.copy();
  late final _name = TextEditingController(text: _routine.name);
  bool _reordering = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Widget _stepper(
    String label,
    int value, {
    required int min,
    required int max,
    int step = 1,
    required ValueChanged<int> onChanged,
  }) => ListTile(
    title: Text(label),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tr('{0} verringern', [label]),
          icon: const Icon(Icons.remove),
          onPressed: value - step >= min ? () => setState(() => onChanged(value - step)) : null,
        ),
        IconButton(
          tooltip: tr('{0} erhöhen', [label]),
          icon: const Icon(Icons.add),
          onPressed: value + step <= max ? () => setState(() => onChanged(value + step)) : null,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final custom = ref.watch(coachSettingsProvider).gym.customExercises;
    final items = _routine.items;
    final canSave = _name.text.trim().isNotEmpty && items.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Trainingsplan')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
        actions: [
          TextButton(
            onPressed: canSave ? () => Navigator.of(context).pop(_routine..name = _name.text.trim()) : null,
            child: CompactText(tr('Sichern')),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: TextButton.icon(
            onPressed: items.length < 2 && !_reordering ? null : () => setState(() => _reordering = !_reordering),
            icon: const Icon(Icons.swap_vert),
            label: Text(_reordering ? tr('Fertig sortiert') : tr('Reihenfolge ändern')),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        // Die Zahlentastatur unter iOS hat keine Eingabetaste: Wischen schließt sie.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          FormSection(
            footer: tr(
              'Eigener Plan: Übungen, Reihenfolge, Sätze, Ziel-Wiederholungen, Pausen und Startgewicht frei wählbar. '
              'Im Supersatz wechseln sich die Übungen ab, die Pause kommt nach der Runde.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Name')),
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          if (_reordering)
            FormSection(
              header: tr('Reihenfolge'),
              footer: tr('Ziehen zum Verschieben, zur Seite wischen zum Entfernen.'),
              children: [
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  onReorderItem: (from, to) => setState(() => items.insert(to, items.removeAt(from))),
                  children: [
                    for (final item in items)
                      Dismissible(
                        key: ValueKey(item.id),
                        direction: DismissDirection.endToStart,
                        background: Container(color: AppColors.of(context).alert),
                        onDismissed: (_) => setState(() => items.removeWhere((other) => other.id == item.id)),
                        child: ListTile(title: Text(tr(item.name)), trailing: Text(tr('{0} Sätze', [item.sets]))),
                      ),
                  ],
                ),
              ],
            )
          else
            for (final (index, item) in items.indexed) _itemSection(index, item, custom),
          FormSection(
            footer: tr(
              'In der Auswahl tippst du alle Übungen an, die dazukommen sollen. Ein hier eingetragenes Startgewicht '
              'gilt beim nächsten Training der Übung, auch wenn es schon einen Verlauf gibt; danach schlägt die '
              'Progression das Gewicht vor. Eigene Übungen legst du in der Übungsauswahl an.',
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(tr('Übungen hinzufügen')),
                onTap: () async {
                  FocusScope.of(context).unfocus();
                  final picked = await ExercisePickerScreen.pickMany(context);
                  if (picked.isNotEmpty) setState(() => items.addAll(picked.map(RoutineItem.fromExercise)));
                },
              ),
            ],
          ),
          if (items.isNotEmpty && !ref.watch(appAccessProvider).hasMuscleMap)
            FormSection(
              children: [PlusNotice(feature: PlusFeature.muscleMap, title: tr('Welche Muskeln der Plan trifft'))],
            )
          else if (items.isNotEmpty)
            MuscleHeatmapSection(
              title: tr('Beanspruchung je Einheit'),
              values: MuscleLoad.routine(_routine, custom: custom),
              footer: tr(
                'Geplante Arbeitssätze je Muskel: Hauptmuskel 1, mitarbeitende Muskeln 0,5. So siehst du, was der '
                'Plan auslässt oder doppelt trifft.',
              ),
            ),
        ],
      ),
    );
  }

  /// Einstellungen je Übung (Sätze, Bereich, Pause, Supersatz, Startgewicht).
  Widget _itemSection(int index, RoutineItem item, List<ExerciseInfo> custom) {
    final items = _routine.items;
    final isTime = ExerciseLibrary.info(item.exerciseID, custom: custom)?.tracking == ExerciseTracking.time;
    final unit = isTime ? 's' : tr('Wdh.');
    return FormSection(
      header: '${index + 1}. ${tr(item.name)}',
      children: [
        _stepper(tr('{0} Sätze', [item.sets]), item.sets, min: 1, max: 10, onChanged: (value) => item.sets = value),
        _stepper(
          tr('ab {0} {1}', [item.lowerReps, unit]),
          item.lowerReps,
          min: 1,
          max: item.upperReps < 1 ? 1 : item.upperReps,
          step: isTime ? 5 : 1,
          onChanged: (value) => item.lowerReps = value,
        ),
        _stepper(
          tr('bis {0} {1}', [item.upperReps, unit]),
          item.upperReps,
          min: item.lowerReps,
          max: isTime ? 600 : 100,
          step: isTime ? 5 : 1,
          onChanged: (value) => item.upperReps = value,
        ),
        _stepper(
          tr('Pause {0} s', [item.restSeconds]),
          item.restSeconds,
          min: 30,
          max: 300,
          step: 15,
          onChanged: (value) => item.restSeconds = value,
        ),
        if (index < items.length - 1)
          SwitchListTile.adaptive(
            title: Text(tr('Supersatz mit {0}', [tr(items[index + 1].name)])),
            value: item.supersetWithNext,
            onChanged: (value) => setState(() => item.supersetWithNext = value),
          ),
        if (!isTime)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextFormField(
              key: ValueKey('weight-${item.id}'),
              initialValue: item.weightKg == null ? '' : GermanFormat.plain(Units.fromKilograms(item.weightKg!)),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration: InputDecoration(
                labelText: tr('Startgewicht'),
                hintText: tr('aus Verlauf'),
                suffixText: Units.weightUnit,
              ),
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              onChanged: (text) {
                // Eingetragen gilt es beim nächsten Training auch mit Verlauf (`RoutineItem.pendingStartWeight`).
                final weight = parseNumber(text);
                item
                  ..weightKg = weight == null ? null : Units.toKilograms(weight)
                  ..weightSetAt = weight == null ? null : DateTime.now();
              },
            ),
          ),
        Row(
          children: [
            IconButton(
              tooltip: tr('Nach oben'),
              icon: const Icon(Icons.arrow_upward),
              onPressed: index == 0 ? null : () => setState(() => items.insert(index - 1, items.removeAt(index))),
            ),
            IconButton(
              tooltip: tr('Nach unten'),
              icon: const Icon(Icons.arrow_downward),
              onPressed: index == items.length - 1
                  ? null
                  : () => setState(() => items.insert(index + 1, items.removeAt(index))),
            ),
            const Spacer(),
            TextButton(
              onPressed: () => setState(() => items.removeWhere((other) => other.id == item.id)),
              child: Text(tr('Entfernen'), style: TextStyle(color: AppColors.of(context).alert)),
            ),
          ],
        ),
      ],
    );
  }
}

/// Aus einer Einheit einen Trainingsplan machen: Der Editor öffnet sich vorbelegt, gespeichert wird erst mit
/// „Sichern“. Gibt den Namen des neuen Plans zurück, `null` bei „Abbrechen“.
Future<String?> saveAsRoutine(BuildContext context, WidgetRef ref, GymSession session) async {
  final settings = ref.read(coachSettingsProvider);
  final allowed = ref.read(appAccessProvider).canAddRoutines(settings.gym.routines.length);
  if (!await requirePlus(context, PlusFeature.routines, allowed: allowed) || !context.mounted) return null;
  final routine = await Navigator.of(context).push<Routine>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => RoutineEditor(routine: Routine.fromSession(session, custom: settings.gym.customExercises)),
    ),
  );
  if (routine == null) return null;
  changeGym(settings, (gym) => gym.routines.add(routine));
  return routine.name;
}

/// KI-Trainingsplan: erst ein kurzer Fragebogen, dann ein Vorschlag aus Profil, Ausstattung und Verlauf. Die Regeln
/// prüfen den Vorschlag (bekannte Übungen, eigene Ausstattung, Grenzen für Sätze und Pausen, Wochenvolumen).
class GymPlanScreen extends ConsumerStatefulWidget {
  const GymPlanScreen({super.key, required this.gym});

  final GymController gym;

  @override
  ConsumerState<GymPlanScreen> createState() => _GymPlanScreenState();
}

class _GymPlanScreenState extends ConsumerState<GymPlanScreen> {
  final _request = PlanRequest();
  final _limitations = TextEditingController();
  PlanResult? _result;
  String _source = '';
  bool _loading = false;
  bool _replaceExisting = false;

  @override
  void initState() {
    super.initState();
    // Nur beim ersten Öffnen vorbelegen, sonst würden eigene Eingaben überschrieben.
    final settings = ref.read(coachSettingsProvider);
    final days = settings.profile.schedule.count(TrainingSport.strength);
    _request
      ..daysPerWeek = days < 2 ? 2 : days
      ..experience = settings.profile.level(TrainingSport.strength)
      ..equipment = {...settings.gym.equipment};
  }

  @override
  void dispose() {
    _limitations.dispose();
    super.dispose();
  }

  Set<Equipment> get _usable => _request.equipment ?? ref.read(coachSettingsProvider).gym.equipment;

  /// Genau das, was an die KI geht.
  String get _summary {
    final settings = ref.read(coachSettingsProvider);
    final focus = _request.focus.isEmpty
        ? tr('ohne Schwerpunkt')
        : _request.focus.map((group) => group.label).join(', ');
    final equipment = Equipment.values.where(_usable.contains).map((item) => item.label).join(', ');
    final experience = (_request.experience ?? settings.profile.level(TrainingSport.strength)).label;
    return tr(
      '{0}, {1} Tage pro Woche, {2} Minuten. '
      'Schwerpunkt: {3}. Erfahrung: {4}. Ausstattung: {5}.'
      '{6}',
      [
        _request.goal.label,
        _request.daysPerWeek,
        _request.minutesPerSession,
        focus,
        experience,
        equipment,
        _request.limitations.isEmpty ? '' : tr(' Einschränkungen: {0}.', [_request.limitations]),
      ],
    );
  }

  /// Regel-Vorschlag mit den letzten Gewichten als Startwert.
  PlanResult _fallback(Map<String, double> lastWeights) {
    final routines = RoutineTemplates.suggest(profile: ref.read(coachSettingsProvider).profile, equipment: _usable);
    for (final routine in routines) {
      for (final item in routine.items) {
        item.weightKg = lastWeights[item.exerciseID];
      }
    }
    return PlanResult(
      routines: routines,
      notes: [tr('Jeder große Muskel kommt mindestens zweimal pro Woche dran.')],
      corrections: const [],
    );
  }

  /// Tage, an denen die KI schon einen brauchbaren Plan geliefert hat.
  List<CalendarDay> get _created => [
    for (final text in ref.read(settingsStoreProvider).json(SettingsKeys.gymPlansCreated) as List<Object?>? ?? const [])
      if (text is String) ?CalendarDay.tryParse(text),
  ];

  void _rememberPlan() {
    if (ref.read(editionProvider) == AppEdition.private) return;
    unawaited(
      ref.read(settingsStoreProvider).setJson(SettingsKeys.gymPlansCreated, [
        for (final day in [..._created, CalendarDay.today()]) '$day',
      ]),
    );
  }

  /// KI-Pläne kosten Geld: kostenlos einer, im Abo zwei im Monat.
  Future<bool> _mayAskAI() async {
    final access = ref.read(appAccessProvider);
    final allowed = access.canCreateGymPlan(_created, today: CalendarDay.today());
    if (allowed || !access.hasEverything) return requirePlus(context, PlusFeature.gymPlan, allowed: allowed);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr('Diesen Monat hast du schon {0} KI-Pläne erstellt. Am Monatsersten geht es weiter.', [
            AppAccess.plusGymPlansPerMonth,
          ]),
        ),
      ),
    );
    return false;
  }

  Future<void> _generate() async {
    final settings = ref.read(coachSettingsProvider);
    final ai = ref.read(aiClientProvider);
    final lastWeights = {
      for (final MapEntry(:key, :value) in GymCoach.lastSets(widget.gym.sessions).entries) key: value.weightKg,
    };
    if (!ai.isConfigured) {
      setState(() {
        _result = _fallback(lastWeights);
        _source = tr('Regeln (ohne KI)');
      });
      return;
    }
    if (!await _mayAskAI() || !mounted) return;
    setState(() => _loading = true);
    try {
      final response = await ai.run(
        'gym_plan',
        input: GymCoach.planInput(
          request: _request,
          profile: settings.profile,
          equipment: settings.gym.equipment,
          routines: settings.gym.routines,
          sessions: widget.gym.sessions,
          custom: settings.gym.customExercises,
          today: CalendarDay.today(),
          notes: settings.gym.notes,
        ),
      );
      final checked = GymCoach.validatePlan(
        response.output,
        request: _request,
        equipment: _usable,
        custom: settings.gym.customExercises,
        lastWeights: lastWeights,
      );
      if (!mounted) return;
      setState(() {
        if (checked.routines.isEmpty) {
          _result = _fallback(lastWeights);
          _source = tr('Regeln (KI-Vorschlag unbrauchbar)');
        } else {
          _result = checked;
          _rememberPlan();
          _source = tr('KI · {0}, geprüft von den Regeln', [response.model]);
        }
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _result = _fallback(lastWeights);
        _source = tr('Regeln (KI nicht erreichbar)');
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _adopt(PlanResult result) {
    changeGym(ref.read(coachSettingsProvider), (gym) {
      if (_replaceExisting) {
        gym.routines = [...result.routines];
      } else {
        final existing = {for (final routine in gym.routines) routine.name};
        gym.routines.addAll([
          for (final routine in result.routines)
            routine..name = existing.contains(routine.name) ? tr('{0} (KI)', [routine.name]) : routine.name,
        ]);
      }
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        title: Text(result == null ? tr('KI-Trainingsplan') : tr('Vorschlag')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: result == null ? _questions() : _preview(result),
      ),
    );
  }

  List<Widget> _questions() {
    final settings = ref.watch(coachSettingsProvider);
    final ai = ref.watch(aiClientProvider);
    final issues = GymCoach.planIssues(_request, equipment: settings.gym.equipment);
    Widget stepper(String label, int value, int min, int max, int step, ValueChanged<int> onChanged) => ListTile(
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: tr('{0} verringern', [label]),
            icon: const Icon(Icons.remove),
            onPressed: value - step >= min ? () => setState(() => onChanged(value - step)) : null,
          ),
          IconButton(
            tooltip: tr('{0} erhöhen', [label]),
            icon: const Icon(Icons.add),
            onPressed: value + step <= max ? () => setState(() => onChanged(value + step)) : null,
          ),
        ],
      ),
    );
    return [
      FormSection(
        header: tr('Ziel'),
        children: [
          // Volle Breite: die Ziele sind für eine Auswahl rechts neben dem Titel zu lang.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: DropdownButtonFormField<PlanGoal>(
              initialValue: _request.goal,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Ziel')),
              items: [for (final goal in PlanGoal.values) DropdownMenuItem(value: goal, child: Text(goal.label))],
              onChanged: (goal) => setState(() => _request.goal = goal ?? _request.goal),
            ),
          ),
          stepper(tr('{0} Tage pro Woche', [_request.daysPerWeek]), _request.daysPerWeek, 1, 6, 1, (value) {
            _request.daysPerWeek = value;
          }),
          stepper(tr('{0} Minuten je Einheit', [_request.minutesPerSession]), _request.minutesPerSession, 30, 120, 15, (
            value,
          ) {
            _request.minutesPerSession = value;
          }),
        ],
      ),
      FormSection(
        header: tr('Schwerpunkt (optional)'),
        children: [
          for (final group in [...GymCoach.majorGroups, MuscleGroup.biceps, MuscleGroup.triceps, MuscleGroup.core])
            SwitchListTile.adaptive(
              title: Text(group.label),
              value: _request.focus.contains(group),
              onChanged: (on) => setState(() => on ? _request.focus.add(group) : _request.focus.remove(group)),
            ),
        ],
      ),
      FormSection(
        header: tr('Beschwerden oder Einschränkungen'),
        footer: tr('Übungen, die das belasten, lässt die KI weg. Bei Schmerzen bitte ärztlich abklären.'),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _limitations,
              maxLines: null,
              decoration: InputDecoration(hintText: tr('z. B. Schulter links, Knie')),
              onChanged: (text) => setState(() => _request.limitations = text),
            ),
          ),
        ],
      ),
      FormSection(
        footer: tr(
          'Außerdem fließen deine letzten Gewichte, die Beobachtungen aus dem Verlauf und deine anderen Sportarten ein.',
        ),
        children: [
          SwitchListTile.adaptive(
            title: Text(tr('Übungen aus meinen Trainingsplänen bevorzugen')),
            value: _request.keepFavorites,
            onChanged: (value) => setState(() => _request.keepFavorites = value),
          ),
        ],
      ),
      FormSection(
        header: tr('Erfahrung'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: DropdownButtonFormField<ExperienceLevel>(
              initialValue: _request.experience ?? settings.profile.level(TrainingSport.strength),
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Erfahrung im Krafttraining')),
              items: [
                for (final level in ExperienceLevel.values) DropdownMenuItem(value: level, child: Text(level.label)),
              ],
              onChanged: (level) => setState(() => _request.experience = level),
            ),
          ),
        ],
      ),
      FormSection(
        header: tr('Ausstattung für diesen Plan'),
        footer: tr('Gilt nur für diesen Plan. Deine Standard-Ausstattung bleibt in den Einstellungen unverändert.'),
        children: [
          for (final item in Equipment.values)
            SwitchListTile.adaptive(
              title: Text(item.label),
              value: _usable.contains(item),
              onChanged: (on) => setState(() {
                final value = {..._usable};
                on ? value.add(item) : value.remove(item);
                _request.equipment = value;
              }),
            ),
        ],
      ),
      FormSection(
        header: tr('Zusammenfassung'),
        children: [
          ListTile(title: Text(_summary, style: AppText.footnote(context))),
          for (final text in issues.blocking)
            ListTile(
              leading: Icon(Icons.warning_amber, color: AppColors.of(context).alert),
              title: Text(text, style: TextStyle(color: AppColors.of(context).alert)),
            ),
          for (final text in issues.hints)
            ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text(text)),
        ],
      ),
      FormSection(
        footer: ai.isConfigured ? null : tr('Ohne KI-Worker gibt es den Regel-Vorschlag passend zu deinen Krafttagen.'),
        children: [
          ListTile(
            leading: _loading
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome),
            title: Text(_loading ? tr('Plan wird erstellt …') : tr('Plan erstellen')),
            enabled: !_loading && issues.blocking.isEmpty,
            onTap: _generate,
          ),
        ],
      ),
    ];
  }

  List<Widget> _preview(PlanResult result) {
    final custom = ref.read(coachSettingsProvider).gym.customExercises;
    String itemText(RoutineItem item) {
      final isTime = ExerciseLibrary.info(item.exerciseID, custom: custom)?.tracking == ExerciseTracking.time;
      final weight = item.weightKg == null ? '' : tr(' · Start {0} kg', [GermanFormat.number(item.weightKg!)]);
      return tr('{0} × {1}–{2} {3} · Pause {4} s{5}', [
        item.sets,
        item.lowerReps,
        item.upperReps,
        isTime ? 's' : tr('Wdh.'),
        item.restSeconds,
        weight,
      ]);
    }

    return [
      for (final routine in result.routines)
        FormSection(
          header: tr(routine.name),
          children: [
            for (final item in routine.items)
              ListTile(
                title: Text(tr(item.name), style: AppText.callout(context).copyWith(fontWeight: FontWeight.bold)),
                subtitle: Text(itemText(item)),
              ),
          ],
        ),
      if (result.notes.isNotEmpty)
        FormSection(
          header: tr('Hinweise'),
          children: [for (final note in result.notes) ListTile(title: Text(note))],
        ),
      if (result.corrections.isNotEmpty)
        FormSection(
          header: tr('Von den Regeln korrigiert'),
          children: [
            for (final correction in result.corrections)
              ListTile(dense: true, title: Text(correction, style: AppText.caption(context))),
          ],
        ),
      FormSection(
        footer: tr('Quelle: {0}. Ohne „Ersetzen“ kommen die Pläne zu deinen bestehenden hinzu.', [_source]),
        children: [
          SwitchListTile.adaptive(
            title: Text(tr('Bisherige Trainingspläne ersetzen')),
            value: _replaceExisting,
            onChanged: (value) => setState(() => _replaceExisting = value),
          ),
          ListTile(
            leading: const Icon(Icons.check_circle),
            title: Text(tr('Plan übernehmen'), style: TextStyle(fontWeight: FontWeight.w600)),
            onTap: () => _adopt(result),
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: Text(tr('Neu erstellen')),
            onTap: () => setState(() => _result = null),
          ),
        ],
      ),
    ];
  }
}
