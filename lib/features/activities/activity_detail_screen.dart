import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../data/repositories/gym_repository.dart';
import '../../data/storage.dart';
import '../../services/garmin/activity_stores.dart';
import '../../services/garmin/garmin_sync_service.dart';
import '../../services/providers.dart';
import '../../services/routing/exploration_import.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/route_map.dart';
import '../../ui/series_chart.dart';
import '../../ui/tokens.dart';
import '../gear/activity_gear_section.dart';
import '../gym/gym_screen.dart';
import '../gym/workout_parts.dart' show exerciseSetValues;
import '../routes/route_parts.dart' show BaseTiles, tileAttribution;
import '../social/social_views.dart';
import 'activity_note_section.dart';
import 'activity_parts.dart';

/// Alle Details einer Aktivität wie in Garmin Connect: Übersicht, Karte, Verlauf, Runden, Abschnitte und alle
/// Kennzahlen. Fehlendes holt die Seite beim Öffnen von Garmin (Details und FIT-Datei); die Datei bleibt im Cache
/// (Port von `ActivityDetailView`).
class ActivityDetailScreen extends ConsumerStatefulWidget {
  const ActivityDetailScreen({super.key, required this.activity});

  final GarminActivity activity;

  @override
  ConsumerState<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends ConsumerState<ActivityDetailScreen> {
  GarminActivity? _detailed;
  FitActivity? _fit;
  ActivityReport? _report;
  bool _loading = false;
  String? _problem;

  GarminActivity get _current => _detailed ?? widget.activity;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final base = widget.activity;
    final sync = ref.read(garminSyncServiceProvider);
    final model = ref.read(appModelProvider);
    final health = ref.read(healthImportServiceProvider);
    final client = ref.read(garminClientProvider);
    final activities = ref.read(activityRepositoryProvider);
    final exploration = ref.read(explorationImportProvider);
    void store(GarminActivity activity) => _storeReport(activity, sync.reportStore, exploration);
    setState(() => _loading = true);
    try {
      // Bericht vom letzten Abruf und Datei aus dem Cache sofort anzeigen.
      _report = sync.reportStore.report(base.id);
      if (sync.reportStore.cachedFile(base.id) case final data?) {
        _fit = await _decode(data);
        store(base);
      }
      if (mounted) setState(() {});
      // Workouts aus Apple Health / Health Connect (negative ID): Verlauf und Strecke vom Gerät.
      if (base.id < 0) {
        if (!model.isDemo) {
          final recording = await health.recording(base.id, around: base.day);
          if (recording != null) {
            _fit = recording;
            store(base);
          }
        }
        return;
      }
      if (!client.isConfigured || model.isDemo) return;
      try {
        final json = await client.json(GarminEndpoint.activity(base.id));
        final detailed = GarminActivityParser.detail(json, base);
        _detailed = detailed;
        await activities.upsert(detailed);
      } on Object {
        // Details bleiben aus der Liste.
      }
      if (_fit != null) return;
      try {
        final data = await client.data(GarminEndpoint.activityFile(base.id));
        _fit = await _decode(data);
        sync.reportStore.cacheFile(data, id: base.id);
        store(_detailed ?? base);
      } on Object {
        _problem = tr(
          'Der Verlauf (FIT-Datei) konnte gerade nicht geladen werden. Die Übersicht stammt aus der Aktivitätsliste.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static Future<FitActivity?> _decode(List<int> data) async {
    try {
      return await GarminSyncService.decodeFit(data is Uint8List ? data : Uint8List.fromList(data));
    } on Object {
      return null;
    }
  }

  /// Bericht aus der geladenen Datei erzeugen und speichern (auch für ältere Aktivitäten außerhalb des Abrufs).
  void _storeReport(GarminActivity activity, ActivityReportStore reports, ExplorationImport exploration) {
    // Gebiete (optional): Strecke einmalig in die Erkundung übernehmen.
    if (_fit case final fit?) unawaited(_explore(activity, fit, exploration));
    final fit = _fit;
    if (fit == null || _report?.version == ActivityReport.currentVersion) return;
    final built = ActivityReportBuilder.build(activity, fit);
    _report = built;
    reports.store(built, today: CalendarDay.today());
  }

  Future<void> _explore(GarminActivity activity, FitActivity fit, ExplorationImport exploration) async {
    try {
      final gain = await exploration.record(activity, fit);
      if (gain == null || !mounted) return;
      if (gain.territory != null || gain.newTiles > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              gain.territory != null
                  ? tr('Neues Gebiet erobert: {0} km²', [GermanFormat.decimal(gain.territory!.areaSquareMeters / 1e6)])
                  : tr('{0} neue Kacheln erkundet', [gain.newTiles]),
            ),
          ),
        );
      }
    } on Object {
      // Erkundung ist optional – Fehler stören die Detailseite nicht.
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return Scaffold(
      appBar: AppBar(
        title: Text(current.name ?? tr('Aktivität')),
        actions: [
          IconButton(
            tooltip: tr('Mit Freunden teilen'),
            icon: const Icon(Icons.people_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => ShareWithFriendsScreen(
                  content: ShareWorkout(
                    WorkoutShare.activity(current)
                      ..detail = WorkoutDetail.activityDetail(current, report: _report, fit: _fit),
                  ),
                  localKeys: ['a${current.id}'],
                ),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          ActivityDetailContent(
            activity: current,
            report: _report,
            fit: _fit,
            effort: ref.watch(coachSettingsProvider).efforts['${current.id}'],
            loading: _loading,
            afterHeader: [
              ActivityNoteSection(activityID: current.id),
              ActivityGearSection(activity: current),
              if (current.sport == ActivitySport.strength) _LinkedGymSection(activity: current),
            ],
          ),
          if (_problem case final problem?)
            FormSection(
              children: [
                ListTile(
                  title: Text(
                    problem,
                    style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Inhalt der Detailseite: Übersicht, Auswertung, Karte, Verlauf, Runden, Abschnitte und alle Kennzahlen. Dieselbe
/// Darstellung für eigene Aktivitäten und für Trainings, die Freunde mit allen Werten geteilt haben.
class ActivityDetailContent extends StatelessWidget {
  const ActivityDetailContent({
    super.key,
    required this.activity,
    this.report,
    this.fit,
    this.route,
    this.effort,
    this.loading = false,
    this.afterHeader = const [],
    this.showsMissing = true,
  });

  final GarminActivity activity;
  final ActivityReport? report;

  /// Datei der Uhr; ohne sie kommen Verlauf und Runden aus [report].
  final FitActivity? fit;

  /// Strecke; ohne Angabe aus [fit].
  final List<({double latitude, double longitude})>? route;

  /// Eigene Anstrengung (1–10).
  final int? effort;
  final bool loading;

  /// Unter der Übersicht, z. B. die Sätze einer Krafteinheit.
  final List<Widget> afterHeader;

  /// Hinweise auf fehlende Werte – nur bei eigenen Aktivitäten sinnvoll.
  final bool showsMissing;

  @override
  Widget build(BuildContext context) {
    final fit = this.fit;
    final report = this.report;
    final sport = activity.sport;
    final sections = ActivityDetails.sections(activity);
    final route =
        this.route ?? (fit == null ? const <({double latitude, double longitude})>[] : ActivityDetails.route(fit));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(activity: activity, overview: sections.firstOrNull?.rows ?? const [], effort: effort),
        ...afterHeader,
        if (report != null) _FindingsSection(report: report),
        if (route.length > 1)
          FormSection(
            children: [
              Consumer(
                builder: (context, ref, _) => ref.watch(editionProvider).usesPublicOsmTiles
                    ? RouteMap(route: route)
                    : RouteMap(route: route, tiles: const BaseTiles(), attribution: tileAttribution(ref)),
              ),
            ],
          ),
        if (fit != null) ...[
          _ChartsSection(
            samples: ActivityDetails.samples(fit, sport),
            sport: sport,
            byDistance: fit.records.any((record) => (record.distance ?? 0) > 0),
          ),
          if (fit.laps.length > 1) _LapsSection(laps: fit.laps, sport: sport),
        ] else if (report != null) ...[
          // Datei der Uhr nicht (mehr) da: Verlauf und Runden aus dem gespeicherten Bericht.
          _ChartsSection(samples: report.samples, sport: sport, byDistance: report.byDistance),
          if (report.laps.length > 1) _LapsSection(laps: report.laps, sport: sport),
        ] else if (loading)
          FormSection(
            children: [
              ListTile(
                leading: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                title: Text(tr('Verlauf wird geladen …')),
              ),
            ],
          ),
        if (report != null && report.splits.length > 1) _SplitsSection(report: report, sport: sport),
        for (final section in sections.skip(1))
          FormSection(
            header: section.title,
            children: [for (final row in section.rows) LabeledRow(label: row.label, value: row.value)],
          ),
        if (showsMissing) MissingDataSection(notes: ActivityFeed.missing(activity)),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.activity, required this.overview, this.effort});

  final GarminActivity activity;
  final List<DetailRow> overview;
  final int? effort;

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final effort = this.effort;
    final start = activity.startLocal;
    final shares = ActivityFeed.zoneShares(activity);
    return FormSection(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              if (activity.day case final day?)
                Text(
                  [
                    formatDay(day),
                    if (start != null && start.length >= 16)
                      tr('{0} Uhr', [
                        GermanFormat.clock(
                          int.parse(start.substring(11, 13)),
                          int.parse(start.substring(14, 16)),
                          padded: true,
                        ),
                      ]),
                    ?activity.locationName,
                  ].join(' · '),
                  style: TextStyle(color: secondary),
                ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FeedBadges(
                    sources: [ActivitySource.ofActivity(activity)],
                    intensity: SessionKind.of(activity),
                    parallel: !activity.counts,
                  ),
                  if (effort != null)
                    Text(
                      tr('Anstrengung {0}/10', [effort]),
                      style: AppText.caption(context).copyWith(fontWeight: FontWeight.w600, color: secondary),
                    ),
                ],
              ),
              Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  for (final row in overview)
                    SizedBox(
                      width: hasLargeText(context) ? 260 : math.max(100, MediaQuery.textScalerOf(context).scale(100)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              row.value,
                              style: AppText.headline(context).copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          WholeWordsText(row.label, style: AppText.caption(context).copyWith(color: secondary)),
                        ],
                      ),
                    ),
                ],
              ),
              if (shares != null) ZoneShareBar(shares: shares),
            ],
          ),
        ),
      ],
    );
  }
}

/// Aussagen der Regeln zu dieser Einheit (Tempo-Einteilung, Puls-Drift, Intervalle, Standzeit).
class _FindingsSection extends StatelessWidget {
  const _FindingsSection({required this.report});

  final ActivityReport report;

  @override
  Widget build(BuildContext context) {
    final findings = ActivityFindings.findings(report);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Auswertung'),
      footer: tr('Aus der Aufzeichnung der Uhr berechnet – feste Regeln, keine KI.'),
      children: [
        if (findings.isEmpty)
          ListTile(
            title: Text(
              tr('Für diese Einheit gibt es keine besonderen Auffälligkeiten.'),
              style: TextStyle(color: secondary),
            ),
          ),
        for (final finding in findings)
          ListTile(
            leading: switch (finding.tone) {
              FindingTone.good => Icon(Icons.check_circle, color: AppColors.of(context).good),
              FindingTone.attention => Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
              FindingTone.neutral => Icon(Icons.info_outline, color: secondary),
            },
            title: Text(finding.text),
          ),
      ],
    );
  }
}

/// Diagrammreihen aus dem Verlauf; nur Reihen mit mindestens zwei Punkten. Geglättet mit glatten Achsen
/// (`SeriesChart`, Wunsch vom 21.12.2026).
class _ChartsSection extends StatelessWidget {
  const _ChartsSection({required this.samples, required this.sport, required this.byDistance});

