import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../endurance/endurance_controller.dart';
import '../today/today_controller.dart';
import '../training/sleep_coach_screen.dart';
import 'hrv_measurement_screen.dart';
import 'value_sources.dart';
import 'wake_alarm_section.dart';

/// Baut den Morning Report aus den Tageswerten, dem Schlaf-Coach und den Einheiten von heute (Port von
/// `MorningReportBuilder`).
abstract final class MorningReportBuilder {
  static MorningReport make({
    required CoachSettings settings,
    required List<DailyMetrics> days,
    required List<GarminActivity> activities,
    required List<GymItem> gym,
    required TodayFocus? focus,
    DateTime? now,
  }) {
    final today = CalendarDay.fromDate(now ?? DateTime.now());
    final sessions = [
      for (final item in focus?.items ?? const <TodayFocusItem>[])
        if (item.sport != null && item.status != SessionStatus.done)
          MorningSession(id: item.id, title: item.title, target: item.target, demanding: item.demanding),
    ];
    final form = FitnessForm.seriesUntil(activities, gym: gym, today: today);
    return MorningReport.make(
      days: days,
      today: today,
      sleep: settings.sleep,
      goal: settings.profile.goal,
      sessions: sessions,
      form: FitnessForm.isReliable(form) ? form.lastOrNull : null,
      formSeries: form,
    );
  }
}

TodayFocus? plannedFocus(
  WidgetRef ref, {
  required List<DailyMetrics> days,
  required List<GarminActivity> activities,
  required List<GymItem> gym,
}) {
  final controller = TodayController(store: ref.read(settingsStoreProvider), schedule: ref.read(seasonScheduleProvider))
    ..update(
      days: days,
      activities: activities,
      settings: ref.read(coachSettingsProvider),
      gymDays: [for (final item in gym) CalendarDay.fromDate(item.start.toLocal())],
      gym: gym,
      enduranceToday: ref.read(enduranceControllerProvider).plan?.slotsOn(CalendarDay.today()) ?? const [],
    );
  final focus = controller.snapshot?.focus;
  controller.dispose();
  return focus;
}

extension MorningStatusStyle on MorningStatus {
  Color get color => switch (this) {
    MorningStatus.good => AppPalette.green,
    MorningStatus.normal => AppPalette.blue,
    MorningStatus.attention => AppPalette.orange,
    MorningStatus.missing => AppPalette.grey,
  };

  IconData get icon => switch (this) {
    MorningStatus.good => Icons.check_circle,
    MorningStatus.normal => Icons.circle,
    MorningStatus.attention => Icons.warning_amber_rounded,
    MorningStatus.missing => Icons.help_outline,
  };

  String get label => switch (this) {
    MorningStatus.good => tr('gut'),
    MorningStatus.normal => tr('üblich'),
    MorningStatus.attention => tr('auffällig'),
    MorningStatus.missing => tr('fehlt'),
  };
}

extension MorningReportStyle on MorningReport {
  Color get levelColor => switch (level) {
    RecoveryLevel.normal => AppPalette.green,
    RecoveryLevel.locker => AppPalette.orange,
    RecoveryLevel.pause => AppPalette.red,
    null => AppPalette.grey,
  };

  IconData get levelIcon => switch (level) {
    RecoveryLevel.normal => Icons.wb_sunny,
    RecoveryLevel.locker => Icons.slow_motion_video,
    RecoveryLevel.pause => Icons.bed,
    null => Icons.question_mark,
  };
}

class MorningReportHeader extends StatelessWidget {
  const MorningReportHeader({super.key, required this.report});

  final MorningReport report;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      ExcludeSemantics(
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: report.levelColor, borderRadius: BorderRadius.circular(14)),
          child: Icon(report.levelIcon, color: AppPalette.onColor, size: 28),
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            WholeWordsText(
              report.headline,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            Text(
              dateFormat('EEEE, d. MMMM').format(report.day.referenceDate),
              style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    ],
  );
}

class MorningReportRow extends StatelessWidget {
  const MorningReportRow({super.key, required this.item});

  final MorningItem item;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return ListTile(
      leading: Icon(item.status.icon, color: item.status.color, semanticLabel: item.status.label),
      title: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: [
            WholeWordsText(item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (item.value != null || item.status == MorningStatus.missing)
              Text(item.value ?? '–', style: TextStyle(color: item.value == null ? secondary : null)),
          ],
        ),
      ),
      subtitle: Text(item.note),
    );
  }
}

