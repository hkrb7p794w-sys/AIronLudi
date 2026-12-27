part of 'gym_screen.dart';

class SessionRow extends StatelessWidget {
  const SessionRow({super.key, required this.record, required this.onTap});

  final StoredGymSession record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final session = record.session;
    return ListTile(
      title: Text(tr(session.title), style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        tr(
          '{0} · {1} Sätze · '
          '{2}',
          [_day(session.day), session.doneSetCount, Units.volume(session.volumeKg)],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (record.savedToHealth)
            Icon(Icons.favorite, size: 14, color: AppPalette.pink, semanticLabel: tr('In Health')),
          const DisclosureChevron(),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// Eine gespeicherte Einheit: Daten, Health, Garmin-Abgleich und die Sätze.
class SessionDetailScreen extends ConsumerStatefulWidget {
  const SessionDetailScreen({super.key, required this.record});

  final StoredGymSession record;

  @override
  ConsumerState<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends ConsumerState<SessionDetailScreen> {
  late StoredGymSession _record = widget.record;
  String? _message;
  bool _working = false;

  GymRepository get _repository => ref.read(gymRepositoryProvider);

  /// Nach einer Aktion den gespeicherten Datensatz neu lesen, damit der Status sofort stimmt.
  Future<void> _run(Future<String> Function() action) async {
    setState(() => _working = true);
    final text = await action();
    final fresh = await _repository.byID(_record.session.id);
    if (!mounted) return;
    setState(() {
      _working = false;
      _message = text;
      if (fresh != null) _record = fresh;
    });
  }

  /// Dieselbe Einheit noch einmal: erst die Vorschau mit den Gewichten für heute, dann starten.
  Future<void> _repeat() async {
    final gym = ref.read(gymControllerProvider);
    final navigator = Navigator.of(context);
    final draft = await navigator.push<GymSession>(
      MaterialPageRoute(
        builder: (_) => WorkoutPreviewScreen(draft: gym.draftRepeat(_record.session), recovered: gym.recovered),
      ),
    );
    if (draft == null || !mounted || !await mayReplaceActive(context, gym) || !mounted) return;
    gym.begin(draft);
    await navigator.push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const ActiveWorkoutScreen()));
    if (mounted) navigator.pop();
  }

  Future<void> _saveAsRoutine() async {
    final name = await saveAsRoutine(context, ref, _record.session);
    if (name != null && mounted) setState(() => _message = tr('„{0}“ steht jetzt unter „Trainingspläne“.', [name]));
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => GymSessionEditScreen(session: _record.session)),
    );
    if (saved != true || !mounted) return;
    await _run(() async {
      final health = _record.savedToHealth ? tr(' In {0} bleibt der frühere Stand.', [healthStoreName]) : '';
      return tr('Berichtigt. Bestleistungen und Vorschläge rechnen mit den neuen Werten.{0}', [health]);
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = _record.session;
    final connect = ref.watch(garminConnectProvider);
    final settings = ref.watch(coachSettingsProvider).gym;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(session.title)),
        actions: [
          IconButton(
            key: const ValueKey('gym:berichtigen'),
            tooltip: tr('Einheit berichtigen'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: _working ? null : _edit,
          ),
          GymShareButton(onShare: (context) => shareSession(context, ref, session)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            children: [
              LabeledRow(label: tr('Datum'), value: _day(session.day)),
              if (session.end case final end?)
                LabeledRow(label: tr('Dauer'), value: _duration(end.difference(session.start))),
              LabeledRow(label: tr('Bewegte Last'), value: tr('{0} kg', [GermanFormat.grouped(session.volumeKg)])),
              if (_record.savedToHealth)
                ListTile(
                  leading: const Icon(Icons.favorite, color: AppPalette.pink),
                  title: Text(
                    tr('In {0} gespeichert', [healthStoreName]),
                    style: const TextStyle(color: AppPalette.pink),
                  ),
                )
              else
                ListTile(
                  title: Text(tr('In {0} speichern', [healthStoreName])),
                  enabled: !_working,
                  onTap: () => _run(
                    () => GymExport.saveToHealth(
                      session,
                      repository: _repository,
                      writer: ref.read(workoutWriterProvider),
                    ),
                  ),
                ),
              if (_message case final message?) ListTile(title: Text(message, style: AppText.footnote(context))),
            ],
          ),
          if (session.doneSetCount > 0)
            FormSection(
              children: [
                ListTile(
                  leading: const Icon(Icons.replay),
                  title: Text(tr('Erneut trainieren')),
                  enabled: !_working,
                  onTap: () => unawaited(_repeat()),
                ),
                ListTile(
                  leading: const Icon(Icons.playlist_add),
                  title: Text(tr('Als Trainingsplan speichern')),
                  enabled: !_working,
                  onTap: () => unawaited(_saveAsRoutine()),
                ),
              ],
            ),
          if (session.heartRate case final heartRate?) GymHeartRateSection(summary: heartRate),
          if (connect.isLoggedIn) _garminSection(connect),
          for (final exercise in session.exercises)
            FormSection(
              header: tr(exercise.name),
              children: [
                for (final (index, set) in exercise.sets.indexed)
                  LabeledRow(
                    label: tr('Satz {0}', [index + 1]),
                    value: exerciseSetValues(set, of: exercise, settings: settings),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Abgleich mit Garmin: Status, Sätze in die Uhr-Aufzeichnung schreiben, als eigene Aktivität hochladen,
  /// ursprüngliche Sätze der Uhr wiederherstellen.
  Widget _garminSection(GarminConnectSession connect) {
    final session = _record.session;
    final link = session.garmin;
    final strength = ref.read(garminStrengthServiceProvider);
    final gym = ref.read(coachSettingsProvider).gym;
    final Widget status = switch (link?.status) {
      GarminLinkStatus.enriched => ListTile(
        leading: Icon(Icons.check_circle, color: AppColors.of(context).info),
        title: Text(tr('Sätze in der Aufzeichnung der Uhr')),
      ),
      GarminLinkStatus.uploaded => ListTile(
        leading: Icon(Icons.check_circle, color: AppColors.of(context).info),
        title: Text(tr('Als eigene Aktivität hochgeladen')),
      ),
      GarminLinkStatus.pending => ListTile(
        leading: Icon(Icons.hourglass_empty),
        title: Text(tr('Wartet auf die Aufzeichnung der Uhr')),
      ),
      GarminLinkStatus.failed => ListTile(
        leading: Icon(Icons.warning_amber, color: AppColors.of(context).caution),
        title: Text(
          link?.note ?? tr('Abgleich fehlgeschlagen'),
          style: TextStyle(color: AppColors.of(context).caution),
        ),
      ),
      null when _record.uploadedToGarmin => ListTile(
        leading: Icon(Icons.check_circle, color: AppColors.of(context).info),
        title: Text(tr('Als eigene Aktivität hochgeladen')),
      ),
      null => ListTile(leading: Icon(Icons.circle_outlined), title: Text(tr('Noch nicht in Garmin Connect'))),
    };
    return FormSection(
      header: tr('Garmin Connect'),
      footer: tr(
        'Abgleichen schreibt die Sätze in die Krafttraining-Aufzeichnung der Uhr (Start höchstens 2 Stunden '
        'entfernt) – Kalorien und Puls der Uhr bleiben, es entsteht keine zweite Aktivität. Hochladen legt eine '
        'eigene Aktivität an; nur, wenn die Uhr nicht dabei war.',
      ),
      children: [
        status,
        if (_working) const LinearProgressIndicator(),
        ...switch (link?.status) {
          GarminLinkStatus.enriched => [
            if (link?.activityID case final id?) ...[
              // Z. B. nach besserer Übungszuordnung: neu aus der gesicherten Uhr-Aufzeichnung schreiben.
              ListTile(
                leading: const Icon(Icons.refresh),
                title: Text(tr('Sätze erneut übertragen')),
                enabled: !_working,
                onTap: () => _run(
                  () => strength.enrich(session, activityID: id, garmin: connect, gym: gym, now: DateTime.now()),
                ),
              ),
              if (strength.hasBackup(id))
                ListTile(
                  title: Text(
                    tr('Ursprüngliche Sätze der Uhr wiederherstellen'),
                    style: TextStyle(color: AppColors.of(context).alert),
                  ),
                  enabled: !_working,
                  onTap: () => _run(() => strength.restore(session, activityID: id, garmin: connect)),
                ),
            ],
          ],
          GarminLinkStatus.uploaded => const <Widget>[],
          _ when _record.uploadedToGarmin => const <Widget>[],
          _ => [
            ListTile(
              leading: const Icon(Icons.sync),
              title: Text(tr('Mit Aufzeichnung der Uhr abgleichen')),
              enabled: !_working,
              onTap: () => _run(() async {
                await _repository.setGarmin(
                  session.id,
                  GarminLink(status: GarminLinkStatus.pending, updatedAt: DateTime.now()),
                );
                return await strength.reconcile(garmin: connect, gym: gym) ?? tr('Nichts zu tun.');
              }),
            ),
            ListTile(
              leading: const Icon(Icons.upload),
              title: Text(tr('Als eigene Aktivität hochladen')),
              enabled: !_working,
              onTap: () => _run(() async {
                final text = await GymExport.uploadToGarmin(session, repository: _repository, garmin: connect);
                if ((await _repository.byID(session.id))?.uploadedToGarmin ?? false) {
                  await _repository.setGarmin(
                    session.id,
                    GarminLink(status: GarminLinkStatus.uploaded, note: text, updatedAt: DateTime.now()),
                  );
                }
                return text;
              }),
            ),
          ],
        },
      ],
    );
  }
}

/// Alle Einheiten; Löschen erst nach Rückfrage – eine Einheit ist Verlauf und Grundlage der Progression.
class GymHistoryScreen extends ConsumerStatefulWidget {
  const GymHistoryScreen({super.key});

  @override
  ConsumerState<GymHistoryScreen> createState() => _GymHistoryScreenState();
}

class _GymHistoryScreenState extends ConsumerState<GymHistoryScreen> {
  /// `null`, solange geladen wird.
  List<StoredGymSession>? _loaded;
  List<StoredGymSession> get _records => _loaded ?? const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final records = await ref.read(gymRepositoryProvider).all();
    if (!mounted) return;
    setState(() => _loaded = [...records]..sort((a, b) => b.session.start.compareTo(a.session.start)));
  }

  Future<bool> _confirmDelete() async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(tr('Einheit löschen?')),
          content: Text(tr('Sätze, Bestleistungen und die Progression dieser Einheit gehen verloren.')),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('Löschen'), style: TextStyle(color: AppColors.of(context).alert)),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(appAccessProvider);
    final today = CalendarDay.today();
    final shown = [
      for (final record in _records)
        if (access.showsHistory(record.session.day, today: today)) record,
    ];
    final older = _records.length - shown.length;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Verlauf'))),
      body: ListView(
        children: [
          if (_loaded?.isEmpty ?? false)
            FormSection(
              children: [
                EmptyNotice(
                  icon: Icons.fitness_center,
                  text: tr('Hier stehen deine Einheiten mit allen Sätzen, sobald du die erste beendet hast.'),
                  action: tr('Zum Training'),
                  onAction: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          if (shown.isNotEmpty)
            FormSection(
              children: [
                for (final record in shown)
                  Dismissible(
                    key: ValueKey(record.session.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: AppColors.of(context).alert,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 16),
                      child: const Icon(Icons.delete, color: AppPalette.onColor),
                    ),
                    confirmDismiss: (_) => _confirmDelete(),
                    onDismissed: (_) async {
                      setState(() => _loaded = [..._records]..remove(record));
                      await ref.read(gymRepositoryProvider).delete(record.session.id);
                    },
                    child: SessionRow(
                      record: record,
                      onTap: () async {
                        await Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(record: record)));
                        await _load();
                      },
                    ),
                  ),
              ],
            ),
          if (older > 0)
            FormSection(
              children: [
                PlusNotice(
                  feature: PlusFeature.gymHistory,
                  title: olderSessions(older),
                  detail: tr('Älter als {0} Monate, im Abo enthalten', [AppAccess.freeHistoryMonths]),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Auswertung: Kalender, Hinweise, Muskeln, Fortschritt je Übung, Sätze je Muskel.
class GymAnalysisScreen extends ConsumerWidget {
  const GymAnalysisScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gym = ref.watch(gymControllerProvider);
    final access = ref.watch(appAccessProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Auswertung'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _CalendarSection(gym: gym),
          GymHintsSection(gym: gym),
          if (access.hasMuscleMap)
            MuscleOverviewSection(sessions: gym.sessions)
          else
            FormSection(
              header: tr('Muskeln'),
              children: [
                PlusNotice(feature: PlusFeature.muscleMap, title: tr('Muskelkarte, Erholung und Sätze je Muskel')),
              ],
            ),
          _ProgressSection(gym: gym, showsAll: access.hasEverything),
          if (access.hasMuscleMap) _VolumeSection(gym: gym),
        ],
      ),
    );
  }
}

/// Einheiten je Woche (8 Wochen) und Serie.
class _CalendarSection extends StatelessWidget {
  const _CalendarSection({required this.gym});

  final GymController gym;

  @override
  Widget build(BuildContext context) {
    final weeks = GymCalendar.weeks(sessions: gym.sessions, today: gym.today);
    final streak = GymCalendar.streak(sessions: gym.sessions, today: gym.today);
    final color = Theme.of(context).colorScheme.primary;
    final maxY = weeks.fold<int>(1, (top, week) => week.sessions > top ? week.sessions : top).toDouble();
    return FormSection(
      header: tr('Kalender'),
      children: [
        Semantics(
          label: tr('Einheiten je Woche, letzte 8 Wochen'),
          excludeSemantics: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
            child: SizedBox(
              height: 140,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  barGroups: [
                    for (final (index, week) in weeks.indexed)
                      BarChartGroupData(
                        x: index,
                        barRods: [
                          BarChartRodData(
                            toY: week.sessions.toDouble(),
                            width: 16,
                            color: color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ],
                      ),
                  ],
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(),
                    rightTitles: const AxisTitles(),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: true, reservedSize: 24, interval: 1),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: AxisLabel.reservedSize(context),
                        getTitlesWidget: (value, meta) => SideTitleWidget(
                          meta: meta,
                          // Große Schrift: nur jede zweite Woche, sonst liegen die Daten übereinander.
                          child: hasLargeText(context) && value.toInt().isEven
                              ? const SizedBox.shrink()
                              : CompactText(
                                  dateFormat('d.M.').format(weeks[value.toInt()].monday.referenceDate),
                                  style: AppText.caption(context),
                                ),
                        ),
                      ),
                    ),
                  ),
                  gridData: const FlGridData(drawVerticalLine: false, horizontalInterval: 1),
                  borderData: FlBorderData(show: false),
                ),
              ),
            ),
          ),
        ),
        ListTile(
          leading: Icon(
            streak > 0 ? Icons.local_fire_department : Icons.local_fire_department_outlined,
            color: streak > 0 ? AppColors.of(context).caution : null,
          ),
          title: Text(streak == 1 ? tr('1 Woche in Folge trainiert') : tr('{0} Wochen in Folge trainiert', [streak])),
        ),
      ],
    );
  }
}

/// Tipps für die nächste Einheit: KI-Hinweise oder Regeln.
class GymHintsSection extends ConsumerWidget {
  const GymHintsSection({super.key, required this.gym});

  final GymController gym;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (gym.progress.isEmpty || !ref.watch(appAccessProvider).hasEverything) return const SizedBox.shrink();
    final ai = ref.watch(aiClientProvider);
    return FormSection(
      header: tr('Tipps für die nächste Einheit'),
      footer: tr('Quelle: {0}. Die Gewichte bestimmen die Regeln; die KI formuliert nur.', [gym.hintSource]),
      children: [
        if (ai.allows('gym_hints'))
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: tr('Neue Tipps'),
              icon: const Icon(Icons.auto_awesome),
              onPressed: gym.isLoadingHints
                  ? null
                  : () => gym.loadHints(ai, goal: ref.read(coachSettingsProvider).coachingProfile.goal),
            ),
          ),
        for (final hint in gym.hints) ListTile(dense: true, leading: const Icon(Icons.north_east), title: Text(hint)),
        if (gym.isLoadingHints) const LinearProgressIndicator(),
      ],
    );
  }
}

