part of 'coach_exchange.dart';

/// Manueller KI-Coach, Teil 2: die Antwort der KI einfügen, von den Regeln prüfen lassen und übernehmen (Port von
/// `CoachImportView`).
class CoachImportScreen extends ConsumerStatefulWidget {
  const CoachImportScreen({super.key, this.pasteOnOpen = false, this.sentText, this.initialText});

  /// Beim Öffnen die Zwischenablage einfügen und prüfen („Antwort übernehmen“ nach „In Claude öffnen“).
  final bool pasteOnOpen;

  /// Was an die KI-App ging: Steht das noch in der Zwischenablage, fehlt die Antwort ([ExternalChat.answer]).
  final String? sentText;

  /// Antwort aus einer geteilten Datei („Teilen › AIronLudi“, z. B. Trainingsplan aus Claude): gleich prüfen.
  final String? initialText;

  @override
  ConsumerState<CoachImportScreen> createState() => _CoachImportScreenState();
}

class _CoachImportScreenState extends ConsumerState<CoachImportScreen> {
  final _text = TextEditingController();
  ImportPreview? _preview;
  ImportSelection _selection = ImportSelection();
  String? _error;
  bool _applied = false;

  final _scroll = ScrollController();

  /// Was beim letzten Übernehmen dabei war (für die Wege dorthin).
  ({bool routines, bool schedule, bool notes, bool insights, bool season, bool bikeWorkouts, bool races})?
  _appliedParts;

  /// Ergebnis der Übertragung an Uhr und Zwift nach übernommenen Saisonplan-Änderungen.
  String? _transferMessage;

