import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/routing/location_source.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import '../routes/route_parts.dart';
import '../routes/routes_screen.dart';
import '../settings/heart_rate_sensor_screen.dart';
import 'record_controller.dart';
import 'record_interval_screen.dart';
import 'record_map.dart';
import 'record_providers.dart';
import 'record_settings_screen.dart';

/// Vor dem Start: Sportart, Route oder Ziel, Puls und GPS-Stand.
class RecordReadyView extends ConsumerStatefulWidget {
  const RecordReadyView({super.key});

  @override
  ConsumerState<RecordReadyView> createState() => _RecordReadyViewState();
}

class _RecordReadyViewState extends ConsumerState<RecordReadyView> {
  final _map = MapController();
  bool _centered = false;

  /// Ziele zur Wahl; Laufdistanzen nur zu Fuß.
  static List<TrackGoal?> _goals(TrackSport sport) => [
    null,
    for (final kilometers
        in sport.isBike
            ? [
                for (final value in const [10.0, 20.0, 40.0, 60.0, 100.0]) value / 1000 * Units.splitMeters,
              ]
            : const [3.0, 5.0, 10.0, 21.0975, 42.195])
      TrackGoal.distance(kilometers * 1000),
    for (final minutes in const [20, 30, 45, 60, 90, 120]) TrackGoal.time(minutes * 60),
  ];

  static String _goalLabel(TrackGoal? goal) => switch (goal) {
    null => tr('Ohne'),
    TrackGoal(meters: final meters?) => RouteFormat.distance(meters),
    TrackGoal(:final seconds) => tr('{0} min', [seconds! ~/ 60]),
  };

  /// Sobald der Standort da ist, dorthin; mit Route bleibt sie im Bild.
  void _center(RecordController record) {
    final position = record.position;
    if (_centered || position == null || record.route != null) return;
    _centered = true;
    try {
      _map.move(latLng(position), 16);
    } on Object {
      // Karte noch nicht bereit: beim nächsten Stand.
      _centered = false;
    }
  }