class _ProgressSection extends StatefulWidget {
  const _ProgressSection({required this.gym, required this.showsAll});

  final GymController gym;

  /// Kostenlos nur die erste Übung mit Steigerung.
  final bool showsAll;

  @override
  State<_ProgressSection> createState() => _ProgressSectionState();
}

class _ProgressSectionState extends State<_ProgressSection> {
  static const _urgent = {ProgressStatus.increase, ProgressStatus.restart, ProgressStatus.check};

  @override
  Widget build(BuildContext context) {
    final progress = widget.gym.progress;
    final active = progress.where((item) => _urgent.contains(item.status)).toList();
    final rest = progress.where((item) => !_urgent.contains(item.status)).toList();
    final secondary = AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return FormSection(
      header: tr('Gewichts-Progression'),
      footer: tr(
        'Regel: alle Arbeitssätze an der Obergrenze → +2,5–5 % und wieder unten im Bereich anfangen. '
        'Bleiben in allen Sätzen 4 oder mehr Wiederholungen in Reserve, sofort steigern. Die Tagesampel verschiebt '
        'nur den Zeitpunkt.',
      ),
      children: [
        if (progress.isEmpty)
          ListTile(title: Text(tr('Noch keine Einheiten mit Gewicht im Verlauf.'), style: secondary))
        else if (active.isEmpty)
          ListTile(
            title: Text(
              tr('Gerade keine Übung an der Obergrenze – Gewichte halten, Wiederholungen steigern.'),
              style: secondary,
            ),
          ),
        for (final item in widget.showsAll ? active : active.take(AppAccess.freeProgressionsPerWorkout))
          _ProgressRow(item: item, gym: widget.gym),
        if (!widget.showsAll && progress.isNotEmpty)
          PlusNotice(feature: PlusFeature.progression, title: tr('Steigerung für jede Übung'))
        else if (rest.isNotEmpty)
          ExpansionTile(
            title: Text(tr('{0} weitere Übungen', [rest.length])),
            children: [for (final item in rest) _ProgressRow(item: item, gym: widget.gym)],
          ),
      ],
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({required this.item, required this.gym});

  final ExerciseProgress item;
  final GymController gym;

  @override
  Widget build(BuildContext context) {
    final tag = switch (item.status) {
      ProgressStatus.increase => (
        item.nextWeightKg == null ? '↑' : tr('↑ {0} kg', [GermanFormat.number(item.nextWeightKg!)]),
        AppColors.of(context).good,
      ),
      ProgressStatus.check => (tr('prüfen'), AppColors.of(context).alert),
      ProgressStatus.restart => (tr('Wiedereinstieg'), AppColors.of(context).caution),
      _ => null,
    };
    return ListTile(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ExerciseDetailScreen(exerciseID: item.exerciseID, gym: gym),
        ),
      ),
      title: Text(tr(item.name), style: AppText.callout(context).copyWith(fontWeight: FontWeight.bold)),
      subtitle: Text(
        tr(
          '{0} × '
          '{1} · Ziel {2}–{3}',
          [
            item.weightKg > 0 ? tr('{0} kg', [GermanFormat.number(item.weightKg)]) : tr('Körpergewicht'),
            item.reps.join('/'),
            item.target.lower,
            item.target.upper,
          ],
        ),
      ),
      trailing: tag == null
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: tag.$2.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
              child: Text(tag.$1, style: AppText.caption(context).copyWith(fontWeight: FontWeight.bold)),
            ),
    );
  }
}