  final List<DetailSample> samples;
  final ActivitySport sport;
  final bool byDistance;

  @override
  Widget build(BuildContext context) {
    final (paceTitle, paceUnit) = switch (sport) {
      ActivitySport.run => (tr('Pace (min/km)'), ''),
      ActivitySport.swim => (tr('Pace (min/100 m)'), ''),
      _ => (tr('Geschwindigkeit (km/h)'), 'km/h'),
    };
    List<SeriesPoint> points(double? Function(DetailSample sample) value) => [
      for (final sample in samples)
        if (value(sample) case final y?) (x: sample.x, y: y),
    ];
    final paceReversed = sport == ActivitySport.run || sport == ActivitySport.swim;
    final series = [
      (
        tr('Herzfrequenz (bpm)'),
        'bpm',
        AppColors.of(context).alert,
        points((sample) => sample.heartRate),
        false,
        false,
      ),
      (
        paceTitle,
        paceUnit,
        AppColors.of(context).info,
        points(
          (sample) => switch (sample.pace) {
            final pace? when sport == ActivitySport.run => Units.fromPace(pace),
            final pace => pace,
          },
        ),
        paceReversed,
        false,
      ),
      (tr('Höhe (m)'), 'm', AppColors.of(context).good, points((sample) => sample.altitude), false, false),
      (
        sport == ActivitySport.bike ? tr('Trittfrequenz (U/min)') : tr('Kadenz (spm)'),
        sport == ActivitySport.bike ? tr('U/min') : 'spm',
        AppPalette.purple,
        points((sample) => sample.cadence),
        false,
        true,
      ),
      (tr('Leistung (W)'), 'W', AppColors.of(context).caution, points((sample) => sample.power), false, true),
    ].where((item) => item.$4.length > 1).toList();
    if (series.isEmpty) return const SizedBox.shrink();
    final unit = byDistance ? 'km' : 'min';
    return FormSection(
      header: tr('Verlauf'),
      children: [
        for (final (title, valueUnit, color, spots, reversed, includesZero) in series)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
            child: SeriesChart(
              title: title,
              points: spots,
              color: color,
              xUnit: unit,
              unit: valueUnit,
              reversed: reversed,
              seconds: reversed,
              includesZero: includesZero,
              showsAverage: title != tr('Höhe (m)'),
            ),
          ),
      ],
    );
  }
}