  Future<void> _chooseRoute() async {
    final routes = ref.read(routeStoreProvider).openRoutes;
    final picked = await showModalBottomSheet<({PlannedRoute? route, bool plan})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => _RouteSheet(
        routes: routes,
        canPlan: ref.read(mapServicesProvider).route,
        selected: ref.read(recordProvider).route,
      ),
    );
    if (picked == null || !mounted) return;
    if (picked.plan) {
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RoutesScreen())));
      return;
    }
    ref.read(recordProvider).setRoute(picked.route);
  }

  @override
  Widget build(BuildContext context) {
    final record = ref.watch(recordProvider);
    ref.listen(recordProvider, (_, record) => _center(record));
    final monitor = ref.watch(heartRateMonitorProvider);
    final route = record.route;
    final settings = record.settings;
    final lap = settings.lapChoice(record.sport);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Aufzeichnen'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: LiquidSpacing.l),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
            child: SizedBox(
              height: 200,
              child: ClipRRect(
                borderRadius: LiquidRadii.cardAll,
                child: RecordMap(
                  // Neue Route: Ausschnitt neu bestimmen.
                  key: ValueKey(route?.id),
                  controller: _map,
                  route: route,
                  position: record.position,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.l, LiquidSpacing.page, 0),
            child: Wrap(
              spacing: LiquidSpacing.s,
              runSpacing: LiquidSpacing.s,
              children: [
                for (final sport in TrackSport.values)
                  ChoiceChip(
                    key: ValueKey('aufzeichnen:${sport.rawValue}'),
                    avatar: Icon(AppSymbols.of(sport.symbol), size: 18),
                    label: Text(sport.label),
                    selected: sport == record.sport,
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: (_) => record.setSport(sport),
                  ),
              ],
            ),
          ),
          FormSection(
            footer: route == null
                ? tr('Ohne Route läufst oder fährst du frei; die Strecke wird mitgezeichnet.')
                : tr('Mit Abbiegehinweisen und Warnung, wenn du die Route verlässt.'),
            children: [
              ListTile(
                key: const ValueKey('aufzeichnen:route'),
                leading: const Icon(Icons.route),
                title: Text(tr('Route')),
                subtitle: Text(
                  route == null ? tr('Frei') : '${route.name} · ${RouteFormat.distance(Geo.length(route.points))}',
                ),
                trailing: route == null
                    ? const DisclosureChevron()
                    : IconButton(
                        tooltip: tr('Ohne Route'),
                        icon: const Icon(Icons.close),
                        onPressed: () => record.setRoute(null),
                      ),
                onTap: () => unawaited(_chooseRoute()),
              ),
              if (route == null && record.workout == null)
                _GoalTile(goal: record.goal, goals: _goals(record.sport), label: _goalLabel, onChanged: record.setGoal),
              ListTile(
                key: const ValueKey('aufzeichnen:einheit'),
                leading: const Icon(Icons.timer_outlined),
                title: Text(tr('Intervalle')),
                subtitle: Text(switch (record.workout) {
                  null => tr('Ohne'),
                  final workout => [
                    if (!workout.summary.contains(workout.name)) workout.name,
                    workout.summary,
                  ].join('\n'),
                }),
                trailing: record.workout == null
                    ? const DisclosureChevron()
                    : IconButton(
                        tooltip: tr('Ohne Intervalle'),
                        icon: const Icon(Icons.close),
                        onPressed: () => record.setWorkout(null),
                      ),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordIntervalScreen())),
                ),
              ),
              if (record.sport.usesPace && record.workout == null)
                ListTile(
                  key: const ValueKey('aufzeichnen:pace'),
                  leading: const Icon(Icons.speed),
                  title: Text(tr('Zielpace')),
                  subtitle: Text(
                    record.pace == null
                        ? tr('Ohne')
                        : tr('{0}, mit Ansage bei Abweichung', [TrackPaceChoice.label(record.pace)]),
                  ),
                  trailing: record.pace == null
                      ? const DisclosureChevron()
                      : IconButton(
                          tooltip: tr('Ohne Zielpace'),
                          icon: const Icon(Icons.close),
                          onPressed: () => record.setPace(null),
                        ),
                  onTap: () async {
                    final picked = await pickPace(context, record.pace);
                    if (picked != null) record.setPace(picked);
                  },
                ),
            ],
          ),
          FormSection(
            children: [
              ListTile(
                key: const ValueKey('aufzeichnen:puls'),
                leading: const Icon(Icons.favorite_border),
                title: Text(tr('Puls')),
                subtitle: Text(switch (monitor) {
                  _ when monitor.paired == null => tr('Pulsgurt oder Uhr koppeln (freiwillig)'),
                  _ when monitor.beatsPerMinute != null => '${monitor.beatsPerMinute} bpm · ${monitor.paired!.name}',
                  _ => tr('{0}: wird gesucht …', [monitor.paired!.name]),
                }),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HeartRateSensorScreen())),
                ),
              ),
              ListTile(
                key: const ValueKey('aufzeichnen:einstellungen'),
                leading: const Icon(Icons.tune),
                title: Text(tr('Runden und Ansagen')),
                subtitle: Text(
                  [
                    if (record.workout != null)
                      tr('Runden nach den Intervallen')
                    else
                      lap == 0 ? tr('Runden von Hand') : tr('Runde alle {0}', [TrackFormat.lapLength(lap)]),
                    settings.voice ? tr('mit Ansage') : tr('ohne Ansage'),
                    if (settings.autoPause && record.workout == null) tr('automatische Pause'),
                  ].join(' · '),
                ),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecordSettingsScreen())),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.s, LiquidSpacing.page, LiquidSpacing.s),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: LiquidSpacing.s,
            children: [
              RecordSignalNotice(record: record),
              FilledButton.icon(
                key: const ValueKey('aufzeichnen:start'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                onPressed: (record.problem?.canOpenSettings ?? false) ? null : record.launch,
                icon: Icon(record.countdown == null ? Icons.play_arrow : Icons.close),
                label: Text(
                  record.countdown == null
                      ? tr('{0} starten', [record.sport.title])
                      : tr('Start in {0} – abbrechen', [record.countdown]),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stand der Ortung: gut, schwach, sucht noch oder ein Problem mit Ausweg.
class RecordSignalNotice extends StatelessWidget {
  const RecordSignalNotice({super.key, required this.record});

  final RecordController record;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final problem = record.problem;
    final settings = problem?.canOpenSettings ?? !record.precise;
    final (IconData icon, Color color, String text) = switch (record.signal) {
      _ when problem != null => (Icons.location_off, colors.alert, problem.message),
      _ when !record.precise => (
        Icons.location_disabled,
        colors.caution,
        tr('Nur ungefährer Standort erlaubt. Schalte „Genauer Standort“ ein, sonst stimmt die Strecke nicht.'),
      ),
      TrackSignal.good => (Icons.gps_fixed, colors.good, tr('GPS gut – es kann losgehen.')),
      TrackSignal.weak => (
        Icons.gps_not_fixed,
        colors.caution,
        tr('GPS schwach. Unter freiem Himmel wird es genauer.'),
      ),
      TrackSignal.none => (
        Icons.gps_not_fixed,
        AppColors.muted(context),
        tr('GPS wird gesucht … Du kannst trotzdem starten.'),
      ),
    };
    final label = settings ? tr('Einstellungen') : tr('Erneut versuchen');
    final action = settings
        ? TextButton(onPressed: () => unawaited(DeviceLocationSource.openSettings()), child: Text(label))
        : problem == null
        ? null
        : TextButton(onPressed: record.retryLocation, child: Text(label));
    final style = AppText.callout(context);
    return Semantics(
      liveRegion: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final besideIcon = constraints.maxWidth - _iconSize - LiquidSpacing.s;
          final actionWidth = action == null
              ? 0.0
              : textWidth(context, label, Theme.of(context).textTheme.labelLarge) + _buttonPadding + LiquidSpacing.s;
          final below =
              action != null &&
              (hasLargeText(context) || widestWordWidth(context, text, style) + 1 > besideIcon - actionWidth);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Row(
                spacing: LiquidSpacing.s,
                children: [
                  Icon(icon, color: color, size: _iconSize),
                  Expanded(child: WholeWordsText(text, style: style)),
                  if (!below) ?action,
                ],
              ),
              if (below) action,
            ],
          );
        },
      ),
    );
  }

  static const _iconSize = 20.0;
  static const _buttonPadding = 24.0;
}