class _VolumeSection extends StatelessWidget {
  const _VolumeSection({required this.gym});

  final GymController gym;

  @override
  Widget build(BuildContext context) => FormSection(
    header: tr('Sätze je Muskel · 7 Tage'),
    footer: tr(
      'Grün ab 5 Sätzen pro Woche: solider Kraftaufbau neben dem Ausdauertraining. Mehr Sätze bringen mehr, aber mit '
      'abnehmendem Ertrag. Für Lauf- und Radökonomie zählt Beintraining am meisten.',
    ),
    children: [
      if ((gym.daysSinceLegs ?? 99) > 10)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: _Warning(
            gym.daysSinceLegs == null
                ? tr('Beine bisher nicht erfasst.')
                : tr('Beine zuletzt vor {0} Tagen.', [gym.daysSinceLegs]),
          ),
        ),
      for (final group in MuscleVolume.groups)
        () {
          final count = gym.volume[group] ?? 0;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                SizedBox(width: 90, child: Text(group.label)),
                Expanded(
                  child: LiquidProgressBar(
                    value: (count > 14 ? 14 : count) / 14,
                    color: count == 0
                        ? AppColors.of(context).alert
                        : (count >= MuscleVolume.goodLower
                              ? AppColors.of(context).good
                              : AppColors.of(context).caution),
                  ),
                ),
                SizedBox(
                  width: 28,
                  child: Text(
                    '$count',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                ),
              ],
            ),
          );
        }(),
    ],
  );
}