/// Abschnitte fester Länge (Laufen 1 km, Rad 5 km, Schwimmen 100 m) mit Balken für das Tempo.
class _SplitsSection extends StatelessWidget {
  const _SplitsSection({required this.report, required this.sport});

  final ActivityReport report;
  final ActivitySport sport;

  @override
  Widget build(BuildContext context) {
    final speeds = [for (final split in report.splits) split.speed];
    final fastest = speeds.isEmpty ? 1.0 : speeds.reduce((a, b) => a > b ? a : b);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final tint = Theme.of(context).colorScheme.primary.withValues(alpha: 0.7);
    return FormSection(
      header: ActivityFindings.splitTitle(report.splitMeters),
      children: [
        for (final split in report.splits)
          Semantics(
            label: tr(
              'Abschnitt {0}: {1}'
              '{2}',
              [
                split.index,
                ActivityDetails.speed(split.speed, sport),
                split.averageHeartRate == null ? '' : tr(', Puls {0}', [split.averageHeartRate!.round()]),
              ],
            ),
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                spacing: 8,
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '${split.index}',
                      textAlign: TextAlign.end,
                      style: AppText.caption(context).copyWith(color: secondary),
                    ),
                  ),
                  SizedBox(
                    width: 84,
                    child: Text(ActivityDetails.speed(split.speed, sport), style: AppText.caption(context)),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 8,
                          width: (constraints.maxWidth * (fastest > 0 ? split.speed / fastest : 0)).clamp(
                            4,
                            constraints.maxWidth,
                          ),
                          decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(4)),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      split.averageHeartRate == null ? '' : '${split.averageHeartRate!.round()} ♥',
                      textAlign: TextAlign.end,
                      style: AppText.caption(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _LapsSection extends StatelessWidget {
  const _LapsSection({required this.laps, required this.sport});

  final List<FitLap> laps;
  final ActivitySport sport;

  static double? lapSpeed(FitLap lap) {
    if (lap.averageSpeed case final speed? when speed > 0) return speed;
    final distance = lap.distanceMeters;
    final seconds = lap.timerSeconds;
    if (distance == null || seconds == null || seconds <= 0) return null;
    return distance / seconds;
  }

  @override
  Widget build(BuildContext context) {
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    String whole(double? value, [String suffix = '']) => value == null ? '–' : '${value.toInt()}$suffix';
    final headers = [
      '#',
      tr('Distanz'),
      tr('Zeit'),
      if (sport == ActivitySport.run || sport == ActivitySport.swim) tr('Pace') else Units.speedUnit,
      tr('Ø HF'),
      tr('Max HF'),
      tr('Anstieg'),
      tr('Kadenz'),
      tr('Leistung'),
    ];
    return FormSection(
      header: tr('Runden'),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: DataTable(
            columnSpacing: 14,
            headingRowHeight: 28,
            dataRowMinHeight: 24,
            dataRowMaxHeight: 28,
            headingTextStyle: AppText.caption(context).copyWith(fontWeight: FontWeight.w600, color: secondary),
            dataTextStyle: AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurface),
            columns: [for (final header in headers) DataColumn(label: Text(header), numeric: true)],
            rows: [
              for (final (index, lap) in laps.indexed)
                DataRow(
                  cells: [
                    DataCell(Text('${index + 1}')),
                    DataCell(
                      Text(lap.distanceMeters == null ? '–' : ActivityDetails.distance(lap.distanceMeters!, sport)),
                    ),
                    DataCell(Text(lap.timerSeconds == null ? '–' : ActivityDetails.duration(lap.timerSeconds!))),
                    DataCell(Text(lapSpeed(lap) == null ? '–' : ActivityDetails.speed(lapSpeed(lap)!, sport))),
                    DataCell(Text(whole(lap.averageHeartRate))),
                    DataCell(Text(whole(lap.maxHeartRate))),
                    DataCell(Text(lap.ascentMeters == null ? '–' : Units.elevation(lap.ascentMeters!.toInt()))),
                    DataCell(
                      Text(
                        whole(
                          lap.averageCadence == null
                              ? null
                              : (sport == ActivitySport.run ? lap.averageCadence! * 2 : lap.averageCadence!),
                        ),
                      ),
                    ),
                    DataCell(Text(whole(lap.averagePower, ' W'))),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Krafttraining der Uhr plus Einheit der App: dieselbe Einheit, also beides an einem Ort. Zuordnung über die
/// gespeicherte Verbindung, sonst über die Startzeit.
class _LinkedGymSection extends ConsumerStatefulWidget {
  const _LinkedGymSection({required this.activity});

  final GarminActivity activity;

  @override
  ConsumerState<_LinkedGymSection> createState() => _LinkedGymSectionState();
}

class _LinkedGymSectionState extends ConsumerState<_LinkedGymSection> {
  StoredGymSession? _record;

  @override
  void initState() {
    super.initState();
    unawaited(_find());
  }

  Future<void> _find() async {
    final records = await ref.read(gymRepositoryProvider).all();
    final activity = widget.activity;
    final linked = records.where((record) => record.session.garmin?.activityID == activity.id).firstOrNull;
    final start = activityStart(activity);
    final byTime = start == null
        ? null
        : records.where((record) {
            final session = record.session;
            return session.garmin?.activityID == null &&
                session.start.difference(start).abs() <= GarminStrengthSync.matchWindow &&
                session.day == activity.day;
          }).firstOrNull;
    if (mounted) setState(() => _record = linked ?? byTime);
  }

  @override
  Widget build(BuildContext context) {
    final record = _record;
    if (record == null) return const SizedBox.shrink();
    final session = record.session;
    final settings = ref.watch(coachSettingsProvider).gym;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return FormSection(
      header: tr('Sätze aus der App · {0}', [tr(session.title)]),
      footer: session.garmin?.status == GarminLinkStatus.enriched
          ? tr('Die Sätze stehen auch in Garmin Connect in dieser Aktivität.')
          : tr('Dieselbe Einheit – Kalorien und Puls kommen von der Uhr, die Sätze aus der App. Es zählt nur einmal.'),
      children: [
        for (final exercise in session.exercises)
          if (exercise.loggedSets.isNotEmpty)
            ListTile(
              dense: true,
              title: Text(tr(exercise.name), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(
                [for (final set in exercise.loggedSets) exerciseSetValues(set, of: exercise, settings: settings)]
                    .join(' · '),
                style: TextStyle(color: secondary),
              ),
            ),
        ListTile(
          title: Text(tr('Einheit in der App öffnen')),
          trailing: const DisclosureChevron(),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionDetailScreen(record: record))),
        ),
      ],
    );
  }
}
