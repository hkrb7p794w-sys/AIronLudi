import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/fuel/fuel_store.dart';
import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_fuel_views.dart';
import 'indoor_pacing_views.dart';
import 'indoor_providers.dart';
import 'indoor_record_views.dart';
import 'indoor_ride_controller.dart';
import 'indoor_route_part_views.dart';
import 'indoor_route_views.dart';
import 'indoor_shared_routes.dart';
import 'indoor_workout_views.dart';
import 'squad_event_views.dart';

/// Was „Losfahren“ an AIronQuads gibt: Strecke (ab dem Startpunkt, ggf. gekürzt), Wind, Grenze der Fahrt, die Strecke
/// zum Weiterfahren danach (`onward`, nur mit „Am Ziel weiterfahren“), ein
/// Workout (im ERG oder in der Simulation) oder ein Rennplan (Plan-Watt als Ziel oder im ERG), der Verpflegungsplan,
/// ob gegen die Bestzeit gefahren wird (Ghost) und ob daraus ein Squad mit Freunden werden soll („Mit Freunden
/// fahren“), auf Wunsch als Event mit fester Startzeit („Als Event planen“); dazu die gespeicherte Strecke mit
/// Startpunkt (zum späteren Weiterfahren) und ob es nach dem Workout weitergeht.
typedef RouteRide = ({
  IndoorRoute route,
  RideWind wind,
  RideLimit limit,
  IndoorRoute? onward,
  TrainerWorkout? workout,
  bool erg,
  PacingPlan? pacing,
  bool pacingErg,
  FuelPlan? fuel,
  bool ghost,
  bool squad,
  SquadEventPlan? event,
  RouteOrigin? origin,
  bool afterWorkout,
});

/// Vorschau einer Strecke: Karte, Höhenprofil, Glättung, Höhen aus dem Geländemodell, Wind und Steigungsgefühl;
/// „Losfahren“ gibt sie an AIronQuads zurück.
class IndoorRouteDetailScreen extends ConsumerStatefulWidget {
  const IndoorRouteDetailScreen({super.key, required this.saved, this.resume});

  final SavedIndoorRoute saved;

  /// Angefangene Fahrt, die hier weitergehen soll: Startpunkt und Rest sind schon gewählt.
  final RouteProgress? resume;

  @override
  ConsumerState<IndoorRouteDetailScreen> createState() => _IndoorRouteDetailScreenState();
}

class _IndoorRouteDetailScreenState extends ConsumerState<IndoorRouteDetailScreen> {
  late final SettingsStore _settings = ref.read(settingsStoreProvider);
  late SavedIndoorRoute _saved = widget.saved;
  late int _smoothing = (_settings.intValue(SettingsKeys.trainerSmoothing) ?? RouteSmoothing.defaultLevel).clamp(
    0,
    RouteSmoothing.maxLevel,
  );
  late Future<IndoorRoute> _route = _load();
  late WindSetting _wind = WindSetting.fromJson(_settings.json(SettingsKeys.trainerWind));

  /// Wind am Start aus der Vorhersage (nur bei [WindMode.weather]); `null` = noch nicht gefragt.
  Future<RideWind?>? _weather;

  /// Wie weit: ganze Strecke, Kilometer ab einem Startpunkt oder Zeit.
  late RideGoal _goal = widget.resume?.goal ?? const RideGoal.whole();

  /// Eigenes Workout auf der Strecke (`null` = ohne) und ob der Trainer dessen Watt hält (ERG).
  String? _workoutId;
  bool _erg = true;
  late bool _afterWorkout =
      !_settings.contains(SettingsKeys.trainerAfterWorkout) || _settings.boolValue(SettingsKeys.trainerAfterWorkout);

  /// Rennplan (nur ohne Workout): Zielintensität (`null` = Vorschlag nach der Länge) und ob der Trainer die Plan-Watt
  /// hält; der Plan der Vorschau ist zwischengespeichert, weil er auf langen Strecken etwas Zeit kostet.
  bool _pacing = false;
  double? _pacingIntensity;
  bool _pacingErg = false;
  ({IndoorRoute route, RideGoal goal, double intensity, RideWind wind, PacingPlan plan})? _pacingCache;

