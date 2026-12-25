part of 'workout_parts.dart';

/// Dauer, Sätze, Volumen als Kacheln.
class SummaryGrid extends StatelessWidget {
  const SummaryGrid({super.key, required this.summary});

  final FlowSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(String value, String label) => Expanded(
      child: Container(
        constraints: const BoxConstraints(minHeight: 64),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(value, style: AppText.headline(context).copyWith(fontWeight: FontWeight.bold)),
            Text(label, style: AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
    return Row(
      spacing: 8,
      children: [
        cell(tr('{0} min', [summary.minutes]), tr('Dauer')),
        cell('${summary.doneSets}', tr('Sätze')),
        cell(tr('{0} kg', [GermanFormat.number(summary.volumeKg.roundToDouble())]), tr('Volumen')),
      ],
    );
  }
}

/// Vor dem Speichern: Zusammenfassung und vergessene Sätze. Gibt `true` (mit offenen Sätzen), `false` (nur abgehakte)
/// oder `null` (weiter trainieren) zurück.
class FinishWorkoutSheet extends StatelessWidget {
  const FinishWorkoutSheet({super.key, required this.session});

  final GymSession session;

  @override
  Widget build(BuildContext context) {
    final summary = WorkoutFlow.summary(session);
    final skipped = WorkoutFlow.skippedCount(session);
    Widget big(String title, {required bool prominent, required bool completing}) {
      final style = ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      );
      final text = Text(title, style: const TextStyle(fontWeight: FontWeight.bold));
      void tap() => Navigator.of(context).pop(completing);
      return prominent
          ? FilledButton(style: style, onPressed: tap, child: text)
          : OutlinedButton(style: style, onPressed: tap, child: text);
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            Text(tr('Einheit beenden'), style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
            SummaryGrid(summary: summary),
            if (skipped > 0)
              ListTile(
                leading: const Icon(Icons.skip_next),
                title: Text(
                  skipped == 1
                      ? tr('1 Übung übersprungen – ihre offenen Sätze werden nicht gespeichert.')
                      : tr('{0} Übungen übersprungen – ihre offenen Sätze werden nicht gespeichert.', [skipped]),
                ),
              ),
            if (summary.openSets > 0) ...[
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(
                  summary.openSets == 1
                      ? tr('1 Satz ist eingetragen, aber nicht abgehakt.')
                      : tr('{0} Sätze sind eingetragen, aber nicht abgehakt.', [summary.openSets]),
                ),
              ),
              big(tr('Mit offenen Sätzen speichern'), prominent: true, completing: true),
              if (summary.doneSets > 0) big(tr('Nur abgehakte speichern'), prominent: false, completing: false),
            ] else if (summary.doneSets > 0)
              big(tr('Sichern'), prominent: true, completing: false)
            else
              Text(tr('Noch kein Satz erledigt – nichts zu speichern.'), textAlign: TextAlign.center),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Weiter trainieren'))),
          ],
        ),
      ),
    );
  }
}

/// Erscheint, sobald der letzte Satz des Plans erledigt ist: beenden, Übung dazu oder weiter trainieren.
enum PlanCompleteChoice { finish, addExercise }

class PlanCompleteSheet extends StatelessWidget {
  const PlanCompleteSheet({super.key, required this.session});

  final GymSession session;

  @override
  Widget build(BuildContext context) {
    final summary = WorkoutFlow.summary(session);
    final skipped = WorkoutFlow.skippedCount(session);
    final theme = Theme.of(context);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Icon(Icons.sports_score, size: 40, color: theme.colorScheme.primary),
            Text(tr('Plan geschafft'), style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
            Text(
              tr(
                '{0} Sätze · {1} min · '
                '{2} kg',
                [summary.doneSets, summary.minutes, GermanFormat.number(summary.volumeKg.roundToDouble())],
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (skipped > 0)
              Text(
                tr('{0} Übung(en) übersprungen – beim Fortsetzen nachholbar.', [skipped]),
                textAlign: TextAlign.center,
                style: AppText.footnote(context).copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: shape),
              onPressed: () => Navigator.of(context).pop(PlanCompleteChoice.finish),
              icon: const Icon(Icons.check),
              label: Text(tr('Training beenden')),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: shape),
              onPressed: () => Navigator.of(context).pop(PlanCompleteChoice.addExercise),
              icon: const Icon(Icons.add),
              label: Text(tr('Übung hinzufügen')),
            ),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Training fortsetzen'))),
          ],
        ),
      ),
    );
  }
}

/// Abschluss nach dem Speichern. Steht in der Einheit selbst, damit nie ein leerer Bildschirm bleibt.
class WorkoutResultView extends ConsumerStatefulWidget {
  const WorkoutResultView({super.key, required this.finished, required this.gym, required this.onClose});

  final FinishedWorkout finished;
  final GymController gym;
  final VoidCallback onClose;

  @override
  ConsumerState<WorkoutResultView> createState() => _WorkoutResultViewState();
}

class _WorkoutResultViewState extends ConsumerState<WorkoutResultView> {
  /// Name des Trainingsplans, der gerade aus dem freien Training entstanden ist.
  String? _savedRoutine;