/// Ziel mit „Ohne“ als Wahl ([MenuPickerTile] kennt kein `null`).
class _GoalTile extends StatelessWidget {
  const _GoalTile({required this.goal, required this.goals, required this.label, required this.onChanged});

  final TrackGoal? goal;
  final List<TrackGoal?> goals;
  final String Function(TrackGoal? goal) label;
  final ValueChanged<TrackGoal?> onChanged;

  @override
  Widget build(BuildContext context) => MenuPickerTile<(TrackGoal?,)>(
    key: const ValueKey('aufzeichnen:ziel'),
    title: tr('Ziel'),
    value: (goal,),
    values: [for (final goal in goals) (goal,)],
    label: (value) => label(value.$1),
    onChanged: (value) => onChanged(value.$1),
    detail: goal == null ? null : tr('Ansage bei der Hälfte und am Ziel'),
  );
}

class _RouteSheet extends StatelessWidget {
  const _RouteSheet({required this.routes, required this.canPlan, required this.selected});

  final List<PlannedRoute> routes;
  final bool canPlan;
  final PlannedRoute? selected;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.gesture),
            title: Text(tr('Frei, ohne Route')),
            trailing: selected == null ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(context).pop((route: null, plan: false)),
          ),
          for (final route in routes)
            ListTile(
              leading: Icon(AppSymbols.of(TrackSport.ofRoute(route.discipline).symbol)),
              title: Text(route.name),
              subtitle: Text('${RouteFormat.distance(Geo.length(route.points))} · ${route.discipline.label}'),
              trailing: selected?.id == route.id ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop((route: route, plan: false)),
            ),
          ListTile(
            leading: const Icon(Icons.add_location_alt_outlined),
            title: Text(
              !canPlan
                  ? tr('Route laden oder zeichnen')
                  : routes.isEmpty
                  ? tr('Noch keine Route – jetzt planen')
                  : tr('Neue Route planen'),
            ),
            onTap: () => Navigator.of(context).pop((route: null, plan: true)),
          ),
        ],
      ),
    ),
  );
}