  /// Wind aus der Vorhersage, sobald sie da ist (für den Rennplan).
  RideWind? _weatherWind;

  /// Verpflegung planen (Fuel Planner) und gewählte Intensität (`null` = aus dem Workout).
  late bool _fuel = _settings.boolValue(SettingsKeys.trainerFuel);
  late bool _onward = _settings.boolValue(SettingsKeys.trainerOnward);
  FuelIntensity? _fuelIntensity;

  /// Gegen die Bestzeit fahren; Schlüssel der Bestzeiten zur gewählten Strecke und Grenze (zwischengespeichert, weil
  /// die Prüfsumme der Strecke bei langen Strecken Zeit kostet).
  bool _ghost = true;
  ({IndoorRoute route, RideGoal goal, String key})? _recordKey;

  /// Fortschritt beim Laden der Höhen (0–1); `null` = lädt nicht.
  double? _terrain;
  String? _terrainError;

  /// „Nur für mich“ wird gerade umgestellt; Fehler dabei.
  bool _sharing = false;
  String? _sharingError;

  Future<IndoorRoute> _load() => ref.read(indoorRouteStoreProvider).load(_saved, smoothing: _smoothing);

  void _setSmoothing(int level) {
    if (level == _smoothing) return;
    unawaited(_settings.setInt(SettingsKeys.trainerSmoothing, level));
    setState(() {
      _smoothing = level;
      _route = _load();
    });
  }