  @override
  Widget build(BuildContext context) {
    final WorkoutResultView(:finished, :gym, :onClose) = widget;
    final theme = Theme.of(context);
    final secondary = AppText.caption(context).copyWith(color: theme.colorScheme.onSurfaceVariant);
    final heading = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold);
    final muscles = finished.muscles.entries.where((entry) => entry.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final next = [
      for (final id in finished.exerciseIDs)
        if (gym.suggestsProgress(id, finished.exerciseIDs))
          ?gym.progress.where((item) => item.exerciseID == id).firstOrNull,
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Icon(Icons.verified, size: 48, color: AppColors.of(context).good),
        const SizedBox(height: 8),
        Text(finished.title, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        SummaryGrid(summary: finished.summary),
        if (finished.volumeChange case final change?)
          ListTile(
            leading: Icon(change >= 0 ? Icons.north_east : Icons.south_east),
            title: Text(
              tr('{0} % {1} Volumen als beim letzten Mal', [change.abs(), change >= 0 ? tr('mehr') : tr('weniger')]),
            ),
          ),
        if (finished.heartRate case final heartRate?) ...[
          const SizedBox(height: 12),
          Text(tr('Puls'), style: heading),
          const SizedBox(height: 8),
          GymHeartRateView(summary: heartRate),
        ],
        if (finished.records.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('Bestleistungen'), style: heading),
          for (final record in finished.records)
            ListTile(
              dense: true,
              leading: const Icon(Icons.emoji_events, color: AppPalette.amber),
              title: Text(record),
            ),
        ],
        if (muscles.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('Beanspruchte Muskeln'), style: heading),
          const SizedBox(height: 8),
          BodyMap(values: finished.muscles, full: 6),
          const SizedBox(height: 6),
          Text(
            tr(
              '{0}'
              ' Sätze. Hauptmuskel zählt voll, mitarbeitende halb – eine Schätzung.',
              [muscles.take(5).map((entry) => '${entry.key.label} ${GermanFormat.decimal(entry.value)}').join(' · ')],
            ),
            style: secondary,
          ),
        ],
        // „Nächstes Mal“: die Entscheidung der Progression, sobald die neue Einheit eingerechnet ist.
        if (next.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(tr('Nächstes Mal'), style: heading),
          for (final item in next)
            ListTile(
              dense: true,
              title: Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(item.headline),
            ),
        ],
        if (gym.hints.isNotEmpty && gym.access.hasEverything) ...[
          const SizedBox(height: 12),
          Text(tr('Hinweise'), style: heading),
          for (final hint in gym.hints) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $hint')),
          Text(gym.hintSource, style: secondary),
        ],
        const SizedBox(height: 12),
        Text(finished.status, style: secondary),
        // Freies Training: mit einem Tipp zum Plan fürs nächste Mal.
        if (finished.session case final session? when session.workoutKey == null) ...[
          const SizedBox(height: 12),
          if (_savedRoutine case final name?)
            Text(tr('„{0}“ steht jetzt unter „Trainingspläne“.', [name]), style: secondary)
          else
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () async {
                final name = await saveAsRoutine(context, ref, session);
                if (name != null && mounted) setState(() => _savedRoutine = name);
              },
              icon: const Icon(Icons.playlist_add),
              label: Text(tr('Als Trainingsplan speichern')),
            ),
        ],
        if (finished.share case final share?) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => ShareWithFriendsScreen(content: ShareWorkout(share), localKeys: finished.shareKeys),
              ),
            ),
            icon: const Icon(Icons.people_outline),
            label: Text(tr('Mit Freunden teilen')),
          ),
        ],
        if (finished.shareText case final text?) ...[
          const SizedBox(height: 8),
          Builder(
            builder: (context) => OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => unawaited(shareGymText(context, text, subject: finished.title)),
              icon: const Icon(Icons.ios_share),
              label: Text(tr('Teilen …')),
            ),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: onClose,
          child: Text(tr('Fertig'), style: TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

/// Die letzten Leistungen der Übung, klein unter der Eingabe: „80 kg × 10“, neueste zuerst.
class RecentPerformances extends ConsumerWidget {
  const RecentPerformances({super.key, required this.exercise, required this.gym});

  final LoggedExercise exercise;
  final GymController gym;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(coachSettingsProvider).gym.exercise(exercise.exerciseID);
    final items = gym.recentPerformances(exercise.exerciseID);
    if (items.isEmpty) return const SizedBox.shrink();
    final style = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Semantics(
      label: tr('Letzte Leistungen'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 3,
          children: [
            Text(
              tr('Zuletzt'),
              style: AppText.caption(context).copyWith(color: style.color, fontWeight: FontWeight.bold),
            ),
            for (final item in items)
              Row(
                children: [
                  Text(
                    item.text(
                      isTime: info?.tracking == ExerciseTracking.time,
                      allowsAssistance: ExerciseUnits.allowsAssistance(info),
                    ),
                    style: style,
                  ),
                  const Spacer(),
                  Text(DateFormat('d. MMM', 'de_DE').format(item.day.referenceDate), style: style),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