/// Kompakte Karte im Reiter „Heute“ (bis 12 Uhr): Kopf, vier Kernwerte, Auffälligkeiten (Port von `MorningReportCard`).
class MorningReportCard extends StatelessWidget {
  const MorningReportCard({super.key, required this.report, required this.focus});

  final MorningReport report;
  final TodayFocus? focus;

  static const keyMetrics = [
    MorningMetric.sleepDuration,
    MorningMetric.hrv,
    MorningMetric.restingHeartRate,
    MorningMetric.bodyBattery,
  ];

  @override
  Widget build(BuildContext context) {
    final items = [
      for (final item in report.items)
        if (keyMetrics.contains(item.metric) && item.status != MorningStatus.missing) item,
    ];
    final first = report.findings.firstOrNull;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Morgenbericht'),
      children: [
        InkWell(
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MorningReportScreen(focus: focus))),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                MorningReportHeader(report: report),
                if (items.isNotEmpty)
                  Row(
                    spacing: 8,
                    children: [
                      for (final item in items)
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(item.value ?? '–', style: const TextStyle(fontWeight: FontWeight.w600)),
                              ),
                              Row(
                                spacing: 4,
                                children: [
                                  Icon(item.status.icon, size: 12, color: item.status.color),
                                  Flexible(
                                    child: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.caption(context),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                if (first != null)
                  Text(
                    report.findings.length > 1 ? '$first (+${report.findings.length - 1})' : first,
                    style: AppText.footnote(context).copyWith(color: secondary),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Vollständiger Morning Report (Port von `MorningReportView`).
class MorningReportScreen extends ConsumerStatefulWidget {
  const MorningReportScreen({super.key, this.focus});

  /// Aus „Heute“ übergeben; sonst hier berechnet (z. B. aus dem Gesundheitsbereich).
  final TodayFocus? focus;

  @override
  ConsumerState<MorningReportScreen> createState() => _MorningReportScreenState();
}

class _MorningReportScreenState extends ConsumerState<MorningReportScreen> {
  List<DailyMetrics> _days = const [];
  List<GarminActivity> _activities = const [];
  List<GymItem> _gym = const [];
  TodayFocus? _computedFocus;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    final today = CalendarDay.today();
    final results = await (
      ref.read(metricsRepositoryProvider).range(from: today.adding(-400), to: today),
      ref.read(activityRepositoryProvider).all(),
      ref.read(gymRepositoryProvider).all(),
    ).wait;
    if (!mounted) return;
    final gym = [for (final record in results.$3) GymItem.fromSession(record.session)];
    final focus = widget.focus == null ? plannedFocus(ref, days: results.$1, activities: results.$2, gym: gym) : null;
    setState(() {
      _days = results.$1;
      _activities = results.$2;
      _gym = gym;
      _computedFocus = focus;
      _loaded = true;
    });
  }

  Future<void> _fetch() async {
    await ref.read(appModelProvider).syncNow();
    if (mounted) await _reload();
  }

  Widget _emptyNotice() {
    if (!_loaded) return ListTile(title: Text(tr('Werte werden geladen …')));
    final (:connected, :syncing, :error) = ref.watch(
      appModelProvider.select(
        (model) => (connected: model.connectedSources.isNotEmpty, syncing: model.isSyncing, error: model.lastError),
      ),
    );
    if (!connected) return ConnectSourceNotice(text: healthSourcesText);
    void retry() => unawaited(_fetch());
    if (error != null) {
      return ErrorNotice(title: tr('Abruf hat nicht geklappt'), message: error, onRetry: retry, busy: syncing);
    }
    return EmptyNotice(
      text: tr('Seit 30 Tagen keine Werte.'),
      action: syncing ? tr('Wird abgerufen …') : tr('Erneut abrufen'),
      icon: Icons.refresh,
      onAction: retry,
    );
  }

  String _missingFooter(WatchValues watch) {
    if (watch.bodyBattery && watch.stress && watch.readiness) {
      return tr(
        'Fehlende Werte werden nicht geschätzt. {0}, Stress und Trainingsbereitschaft liefern nur Uhren mit diesen Werten.',
        [AppTerms.bodyBattery],
      );
    }
    final names = [
      if (watch.bodyBattery) AppTerms.bodyBattery,
      if (watch.stress) tr('Stress'),
      if (watch.readiness) tr('Trainingsbereitschaft'),
    ];
    return names.isEmpty
        ? tr('Fehlende Messwerte ergänzt die App nicht.')
        : tr('Fehlende Messwerte ergänzt die App nicht. Nur von Uhren mit diesen Werten: {0}.', [names.join(', ')]);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appModelProvider.select((model) => model.lastSync), (_, _) => unawaited(_reload()));
    final settings = ref.watch(coachSettingsProvider);
    final report = MorningReportBuilder.make(
      settings: settings,
      days: _days,
      activities: _activities,
      gym: _gym,
      focus: widget.focus ?? _computedFocus,
    );
    final watch = WatchValues.recent(_days, today: report.day);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final paired = ref.watch(heartRateMonitorProvider.select((monitor) => monitor.paired != null));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Morgenbericht'))),
      body: RefreshIndicator(
        onRefresh: _fetch,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (report.items.isEmpty)
              FormSection(children: [_emptyNotice()])
            else
              FormSection(
                footer: report.isFromYesterday
                    ? tr(
                        'Für heute liegen noch keine Werte vor – gezeigt wird die letzte Nacht davor. Ziehe zum Abrufen '
                        'nach unten.',
                      )
                    : report.dataDay == null
                    ? nightSourcesText
                    : null,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        MorningReportHeader(report: report),
                        for (final finding in report.findings)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution, size: 18),
                              Expanded(child: Text(finding)),
                            ],
                          ),
                        Text(report.recommendation, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ],
              ),
            if (report.items.isNotEmpty || paired)
              FormSection(
                header: tr('Werte der Nacht'),
                footer: watch.stress
                    ? tr(
                        'Eingeordnet gegen deinen üblichen Bereich der letzten 30 Tage (ab 7 Tagen mit Werten), HRV gegen '
                        'den Normalbereich deiner Uhr. Stress vom Vortag.',
                      )
                    : tr('Eingeordnet gegen deinen üblichen Bereich der letzten 30 Tage (ab 7 Tagen mit Werten).'),
                children: [
                  for (final item in report.items) MorningReportRow(item: item),
                  if (paired) ...[
                    if (report.items.isNotEmpty) FormSection.rowDivider(),
                    ListTile(
                      title: Text(tr('HRV mit Pulssender messen')),
                      textColor: Theme.of(context).colorScheme.primary,
                      trailing: const DisclosureChevron(),
                      onTap: () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => const HrvMeasurementScreen()))
                              .then((_) => _reload()),
                    ),
                  ],
                ],
              ),
            FormSection(
              header: tr('Heute geplant'),
              children: [
                if (report.sessions.isEmpty)
                  ListTile(
                    title: Text(tr('Keine Einheit geplant.'), style: TextStyle(color: secondary)),
                  ),
                for (final session in report.sessions)
                  ListTile(
                    title: Text(session.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(session.target),
                  ),
              ],
            ),
            FormSection(
              header: tr('Schlafempfehlung'),
              children: [
                ListTile(
                  title: Text(
                    report.sleepAdvice ??
                        tr('Ab 3 Nächten mit Schlafdaten berechnet der Schlaf-Coach deine Schlafenszeit.'),
                    style: TextStyle(color: report.sleepAdvice == null ? secondary : null),
                  ),
                ),
                ListTile(
                  title: Text(tr('Schlaf-Coach')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SleepCoachScreen())),
                ),
              ],
            ),
            WakeAlarmSection(
              wake: WakeTime.fromMinutes(settings.sleep.wakeMinutes),
              tonightMinutes:
                  SleepCoach.report(
                    days: _days,
                    settings: settings.sleep,
                    goal: settings.profile.goal,
                    today: report.day,
                  )?.tonightMinutes ??
                  (settings.sleep.targetHours * 60).round(),
            ),
            if (report.missing.isNotEmpty)
              FormSection(
                header: tr('Fehlt heute'),
                footer: _missingFooter(watch),
                children: [
                  ListTile(
                    title: Text(report.missing.join(', '), style: TextStyle(color: secondary)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