  Future<void> _fillHeights() async {
    setState(() {
      _terrain = 0;
      _terrainError = null;
    });
    try {
      final saved = await ref
          .read(indoorRouteStoreProvider)
          .fillHeights(
            _saved,
            ref.read(routingBackendProvider).elevations,
            onProgress: (share) {
              if (mounted) setState(() => _terrain = share);
            },
          );
      ref.invalidate(indoorRoutesProvider);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _route = _load();
      });
      // Mit Höhen lässt sich die Strecke jetzt teilen.
      unawaited(_shareNow());
    } on Object {
      if (mounted) {
        setState(
          () => _terrainError = tr(
            'Die Höhendaten sind gerade nicht erreichbar. Prüfe die Verbindung und versuche es '
            'gleich noch einmal.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _terrain = null);
    }
  }

  void _setWind(WindSetting wind) {
    if (wind == _wind) return;
    unawaited(_settings.setJson(SettingsKeys.trainerWind, wind.toJson()));
    setState(() {
      _wind = wind;
      if (wind.mode != WindMode.weather) _weather = null;
    });
  }

  /// Wind am Start, heute um diese Uhrzeit (Ortszeit der Strecke).
  Future<RideWind?> _forecast(IndoorRoute route) async {
    final now = DateTime.now();
    final hours = await ref.read(weatherSourceProvider).forecast(route.points.first.geo, CalendarDay.fromDate(now));
    return RideWind.fromForecast(hours, now);
  }

  /// Startzeit und Sichtbarkeit wählen, dann wie „Mit Freunden fahren“ in den Wartebereich.
  Future<void> _planEvent(IndoorRoute route) async {
    final plan = await showSquadEventSheet(context, title: route.title, clock: ref.read(squadProvider).now);
    if (plan != null && mounted) await _start(route, squad: true, event: plan);
  }

  Future<void> _start(IndoorRoute route, {bool squad = false, SquadEventPlan? event}) async {
    var wind = RideWind.calm;
    switch (_wind.mode) {
      case WindMode.off:
        break;
      case WindMode.manual:
        wind = _wind.manual;
      case WindMode.weather:
        try {
          wind = await _weather ?? RideWind.calm;
        } on Object {
          // Ohne Wetter geht es ohne Wind los (steht schon unter „Wind“).
        }
    }
    final plan = _goal.plan(route);
    final workout = _workout();
    final pacing = workout == null && _pacing ? _pacingPlan(route, wind) : null;
    final fuel = _fuel
        ? rideFuelPlan(
            ref,
            route: plan.route,
            limit: plan.limit,
            workout: workout,
            pacing: pacing,
            intensity: _fuelIntensity,
            workoutEnds: !_afterWorkout,
          )
        : null;
    if (mounted) {
      Navigator.of(context).pop<RouteRide>((
        route: plan.route,
        wind: wind,
        limit: plan.limit,
        onward: _onward ? _goal.onward(route) : null,
        workout: workout,
        erg: _erg,
        pacing: pacing,
        pacingErg: _pacingErg,
        fuel: fuel,
        ghost: _ghost,
        squad: squad,
        event: event,
        origin: RouteOrigin.at(
          route,
          id: _saved.id,
          title: _saved.title,
          wanted: _goal.startOn(route),
          progress: ref.read(routeProgressProvider).where((entry) => entry.id == _saved.id).firstOrNull,
        ),
        afterWorkout: _afterWorkout,
      ));
    }
  }

  /// Wind für die Vorschau des Rennplans: von Hand, aus der Vorhersage (sobald da) oder ohne.
  RideWind _previewWind() => switch (_wind.mode) {
    WindMode.off => RideWind.calm,
    WindMode.manual => _wind.manual,
    WindMode.weather => _weatherWind ?? RideWind.calm,
  };

  /// Rennplan für die Strecke mit dem gewählten Ziel, der Intensität und [wind].
  PacingPlan _pacingPlan(IndoorRoute route, RideWind wind) {
    final part = _goal.plan(route);
    final intensity = _pacingIntensity ?? RacePacing.suggestedIntensity(part.limit.meters ?? part.route.length);
    final cached = _pacingCache;
    if (cached != null &&
        identical(cached.route, route) &&
        cached.goal == _goal &&
        cached.intensity == intensity &&
        cached.wind == wind) {
      return cached.plan;
    }
    final plan = RacePacing.plan(
      route: part.route,
      limit: part.limit,
      ftp: ref.read(indoorFtpProvider) ?? IndoorRoutePacingSection.fallbackFtp,
      intensity: intensity,
      setup: ref.read(indoorSetupProvider),
      wind: wind,
    );
    _pacingCache = (route: route, goal: _goal, intensity: intensity, wind: wind, plan: plan);
    return plan;
  }

  /// Gewähltes eigenes Workout für den Trainer (mit FTP und Pulszonen); `null` ohne.
  TrainerWorkout? _workout() {
    final custom = ref.read(customWorkoutsProvider).where((workout) => workout.id == _workoutId).firstOrNull;
    return custom == null ? null : ref.read(customTrainerWorkoutProvider)(custom);
  }

  void _setFuel(bool value) {
    setState(() => _fuel = value);
    unawaited(_settings.setBool(SettingsKeys.trainerFuel, value));
  }

  Future<void> _shareNow() async {
    await shareOwnRoutes(ref);
    if (!mounted) return;
    final fresh = (await ref.read(indoorRouteStoreProvider).list()).where((route) => route.id == _saved.id);
    if (fresh.firstOrNull case final saved? when mounted) setState(() => _saved = saved);
  }

  Future<void> _setPrivate(bool private) async {
    setState(() {
      _sharing = true;
      _sharingError = null;
    });
    try {
      final saved = await ref.read(sharedRouteServiceProvider).setPrivate(_saved, private: private);
      ref
        ..invalidate(indoorRoutesProvider)
        ..invalidate(sharedRoutesProvider);
      if (mounted) setState(() => _saved = saved);
    } on Object catch (error) {
      if (mounted) setState(() => _sharingError = sharedRouteError(error));
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _delete() async {
    final shared = _saved.isOwn && _saved.sharedId != null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Strecke löschen?')),
        content: Text(
          shared
              ? tr('„{0}“ wird von diesem Telefon gelöscht und ist auch für alle anderen nicht mehr zu sehen.', [
                  _saved.title,
                ])
              : tr('„{0}“ wird von diesem Telefon gelöscht.', [_saved.title]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Löschen'))),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(sharedRouteServiceProvider).delete(_saved);
    } on Object catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(tr('Nicht gelöscht. {0}', [sharedRouteError(error)]))));
      return;
    }
    ref
      ..invalidate(indoorRoutesProvider)
      ..invalidate(sharedRoutesProvider);
    if (mounted) Navigator.of(context).pop();
  }

  /// Schlüssel der Bestzeiten für die Strecke mit dem gewählten Ziel.
  String _recordKeyFor(IndoorRoute route) {
    final cached = _recordKey;
    if (cached != null && identical(cached.route, route) && cached.goal == _goal) return cached.key;
    final plan = _goal.plan(route);
    final key = RideRecords.keyOf(plan.route, plan.limit);
    _recordKey = (route: route, goal: _goal, key: key);
    return key;
  }

  /// Plan für die Vorschau (wie beim Losfahren, Start jetzt).
  FuelPlan? _fuelPreview(IndoorRoute route) {
    final plan = _goal.plan(route);
    ref.watch(customWorkoutsProvider);
    ref.watch(fuelStoreProvider);
    final workout = _workout();
    return rideFuelPlan(
      ref,
      route: plan.route,
      limit: plan.limit,
      workout: workout,
      pacing: workout == null && _pacing ? _pacingPlan(route, _previewWind()) : null,
      intensity: _fuelIntensity,
      workoutEnds: !_afterWorkout,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready =
        ref.watch(trainerDevicesProvider.select((devices) => devices.trainerState)) == TrainerLinkState.connected;
    final signedIn = ref.watch(accountServiceProvider).isSignedIn;
    return Scaffold(
      appBar: AppBar(title: Text(_saved.title)),
      body: FutureBuilder<IndoorRoute>(
        future: _route,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ListView(
              children: [
                FormSection(
                  children: [
                    ErrorNotice(
                      title: tr('Strecke nicht geladen'),
                      message: tr('Die Datei ließ sich nicht lesen. Lösche die Strecke und lade sie neu.'),
                      onRetry: () => setState(() => _route = _load()),
                    ),
                  ],
                ),
              ],
            );
          }
          final route = snapshot.data;
          if (route == null) return const Center(child: CircularProgressIndicator());
          if (_wind.mode == WindMode.weather && _weather == null) {
            _weather = _forecast(route);
            unawaited(
              _weather!.then((wind) {
                if (mounted) setState(() => _weatherWind = wind);
              }, onError: (Object _) {}),
            );
          }
          const page = EdgeInsets.symmetric(horizontal: LiquidSpacing.page);
          return ListView(
            padding: const EdgeInsets.only(top: LiquidSpacing.s, bottom: 32),
            children: [
              Padding(
                padding: page,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    IndoorRouteMap(route: route),
                    const SizedBox(height: LiquidSpacing.m),
                    _RouteFacts(
                      route: route,
                      seconds: RouteEstimate.ofRoute(
                        route,
                        ftp: ref.watch(indoorFtpProvider) ?? 200,
                        setup: ref.watch(indoorSetupProvider),
                      ),
                    ),
                    if (route.hasElevation) ...[
                      const SizedBox(height: LiquidSpacing.m),
                      _SmoothingCard(level: _smoothing, onChanged: _setSmoothing),
                    ],
                  ],
                ),
              ),
              _HeightsSection(heights: _saved.heights, progress: _terrain, error: _terrainError, onLoad: _fillHeights),
              _ConditionsSection(
                wind: _wind,
                weather: _weather,
                onWind: _setWind,
                gradeFeel: ref.watch(indoorRideProvider.select((ride) => ride.gradeFeel)),
                onGradeFeel: (percent) => ref.read(indoorRideProvider).setGradeFeel(percent),
              ),
              IndoorRouteWorkoutSection(
                workoutId: _workoutId,
                erg: _erg,
                onWorkout: (id) => setState(() => _workoutId = id),
                onErg: (erg) => setState(() => _erg = erg),
                afterWorkout: _afterWorkout,
                onAfterWorkout: (value) {
                  setState(() => _afterWorkout = value);
                  unawaited(_settings.setBool(SettingsKeys.trainerAfterWorkout, value));
                },
              ),
              if (_workoutId == null)
                IndoorRoutePacingSection(
                  enabled: _pacing,
                  plan: _pacing ? _pacingPlan(route, _previewWind()) : null,
                  erg: _pacingErg,
                  canHoldPower: ref.watch(trainerDevicesProvider.select((devices) => devices.canHoldPower)),
                  onEnabled: (value) => setState(() => _pacing = value),
                  onIntensity: (value) => setState(() => _pacingIntensity = value),
                  onErg: (value) => setState(() => _pacingErg = value),
                ),
              IndoorTrainerLimitSection(route: route),
              if (route.length >= 2 * IndoorRoute.minPartLength)
                IndoorRouteGoalSection(
                  route: route,
                  goal: _goal,
                  onGoal: (goal) => setState(() => _goal = goal),
                  onward: _onward,
                  onOnward: (value) {
                    setState(() => _onward = value);
                    unawaited(_settings.setBool(SettingsKeys.trainerOnward, value));
                  },
                ),
              IndoorRouteRecordsSection(
                route: _goal.plan(route).route,
                records: RideRecords.fromJson(_settings.json(SettingsKeys.trainerRecords)),
                recordKey: _recordKeyFor(route),
                ghost: _ghost,
                onGhost: (value) => setState(() => _ghost = value),
              ),
              IndoorRouteFuelSection(
                enabled: _fuel,
                plan: _fuel ? _fuelPreview(route) : null,
                onEnabled: _setFuel,
                onIntensity: (intensity) => setState(() => _fuelIntensity = intensity),
              ),
              Padding(
                padding: page.copyWith(top: LiquidSpacing.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('quads:losfahren'),
                      onPressed: ready && _terrain == null ? () => _start(route) : null,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(tr('Losfahren')),
                    ),
                    const SizedBox(height: LiquidSpacing.s),
                    OutlinedButton.icon(
                      key: const ValueKey('quads:mit-freunden'),
                      onPressed: _terrain == null && signedIn ? () => _start(route, squad: true) : null,
                      icon: const Icon(Icons.groups_outlined),
                      label: Text(tr('Mit Freunden fahren')),
                    ),
                    TextButton.icon(
                      key: const ValueKey('quads:als-event'),
                      onPressed: _terrain == null && signedIn ? () => _planEvent(route) : null,
                      icon: const Icon(Icons.edit_calendar_outlined),
                      label: Text(tr('Als Event planen')),
                    ),
                    if (!ready)
                      Padding(
                        padding: const EdgeInsets.only(top: LiquidSpacing.s),
                        child: Text(
                          tr('Verbinde zuerst den Trainer.'),
                          style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
              SharedRouteSection(
                saved: _saved,
                signedIn: ref.watch(sharedRouteServiceProvider.select((service) => service.isAvailable)),
                busy: _sharing,
                error: _sharingError,
                onPrivate: _setPrivate,
              ),
              FormSection(
                children: [
                  ListTile(
                    key: const ValueKey('quads:strecke-loeschen'),
                    leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                    title: Text(tr('Strecke löschen'), style: TextStyle(color: AppColors.of(context).alert)),
                    onTap: _delete,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Länge, Höhenmeter, steilste Stelle und Höhenprofil.
class _RouteFacts extends StatelessWidget {
  const _RouteFacts({required this.route, required this.seconds});

  final IndoorRoute route;

  /// Geschätzte Fahrzeit bei 75 % FTP.
  final int seconds;

  @override
  Widget build(BuildContext context) => LiquidCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: LiquidSpacing.l,
          runSpacing: LiquidSpacing.s,
          children: [
            LiquidMetric(value: GermanFormat.decimal(route.length / 1000), unit: 'km', label: tr('Länge')),
            LiquidMetric(value: '${route.elevationGain.round()}', unit: 'hm', label: tr('Bergauf')),
            LiquidMetric(value: GermanFormat.decimal(route.steepest), unit: '%', label: tr('Steilste Stelle')),
          ],
        ),
        const SizedBox(height: LiquidSpacing.s),
        Text(
          tr('{0} bei {1} % FTP', [RouteEstimate.label(seconds), (RouteEstimate.ftpShare * 100).round()]),
          key: const ValueKey('quads:strecke-zeit'),
          style: AppText.callout(context),
        ),
        const SizedBox(height: LiquidSpacing.m),
        IndoorElevationProfile(route: route),
        if (route.isLoop) ...[
          const SizedBox(height: LiquidSpacing.s),
          Text(
            tr('Rundkurs: nach dem Ziel geht es in die nächste Runde.'),
            style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
          ),
        ],
      ],
    ),
  );
}

class _SmoothingCard extends StatelessWidget {
  const _SmoothingCard({required this.level, required this.onChanged});

  final int level;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => LiquidCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('Höhen glätten'), style: AppText.headline(context)),
        Text(
          level == 0
              ? tr('Aus: Höhen wie in der Datei.')
              : tr(
                  'Stufe {0} von {1}: GPS-Zacken werden ausgeglichen, die Steigung fühlt '
                  'sich ruhiger an.',
                  [level, RouteSmoothing.maxLevel],
                ),
          style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
        ),
        Slider(
          key: const ValueKey('quads:glaettung'),
          max: RouteSmoothing.maxLevel.toDouble(),
          divisions: RouteSmoothing.maxLevel,
          value: level.toDouble(),
          label: level == 0 ? tr('Aus') : '$level',
          semanticFormatterCallback: (value) =>
              value == 0 ? tr('Glättung aus') : tr('Glättung Stufe {0}', [value.round()]),
          onChanged: (value) => onChanged(value.round()),
        ),
      ],
    ),
  );
}

/// Woher die Höhen kommen; Höhen aus dem Geländemodell laden.
class _HeightsSection extends StatelessWidget {
  const _HeightsSection({required this.heights, required this.progress, required this.error, required this.onLoad});

  final RouteHeights heights;
  final double? progress;
  final String? error;
  final VoidCallback onLoad;

  @override
  Widget build(BuildContext context) {
    final loading = progress != null;
    return FormSection(
      header: tr('Höhen'),
      footer: tr(
        'Das Geländemodell kennt die Höhe jeder Stelle (etwa alle 50 m). Das hilft bei Dateien ohne Höhen und '
        'bei springenden GPS-Höhen.',
      ),
      children: [
        ListTile(
          key: const ValueKey('quads:hoehen'),
          enabled: !loading,
          leading: loading
              ? SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2, value: progress == 0 ? null : progress),
                )
              : const Icon(Icons.terrain_outlined),
          title: Text(switch (heights) {
            RouteHeights.none => tr('Höhen aus dem Geländemodell laden'),
            _ when loading => tr('Höhen werden geladen …'),
            _ => tr('Höhen aus dem Geländemodell'),
          }),
          subtitle: Text(switch (heights) {
            _ when loading => GermanFormat.percent(((progress ?? 0) * 100).round()),
            RouteHeights.file => tr('Jetzt aus der Datei. Antippen, um sie zu ersetzen.'),
            RouteHeights.terrain => tr('Höhen kommen aus dem Geländemodell.'),
            RouteHeights.none => tr('Die Datei hat keine Höhen – ohne sie ist die Strecke flach.'),
          }),
          onTap: heights == RouteHeights.terrain ? null : onLoad,
        ),
        if (error case final error?) ErrorNotice(title: tr('Höhen nicht geladen'), message: error, onRetry: onLoad),
      ],
    );
  }
}

/// Wind und Steigungsgefühl.
class _ConditionsSection extends StatelessWidget {
  const _ConditionsSection({
    required this.wind,
    required this.weather,
    required this.onWind,
    required this.gradeFeel,
    required this.onGradeFeel,
  });

  final WindSetting wind;
  final Future<RideWind?>? weather;
  final ValueChanged<WindSetting> onWind;
  final int gradeFeel;
  final ValueChanged<int> onGradeFeel;

  static const _maxManualKmh = 60;

  @override
  Widget build(BuildContext context) {
    return FormSection(
      header: tr('Bedingungen'),
      footer: tr(
        'Am deutlichsten spürst du Wind und steile Anstiege mit der Schaltung „Berechnet“: Dann rechnet die App '
        'beides selbst ein, auch steiler, als der Trainer im SIM-Modus kann.',
      ),
      children: [
        FutureBuilder<RideWind?>(
          future: weather,
          builder: (context, snapshot) => MenuPickerTile<WindMode>(
            key: const ValueKey('quads:wind'),
            title: tr('Wind'),
            value: wind.mode,
            values: WindMode.values,
            label: (mode) => mode.label,
            onChanged: (mode) => onWind(wind.copyWith(mode: mode)),
            detail: switch (wind.mode) {
              WindMode.off => tr('Ohne Wind.'),
              WindMode.manual => tr('{0}. Gegenwind bremst, Rückenwind schiebt.', [wind.manual.summary]),
              WindMode.weather => switch (snapshot) {
                AsyncSnapshot(hasError: true) || AsyncSnapshot(connectionState: ConnectionState.done, data: null) => tr(
                  'Wetter gerade nicht verfügbar – es geht ohne Wind los.',
                ),
                AsyncSnapshot(:final data?) => tr('Heute um diese Uhrzeit am Start: {0}.', [data.summary]),
                _ => tr('Wetter wird geladen …'),
              },
            },
          ),
        ),
        if (wind.mode == WindMode.manual) ...[
          _SliderRow(
            title: tr('Windstärke: {0} km/h', [wind.manual.speedKmh.round()]),
            slider: Slider(
              key: const ValueKey('quads:windstaerke'),
              max: _maxManualKmh.toDouble(),
              divisions: _maxManualKmh ~/ 5,
              value: wind.manual.speedKmh.clamp(0, _maxManualKmh).toDouble(),
              label: '${wind.manual.speedKmh.round()} km/h',
              semanticFormatterCallback: (value) => tr('Windstärke {0} Kilometer pro Stunde', [value.round()]),
              onChanged: (value) => onWind(
                wind.copyWith(
                  manual: RideWind(speedKmh: value.roundToDouble(), fromDegrees: wind.manual.fromDegrees),
                ),
              ),
            ),
          ),
          MenuPickerTile<int>(
            key: const ValueKey('quads:windrichtung'),
            title: tr('Richtung'),
            value: (wind.manual.fromDegrees / 45).round() % 8,
            values: const [0, 1, 2, 3, 4, 5, 6, 7],
            label: (sector) => tr('aus {0}', [tr(RideWind.directionNames[sector])]),
            onChanged: (sector) => onWind(
              wind.copyWith(
                manual: RideWind(speedKmh: wind.manual.speedKmh, fromDegrees: sector * 45.0),
              ),
            ),
          ),
        ],
        _SliderRow(
          title: tr('Steigungsgefühl: {0} %', [gradeFeel]),
          detail: switch (gradeFeel) {
            GradeFeel.standard => tr('Anstiege wie im Höhenprofil.'),
            > GradeFeel.standard => tr('Anstiege fühlen sich steiler an, bergab bleibt wie es ist.'),
            _ => tr('Anstiege fühlen sich flacher an.'),
          },
          slider: Slider(
            key: const ValueKey('quads:steigungsgefuehl'),
            min: GradeFeel.min.toDouble(),
            max: GradeFeel.max.toDouble(),
            divisions: (GradeFeel.max - GradeFeel.min) ~/ GradeFeel.step,
            value: gradeFeel.toDouble(),
            label: '$gradeFeel %',
            semanticFormatterCallback: (value) => tr('Steigungsgefühl {0} Prozent', [value.round()]),
            onChanged: (value) => onGradeFeel(value.round()),
          ),
        ),
      ],
    );
  }
}

/// Zeile mit Titel, Erklärung und Schieberegler (eine Zeile im Abschnitt, ohne Trennlinie dazwischen).
class _SliderRow extends StatelessWidget {
  const _SliderRow({required this.title, required this.slider, this.detail});

  final String title;
  final String? detail;
  final Widget slider;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(title, style: AppText.body(context)),
        ),
        if (detail case final detail?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(detail, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          ),
        slider,
      ],
    ),
  );
}