  /// Schon erledigte Einheiten der laufenden Woche (Saisonplan): Änderungen daran lehnt die Prüfung ab.
  Set<String> _seasonDone = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadSeasonDone());
    if (widget.initialText case final text? when text.trim().isNotEmpty) {
      _text.text = text;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _check();
      });
    } else if (widget.pasteOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_pasteAnswer());
      });
    }
    _text.addListener(() {
      if (_preview != null || _error != null || _applied) {
        setState(() {
          _preview = null;
          _error = null;
          _applied = false;
        });
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _text.dispose();
    super.dispose();
  }

  CalendarDay get _thisMonday => PlanAdjustments.monday(CalendarDay.today());
  CalendarDay get _nextMonday => _thisMonday.adding(7);

  /// Plan, mit dem der Vorschlag verglichen wird (dauerhaft bzw. nächste Woche).
  WeekSchedule get _currentSchedule {
    final settings = ref.read(coachSettingsProvider);
    return switch (_selection.scheduleScope) {
      ScheduleScope.permanent => settings.profile.schedule,
      ScheduleScope.nextWeek => settings.schedule(_nextMonday),
    };
  }

  static String _slots(List<SessionSlot> slots) =>
      slots.isEmpty ? tr('frei') : slots.map((slot) => slot.title).join(', ');

  static String _itemText(RoutineItem item) {
    final weight = item.weightKg == null ? '' : tr(', {0} kg', [GermanFormat.number(item.weightKg!)]);
    return tr('{0}: {1} × {2}–{3}, Pause {4} s{5}', [
      item.name,
      item.sets,
      item.lowerReps,
      item.upperReps,
      item.restSeconds,
      weight,
    ]);
  }

  /// Antwort als Datei (z. B. aus Claude heruntergeladen oder über „Teilen“ gesichert): Text übernehmen und prüfen.
  Future<void> _loadFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['md', 'txt', 'json', 'markdown'],
    );
    final path = files.isEmpty ? null : files.first.path;
    if (path == null || !mounted) return;
    final Uint8List bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      if (mounted) setState(() => _error = tr('Die Datei ließ sich nicht lesen. Wähle sie noch einmal aus.'));
      return;
    }
    if (!mounted) return;
    _text.text = utf8.decode(bytes, allowMalformed: true);
    _check();
  }

  /// Antwort aus der Zwischenablage übernehmen und gleich prüfen; steht dort nichts Neues, sagen, was fehlt.
  Future<void> _pasteAnswer() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text;
    final answer = ExternalChat.answer(text, sent: widget.sentText);
    if (ExternalChat.hint(answer) case final hint?) {
      setState(() => _error = hint);
      return;
    }
    _text.text = text!;
    _check();
  }

  Future<void> _loadSeasonDone() async {
    final schedule = ref.read(seasonScheduleProvider);
    if (schedule == null || ref.read(coachSettingsProvider).profile.mode != ProfileMode.season) return;
    final log = await ref.read(appModelProvider).trainingLog();
    if (!mounted) return;
    _seasonDone = SeasonExchange.doneThisWeek(
      schedule,
      config: ref.read(coachSettingsProvider).season,
      today: CalendarDay.today(),
      activities: log.activities,
      gymDays: log.gymDays,
    );
    // Schon geprüft, bevor die Aktivitäten da waren: erneut prüfen, wenn es Erledigtes betrifft.
    if (_preview?.seasonChanges.any((proposal) => _seasonDone.contains(proposal.id)) ?? false) _check();
  }

  void _check() {
    final settings = ref.read(coachSettingsProvider);
    try {
      final checked = CoachImport.preview(
        _text.text,
        profile: settings.profile,
        equipment: settings.gym.equipment,
        custom: settings.gym.customExercises,
        season: seasonExchange(ref, done: _seasonDone),
        now: DateTime.now(),
      );
      setState(() {
        _selection = ImportSelection.defaults(
          checked,
          existing: settings.gym.routines,
          existingInsights: settings.insights,
          currentSchedule: checked.scheduleScope == ScheduleScope.nextWeek
              ? settings.schedule(_nextMonday)
              : settings.profile.schedule,
        );
        _preview = checked;
        _applied = false;
        _error = null;
      });
    } on Object catch (error) {
      setState(() {
        _preview = null;
        _error = userErrorText(error, tr('Der Import hat nicht geklappt. Bitte versuche es noch einmal.'));
      });
    }
  }

  void _apply(ImportPreview preview) {
    final settings = ref.read(coachSettingsProvider);
    _appliedParts = (
      routines:
          _selection.replaceAllRoutines ||
          preview.routines.any((routine) => _selection.choice(routine) != RoutineChoice.skip),
      schedule:
          CoachImport.schedule(preview, selection: _selection, current: _currentSchedule) != null ||
          (_selection.currentWeek && preview.currentWeek.isNotEmpty),
      notes: _selection.notes.isNotEmpty,
      insights:
          preview.insights.any((insight) => _selection.insights.contains(insight.id)) ||
          preview.dismiss.any(_selection.dismiss.contains),
      season: preview.seasonChanges.any((proposal) => _selection.seasonChanges.contains(proposal.id)),
      bikeWorkouts: preview.bikeWorkouts.any((workout) => _selection.bikeWorkouts.contains(workout.id)),
      races: preview.races.any((race) => _selection.races.contains(race.id)),
    );
    if (_appliedParts?.races ?? false) {
      settings.profile = settings.profile.copy()
        ..races = CoachImport.races(preview, selection: _selection, existing: settings.profile.races);
    }
    if (preview.routines.isNotEmpty) {
      final gym = settings.gym;
      gym.routines = CoachImport.routines(preview, selection: _selection, existing: gym.routines);
      settings.gym = gym;
    }
    if (CoachImport.schedule(preview, selection: _selection, current: _currentSchedule) case final schedule?) {
      switch (_selection.scheduleScope) {
        case ScheduleScope.permanent:
          settings.profile = settings.profile..schedule = schedule;
        case ScheduleScope.nextWeek:
          settings.planAdjustments = settings.planAdjustments
            ..setWeekPlan(schedule, base: settings.profile.schedule, inWeekOf: _nextMonday);
      }
    }
    // Diese Woche: auf dem (eben übernommenen) Plan dieser Woche aufsetzen, nur die genannten Tage ändern.
    if (CoachImport.currentWeekSchedule(preview, selection: _selection, base: settings.schedule(_thisMonday))
        case final week?) {
      settings.planAdjustments = settings.planAdjustments
        ..setWeekPlan(week, base: settings.profile.schedule, inWeekOf: _thisMonday);
    }
    final notes = CoachImport.notes(preview, selection: _selection);
    if (notes.isNotEmpty) settings.importedNotes = ImportedNotes(day: CalendarDay.today(), texts: notes);
    if (preview.insights.isNotEmpty || preview.dismiss.isNotEmpty) {
      final updated = CoachImport.applyInsights(
        preview,
        selection: _selection,
        existing: settings.insights,
        now: DateTime.now(),
      );
      if (!listEquals(updated, settings.insights)) settings.insights = updated;
    }
    if (_appliedParts?.season ?? false) {
      settings.seasonPlan = SeasonPlanImport.apply(
        settings.seasonPlan,
        preview.seasonChanges,
        selected: _selection.seasonChanges,
      );
      unawaited(_transfer());
    }
    if (_appliedParts?.bikeWorkouts ?? false) unawaited(_saveBikeWorkouts(preview));
    setState(() {
      _applied = true;
      _transferMessage = null;
    });
    // Nach oben zu „Übernommen“ mit den Wegen zum Plan.
    if (_scroll.hasClients) {
      unawaited(_scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut));
    }
  }

  /// Rad-Workouts unter „Eigene Workouts“ in AIronQuads speichern (gleicher Titel ersetzt das frühere).
  Future<void> _saveBikeWorkouts(ImportPreview preview) async {
    final controller = ref.read(customWorkoutsProvider.notifier);
    final existing = ref.read(customWorkoutsProvider);
    final updated = CoachImport.applyBikeWorkouts(preview, selection: _selection, existing: existing);
    for (final workout in updated) {
      if (!existing.contains(workout)) await controller.save(workout);
    }
  }

  /// Geänderte Rad- und Schwimmeinheiten gleich an Zwift und die Uhr übertragen.
  Future<void> _transfer() async {
    final model = ref.read(appModelProvider)..seasonSchedule = ref.read(seasonScheduleProvider);
    final message = await model.transferSeasonPlan();
    if (mounted && message != null) setState(() => _transferMessage = message);
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final canApply = preview != null && !_applied && CoachImport.hasChanges(preview, selection: _selection);
    return Scaffold(
      appBar: AppBar(title: Text(tr('KI-Antwort importieren'))),
      // Übernehmen bleibt sichtbar, auch wenn die Vorschau lang ist – sonst bleibt es leicht beim „Prüfen“.
      bottomNavigationBar: preview == null || _applied
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FilledButton.icon(
                  onPressed: canApply ? () => _apply(preview) : null,
                  icon: const Icon(Icons.download),
                  label: Text(canApply ? tr('Auswahl übernehmen') : tr('Nichts ausgewählt')),
                ),
              ),
            ),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_applied) ..._appliedSections(),
          FormSection(
            header: tr('Antwort der KI'),
            footer: tr(
              'Die ganze Antwort einfügen oder als Datei laden (z. B. aus Claude heruntergeladen). Die App findet den '
              'Plan auch, wenn die KI vom Format abweicht – was sie übernimmt, siehst du vor dem Übernehmen.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _text,
                  minLines: 6,
                  maxLines: 14,
                  style: AppText.footnote(context).copyWith(fontFamily: 'monospace'),
                  decoration: appFieldDecoration(context, hintText: tr('Antwort einfügen')),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.content_paste),
                title: Text(tr('Aus Zwischenablage einfügen')),
                onTap: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  _text.text = data?.text ?? '';
                },
              ),
              ListTile(
                leading: const Icon(Icons.file_open_outlined),
                title: Text(tr('Aus Datei laden')),
                subtitle: Text(tr('.md, .txt oder .json')),
                onTap: () => unawaited(_loadFile()),
              ),
              ListTile(
                enabled: _text.text.trim().isNotEmpty,
                leading: const Icon(Icons.verified_user_outlined),
                title: Text(tr('Prüfen')),
                onTap: _check,
              ),
              if (_error case final error?)
                ListTile(
                  title: Text(error, style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert)),
                ),
            ],
          ),
          if (preview != null) ..._previewSections(preview),
        ],
      ),
    );
  }

  /// Nach dem Übernehmen: was übernommen wurde und wo es zu finden ist.
  List<Widget> _appliedSections() {
    final parts = _appliedParts;
    void open(Widget screen) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)));
    return [
      FormSection(
        header: tr('Übernommen'),
        children: [
          ListTile(
            leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
            title: Text(
              tr('Übernommen'),
              style: TextStyle(color: AppColors.of(context).good, fontWeight: FontWeight.w600),
            ),
          ),
          if (parts?.routines ?? false)
            ListTile(
              leading: const Icon(Icons.fitness_center),
              title: Text(tr('Trainingspläne ansehen')),
              subtitle: Text(tr('Training › Gym')),
              trailing: const DisclosureChevron(),
              onTap: () => open(const GymScreen()),
            ),
          if (parts?.schedule ?? false)
            ListTile(
              leading: const Icon(Icons.calendar_month),
              title: Text(
                _preview?.schedule == null
                    ? tr('Plan dieser Woche ansehen')
                    : _selection.scheduleScope == ScheduleScope.nextWeek
                    ? tr('Plan der nächsten Woche ansehen')
                    : tr('Wochenplan ansehen'),
              ),
              subtitle: Text(tr('Training › Woche')),
              trailing: const DisclosureChevron(),
              onTap: () => open(const MyWeekScreen()),
            ),
          if (parts?.notes ?? false)
            ListTile(
              leading: Icon(Icons.sticky_note_2_outlined),
              title: Text(tr('Hinweise')),
              subtitle: Text(tr('Heute › „Diese Woche, Ziele und Verlauf“')),
            ),
          if (parts?.insights ?? false)
            ListTile(
              leading: Icon(Icons.auto_awesome),
              title: Text(tr('Empfehlungen')),
              subtitle: Text(tr('Heute › KI-Empfehlungen')),
            ),
          if (parts?.season ?? false)
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: Text(tr('Saisonplan ansehen')),
              subtitle: Text(_transferMessage ?? tr('Training › Woche')),
            ),
          if (parts?.races ?? false)
            ListTile(
              leading: const Icon(Icons.emoji_events_outlined),
              title: Text(tr('Wettkämpfe ansehen')),
              subtitle: Text(tr('Ich › Wettkämpfe')),
              trailing: const DisclosureChevron(),
              onTap: () => open(const RacesScreen()),
            ),
          if (parts?.bikeWorkouts ?? false)
            ListTile(
              leading: const Icon(Icons.directions_bike),
              title: Text(tr('Rad-Workouts ansehen')),
              subtitle: Text(tr('Training › AIronQuads › Eigene Workouts')),
              trailing: const DisclosureChevron(),
              onTap: () => open(const CustomWorkoutsScreen()),
            ),
        ],
      ),
    ];
  }

  List<Widget> _previewSections(ImportPreview preview) {
    final settings = ref.watch(coachSettingsProvider);
    final schedule = preview.schedule;
    final current = _currentSchedule;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return [
      if (preview.routines.isNotEmpty)
        FormSection(
          header: tr('Trainingspläne'),
          footer: _selection.replaceAllRoutines
              ? tr('Achtung: Deine bisherigen Trainingspläne werden gelöscht; übrig bleiben nur die übernommenen.')
              : tr(
                  'Für jeden Trainingsplan einzeln: bestehende gleichnamige ersetzen, zusätzlich anlegen oder weglassen.',
                ),
          children: [
            SwitchListTile.adaptive(
              title: Text(tr('Alle bisherigen Trainingspläne löschen')),
              value: _selection.replaceAllRoutines,
              onChanged: (on) => setState(() => _selection.replaceAllRoutines = on),
            ),
            for (final routine in preview.routines)
              () {
                final exists = settings.gym.routines.any((item) => item.name == routine.name);
                final choice = _selection.choice(routine);
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(tr(routine.name), style: AppText.headline(context)),
                      for (final item in routine.items)
                        Text(_itemText(item), style: AppText.caption(context).copyWith(color: secondary)),
                      DropdownButton<RoutineChoice>(
                        value: choice,
                        isExpanded: true,
                        items: [
                          for (final option in RoutineChoice.values)
                            if (option != RoutineChoice.replace || exists || _selection.replaceAllRoutines)
                              DropdownMenuItem(value: option, child: Text(option.label)),
                        ],
                        onChanged: (value) => setState(() => _selection.routines[routine.id] = value ?? choice),
                      ),
                      if (exists && !_selection.replaceAllRoutines)
                        Text(
                          choice == RoutineChoice.replace
                              ? tr('Ersetzt deinen Trainingsplan „{0}“.', [tr(routine.name)])
                              : tr('Dein Trainingsplan „{0}“ bleibt erhalten.', [tr(routine.name)]),
                          style: AppText.caption(context).copyWith(color: AppColors.of(context).caution),
                        ),
                    ],
                  ),
                );
              }(),
          ],
        ),
      if (schedule != null)
        FormSection(
          header: tr('Wochenplan'),
          footer: tr('Nur die Tage mit Änderungen; abgewählte Tage bleiben wie bisher.'),
          children: [
            SwitchListTile.adaptive(
              title: Text(tr('Wochenplan übernehmen')),
              value: _selection.schedule,
              onChanged: (on) => setState(() => _selection.schedule = on),
            ),
            if (_selection.schedule) ...[
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ScheduleScope>(
                    segments: [
                      ButtonSegment(value: ScheduleScope.permanent, label: SegmentLabel(tr('Dauerhaft'))),
                      ButtonSegment(value: ScheduleScope.nextWeek, label: SegmentLabel(tr('Nur nächste Woche'))),
                    ],
                    selected: {_selection.scheduleScope},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) => setState(() => _selection.scheduleScope = selection.first),
                  ),
                ),
              ),
              for (final weekday in Weekday.values)
                if (schedule.slots(weekday) case final proposed
                    when !const ListEquality<SessionSlot>().equals(proposed, current.slots(weekday)))
                  CheckboxListTile(
                    value: _selection.scheduleDays.contains(weekday),
                    onChanged: (on) => setState(
                      () =>
                          on ?? false ? _selection.scheduleDays.add(weekday) : _selection.scheduleDays.remove(weekday),
                    ),
                    title: Text(weekday.long, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(tr('bisher: {0}\nneu: {1}', [_slots(current.slots(weekday)), _slots(proposed)])),
                  ),
            ],
          ],
        ),
      if (preview.currentWeek.isNotEmpty)
        FormSection(
          header: tr('Diese Woche'),
          footer: tr('Gilt nur bis Sonntag, danach wieder dein Wochenplan.'),
          children: [
            SwitchListTile.adaptive(
              title: Text(tr('Für diese Woche übernehmen')),
              value: _selection.currentWeek,
              onChanged: (on) => setState(() => _selection.currentWeek = on),
            ),
            if (_selection.currentWeek)
              for (final MapEntry(key: weekday, value: proposed) in preview.currentWeek.entries)
                ListTile(
                  dense: true,
                  title: Text(weekday.long, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    tr('bisher: {0}\nneu: {1}', [
                      _slots(settings.schedule(_thisMonday).slots(weekday)),
                      _slots(proposed),
                    ]),
                  ),
                ),
          ],
        ),
      if (preview.notes.isNotEmpty)
        FormSection(
          header: tr('Hinweise der KI'),
          footer: tr('Ausgewählte Hinweise ersetzen die Hinweise des letzten Imports.'),
          children: [
            for (final (index, note) in preview.notes.indexed)
              CheckboxListTile(
                value: _selection.notes.contains(index),
                onChanged: (on) =>
                    setState(() => on ?? false ? _selection.notes.add(index) : _selection.notes.remove(index)),
                title: Text(note),
              ),
          ],
        ),
      if (preview.seasonChanges.isNotEmpty) _seasonSection(preview),
      if (preview.races.isNotEmpty) _raceSection(preview),
      if (preview.bikeWorkouts.isNotEmpty) _bikeWorkoutSection(preview),
      if (preview.insights.isNotEmpty) _insightSection(preview, settings.insights),
      if (preview.dismiss.isNotEmpty) _dismissSection(preview, settings.insights),
      if (preview.corrections.isNotEmpty || preview.ruleNotes.isNotEmpty)
        FormSection(
          header: tr('Geprüft von den Regeln'),
          children: [
            for (final correction in preview.corrections)
              ListTile(dense: true, leading: const Icon(Icons.cancel_outlined), title: Text(correction)),
            for (final note in preview.ruleNotes)
              ListTile(dense: true, leading: const Icon(Icons.info_outline), title: Text(note)),
          ],
        ),
      FormSection(
        footer: preview.isEmpty
            ? tr('Im Block war nichts, was die App übernehmen kann – die Gründe stehen unter „Geprüft von den Regeln“.')
            : tr(
                'Trainingspläne und Wochenplan lassen sich danach wie gewohnt bearbeiten; die Hinweise stehen unter '
                '„Heute“ › „Diese Woche, Ziele und Verlauf“.',
              ),
        children: const [],
      ),
    ];
  }

  /// Änderungen am Saisonplan: je Einheit bisher und neu, mit Begründung und Hinweisen der Regeln.
  Widget _seasonSection(ImportPreview preview) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final caption = AppText.caption(context).copyWith(color: secondary);
    return FormSection(
      header: tr('Saisonplan'),
      footer: tr(
        'Angehakte Änderungen gelten für die genannte Woche; die Regeln haben sie geprüft. Rad- und '
        'Schwimmeinheiten überträgt die App danach an Zwift bzw. die Uhr, sofern unter Ich › Training und Fitness › '
        'Saisonplan eingerichtet.',
      ),
      children: [
        for (final proposal in preview.seasonChanges)
          CheckboxListTile(
            value: _selection.seasonChanges.contains(proposal.id),
            onChanged: (on) => setState(
              () => on ?? false
                  ? _selection.seasonChanges.add(proposal.id)
                  : _selection.seasonChanges.remove(proposal.id),
            ),
            title: Text(proposal.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(tr('Bisher: {0}', [proposal.before]), style: caption),
                Text(proposal.reset ? tr('Zurück {0}', [proposal.after]) : tr('Neu: {0}', [proposal.after])),
                if (proposal.change.reason.isNotEmpty)
                  Text(tr('Begründung: {0}', [proposal.change.reason]), style: caption),
                for (final note in proposal.notes) Text(note, style: caption),
              ],
            ),
          ),
      ],
    );
  }

  /// Neue oder geänderte Wettkämpfe für die Wettkampfliste.
  Widget _raceSection(ImportPreview preview) {
    final caption = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final known = {for (final race in ref.watch(coachSettingsProvider).profile.races) race.id};
    return FormSection(
      header: tr('Wettkämpfe'),
      footer: tr('Angehakte Wettkämpfe stehen danach unter Ich › Wettkämpfe; Plan und KI berücksichtigen sie.'),
      children: [
        for (final race in preview.races)
          CheckboxListTile(
            value: _selection.races.contains(race.id),
            onChanged: (on) =>
                setState(() => on ?? false ? _selection.races.add(race.id) : _selection.races.remove(race.id)),
            title: Text(race.name, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(race.summary.substring(race.name.length).trim()),
                Text(known.contains(race.id) ? tr('Aktualisiert den vorhandenen') : tr('Neu'), style: caption),
              ],
            ),
          ),
      ],
    );
  }

  /// Rad-Workouts für AIronQuads: je Workout speichern oder nicht.
  Widget _bikeWorkoutSection(ImportPreview preview) {
    final caption = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final titles = {for (final workout in ref.watch(customWorkoutsProvider)) workout.title.toLowerCase()};
    return FormSection(
      header: tr('Rad-Workouts für AIronQuads'),
      footer: tr(
        'Angehakte Workouts stehen danach unter Training › AIronQuads › „Eigene Workouts“ – im ERG oder auf einer '
        'Strecke fahrbar, die Watt passen sich deiner FTP an. Ein Workout mit gleichem Namen wird ersetzt.',
      ),
      children: [
        for (final imported in preview.bikeWorkouts)
          CheckboxListTile(
            value: _selection.bikeWorkouts.contains(imported.id),
            onChanged: (on) => setState(
              () =>
                  on ?? false ? _selection.bikeWorkouts.add(imported.id) : _selection.bikeWorkouts.remove(imported.id),
            ),
            title: Text(imported.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(BikeWorkoutImport.summary(imported.workout)),
                if (imported.reason.isNotEmpty) Text(tr('Begründung: {0}', [imported.reason]), style: caption),
                Text(
                  [
                    titles.contains(imported.title.toLowerCase()) ? tr('Ersetzt das bisherige') : tr('Neu'),
                    if (imported.fromSeasonPlan) tr('aus dem Saisonplan'),
                  ].join(' · '),
                  style: caption,
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _origin(Insight insight) => insight.origin == InsightOrigin.rules
      ? tr('Regeln der App')
      : '${tr('KI')}${insight.model == null ? '' : ' (${tr(insight.model!)})'}';

  /// Empfehlungen der externen KI: je Eintrag übernehmen oder nicht; ersetzt sie eine bestehende, steht diese dabei.
  Widget _insightSection(ImportPreview preview, List<Insight> existing) {
    final byID = {for (final insight in existing) insight.id: insight};
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Empfehlungen von {0}', [tr(preview.model)]),
      footer: tr(
        'Angehakte Empfehlungen erscheinen im Bereich „KI“; eine bestehende mit gleichem Thema wird überschrieben. '
        'Empfehlungen der Regeln sind nicht vorausgewählt – sie beruhen auf festen, geprüften Regeln.',
      ),
      children: [
        for (final insight in preview.insights)
          CheckboxListTile(
            value: _selection.insights.contains(insight.id),
            onChanged: (on) => setState(
              () => on ?? false ? _selection.insights.add(insight.id) : _selection.insights.remove(insight.id),
            ),
            title: Text(insight.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(insight.text),
                if (byID[insight.id] case final old?)
                  Text(
                    tr('Überschreibt: „{0}“ ({1})', [old.title, _origin(old)]),
                    style: AppText.caption(context)
                        .copyWith(color: old.origin == InsightOrigin.rules ? AppColors.of(context).caution : secondary),
                  )
                else
                  Text(tr('Neu'), style: AppText.caption(context).copyWith(color: secondary)),
              ],
            ),
          ),
      ],
    );
  }

  /// Bestehende Empfehlungen, die die externe KI für falsch oder überholt hält.
  Widget _dismissSection(ImportPreview preview, List<Insight> existing) {
    final byID = {for (final insight in existing) insight.id: insight};
    final known = [for (final id in preview.dismiss) ?byID[id]];
    return FormSection(
      header: tr('Als falsch oder überholt markiert'),
      footer: known.isEmpty
          ? tr('Keine dieser Empfehlungen gibt es (noch) in der App.')
          : tr('Angehakte Empfehlungen werden verworfen; du findest sie unter „Umgesetzt und verworfen“.'),
      children: [
        for (final insight in known)
          CheckboxListTile(
            value: _selection.dismiss.contains(insight.id),
            onChanged: (on) => setState(
              () => on ?? false ? _selection.dismiss.add(insight.id) : _selection.dismiss.remove(insight.id),
            ),
            title: Text(insight.title),
            subtitle: Text(_origin(insight)),
          ),
      ],
    );
  }
}
