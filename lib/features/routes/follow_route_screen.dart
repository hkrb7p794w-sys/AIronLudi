import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/coach_settings.dart';
import '../../platform/notifications.dart';
import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/ride_voice.dart';
import '../../ui/covered_insets.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'my_location.dart';
import 'route_parts.dart';

/// Unterwegs der Route folgen: eigener Standort live auf der Karte, Restdistanz und Fortschritt, Warnung mit Vibration,
/// sobald man die Route verlässt. Läuft auch bei gesperrtem Bildschirm weiter (iOS: blaue Standortanzeige, Android:
/// Mitteilung „Route folgen“); dann warnt eine Mitteilung mit Ton und Vibration. Auf Wunsch bleibt der Bildschirm an.
/// Sprachnavigation wie in Outdoor-Apps (z. B. komoot): oben der nächste Abbiegehinweis mit Entfernung, Ansagen in
/// Stufen („In 400 Metern links abbiegen“ … „Jetzt links abbiegen“), abschaltbar.
class FollowRouteScreen extends ConsumerStatefulWidget {
  const FollowRouteScreen({super.key, required this.route});

  final PlannedRoute route;

  @override
  ConsumerState<FollowRouteScreen> createState() => _FollowRouteScreenState();
}

class _FollowRouteScreenState extends ConsumerState<FollowRouteScreen> with WidgetsBindingObserver {
  final _map = MapController();
  late final RouteFollower _follower = RouteFollower(
    widget.route.points,
    offRouteDistance: widget.route.discipline.isBike ? 60 : 50,
  );
  StreamSubscription<GeoPoint>? _positions;

  /// Sofort aus der Form der Linie, ersetzt durch Hinweise aus dem Straßennetz, sobald sie geladen sind.
  late TurnByTurn _nav = TurnByTurn(
    ManeuverDetector.fromGeometry(widget.route.points),
    discipline: widget.route.discipline,
  );
  NavigationUpdate? _guidance;

  /// Ansagen an (Knopf oben); Hinweise stehen immer da.
  bool _voiceOn = true;
  late final RideVoice _voice;
  final _watch = Stopwatch();
  Timer? _ticker;
  GeoPoint? _position;
  FollowState? _state;
  bool _followCamera = true;
  final _area = GlobalKey();
  final _header = GlobalKey();
  final _values = GlobalKey();
  var _covered = EdgeInsets.zero;
  String? _problem;

  /// Bildschirm anlassen (kostet Akku); sonst läuft die Ortung bei gesperrtem Bildschirm weiter.
  bool _keepScreenOn = false;

  /// App im Vordergrund; sonst warnt eine Mitteilung statt der Vibration.
  bool _foreground = true;

  /// Gemerkt, weil `ref` im `dispose` nicht mehr benutzt werden darf.
  late final Future<void> Function(bool on) _screenAwake = ref.read(screenAwakeProvider);
  late final NotificationCenterBridge? _notifications;
  late final CoachSettings _settings = ref.read(coachSettingsProvider);

  static const _alertID = 'coach.route.follow';

  @override
  void initState() {
    super.initState();
    _voice = ref.read(rideVoiceProvider);
    _notifications = ref.read(notificationCenterProvider);
    WidgetsBinding.instance.addObserver(this);
    // Für Warnungen bei gesperrtem Bildschirm einmal nach Mitteilungen fragen.
    final reminders = _settings.reminders;
    if (reminders.offRoute || reminders.routeArrival) {
      unawaited(_notifications?.permission(requestIfNeeded: true));
    }
    unawaited(_loadDirections());
    _start();
  }

  Future<void> _loadDirections() async {
    final directions = await ref.read(routeDirectionsProvider(widget.route).future);
    if (!mounted || !directions.fromStreetData) return;
    setState(() => _nav = TurnByTurn(directions, discipline: widget.route.discipline)..continueFrom(_nav));
  }

  void _setVoiceOn(bool value) {
    setState(() => _voiceOn = value);
    if (!value) _voice.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) unawaited(_notifications?.removeDelivered([_alertID]));
  }

  void _setKeepScreenOn(bool value) {
    setState(() => _keepScreenOn = value);
    unawaited(_screenAwake(value));
  }

  /// Warnung: im Vordergrund Vibration, im Hintergrund Mitteilung (Ton und Vibration), falls eingeschaltet ([notify]).
  void _alert({required bool strong, required bool notify, required String title, required String body}) {
    unawaited(strong ? HapticFeedback.heavyImpact() : HapticFeedback.mediumImpact());
    if (!_foreground && notify) unawaited(_notifications?.showNow(id: _alertID, title: title, body: body));
  }

  void _start() {
    _positions = ref
        .read(locationSourceProvider)
        .watch(background: true)
        .listen(
          _onPosition,
          onError: (Object error) {
            if (mounted) {
              setState(() => _problem = userErrorText(error, tr('Der Standort lässt sich gerade nicht bestimmen.')));
            }
          },
        );
    _watch.start();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _onPosition(GeoPoint position) {
    final previous = _state;
    final state = _follower.update(position);
    if (!mounted) return;
    // Spürbar warnen, wenn man die Route verlässt bzw. ankommt – auch bei gesperrtem Bildschirm.
    if (state.isOffRoute && !(previous?.isOffRoute ?? false)) {
      _alert(
        strong: true,
        notify: _settings.reminders.offRoute,
        title: tr('Abseits der Route'),
        body: tr('{0} neben „{1}“ – zurück zur Linie.', [Units.shortDistance(state.offRouteMeters), widget.route.name]),
      );
    }
    if (!state.isOffRoute && (previous?.isOffRoute ?? false) && !_foreground) {
      unawaited(_notifications?.removeDelivered([_alertID]));
    }
    if (state.arrived && !(previous?.arrived ?? false)) {
      _alert(
        strong: false,
        notify: _settings.reminders.routeArrival,
        title: tr('Ziel erreicht'),
        body: tr('„{0}“ geschafft.', [widget.route.name]),
      );
    }
    final guidance = _nav.update(
      progressMeters: state.progressMeters,
      offRoute: state.isOffRoute,
      arrived: state.arrived,
    );
    if (_voiceOn) {
      for (final sentence in guidance.speech) {
        _voice.play(RideCue(speech: sentence));
      }
    }
    if (guidance.speech.any((sentence) => sentence.startsWith(tr('Jetzt')))) unawaited(HapticFeedback.selectionClick());
    setState(() {
      _guidance = guidance;
      _position = position;
      _state = state;
      _problem = null;
    });
    if (_followCamera) _centerOnPosition();
  }

  Offset get _freeCenter => Offset(0, (_covered.top - _covered.bottom) / 2);

  void _centerOnPosition() {
    final position = _position;
    if (position == null) return;
    try {
      _map.move(latLng(position), _map.camera.zoom < 15 ? 16 : _map.camera.zoom, offset: _freeCenter);
    } on Object {
      return;
    }
  }

  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final covered = coveredInsets(_area, above: _header, below: _values);
    if (covered == _covered) return;
    _covered = covered;
    if (_followCamera) _centerOnPosition();
  });

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_positions?.cancel());
    _ticker?.cancel();
    _voice.stop();
    if (_keepScreenOn) unawaited(_screenAwake(false));
    unawaited(_notifications?.removeDelivered([_alertID]));
    super.dispose();
  }

  static String _clock(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    final seconds = duration.inSeconds % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:${two(minutes)}:${two(seconds)}' : '${two(minutes)}:${two(seconds)}';
  }

  @override
  Widget build(BuildContext context) {
    _measure();
    final route = widget.route;
    final state = _state;
    final color = variantColor(route.variant);
    final padding = MediaQuery.paddingOf(context);
    final offRoute = state?.isOffRoute ?? false;
    return Scaffold(
      body: Stack(
        key: _area,
        children: [
          Positioned.fill(
            child: PlannerMap(
              controller: _map,
              start: route.points.first,
              destination: route.isLoop ? null : route.points.last,
              routes: [route],
              selected: route,
              height: null,
              rounded: false,
              initialPoints: Geo.thin(route.points, 200),
              myLocation: _position,
              showsAttribution: false,
              street: false,
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, padding.top + 10, 12, LiquidSpacing.s + padding.bottom),
              child: Column(
                spacing: 10,
                children: [
                  Column(
                    key: _header,
                    spacing: 10,
                    children: [
                      Row(
                        spacing: 10,
                        children: [
                          LiquidSurface(
                            radius: LiquidRadii.pill,
                            strong: true,
                            child: IconButton(
                              tooltip: tr('Beenden'),
                              icon: const Icon(Icons.stop_circle_outlined),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ),
                          Expanded(
                            child: LiquidSurface(
                              radius: LiquidRadii.pill,
                              strong: true,
                              tint: offRoute ? AppColors.of(context).alert : null,
                              shadow: false,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                child: MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.3,
                                  child: Text(
                                    _problem ??
                                        (state == null
                                            ? tr('Standort wird gesucht …')
                                            : state.arrived
                                            ? tr('Geschafft – Ziel erreicht!')
                                            : offRoute
                                            ? tr('Abseits der Route ({0})', [Units.shortDistance(state.offRouteMeters)])
                                            : tr('Auf der Route')),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    style: AppText.callout(context).copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: offRoute ? AppColors.of(context).alert : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          LiquidSurface(
                            radius: LiquidRadii.pill,
                            strong: true,
                            child: IconButton(
                              tooltip: _voiceOn ? tr('Ansagen aus') : tr('Ansagen an'),
                              isSelected: _voiceOn,
                              icon: const Icon(Icons.volume_off_outlined),
                              selectedIcon: const Icon(Icons.volume_up),
                              onPressed: () => _setVoiceOn(!_voiceOn),
                            ),
                          ),
                          LiquidSurface(
                            radius: LiquidRadii.pill,
                            strong: true,
                            child: IconButton(
                              tooltip: _keepScreenOn ? tr('Bildschirm darf ausgehen') : tr('Bildschirm anlassen'),
                              isSelected: _keepScreenOn,
                              icon: const Icon(Icons.light_mode_outlined),
                              selectedIcon: const Icon(Icons.light_mode),
                              onPressed: () => _setKeepScreenOn(!_keepScreenOn),
                            ),
                          ),
                          LiquidSurface(
                            radius: LiquidRadii.pill,
                            strong: true,
                            child: IconButton(
                              tooltip: _followCamera ? tr('Karte frei bewegen') : tr('Karte mitführen'),
                              isSelected: _followCamera,
                              icon: const Icon(Icons.navigation_outlined),
                              selectedIcon: const Icon(Icons.navigation),
                              onPressed: () => setState(() => _followCamera = !_followCamera),
                            ),
                          ),
                        ],
                      ),
                      if (_guidance case final guidance? when state != null && !state.arrived && !offRoute)
                        ManeuverBanner(guidance: guidance),
                    ],
                  ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      spacing: 10,
                      children: [
                        LocateMeButton(
                          map: _map,
                          offset: () => _freeCenter,
                          onLocated: (point) => setState(() => _position = point),
                        ),
                        Flexible(
                          child: LiquidCard(
                            key: _values,
                            strong: true,
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                spacing: 10,
                                children: [
                                  Semantics(
                                    liveRegion: true,
                                    label: tr(
                                      'Noch {0}, '
                                      '{1} Prozent geschafft',
                                      [
                                        RouteFormat.distance(state?.remainingMeters ?? _follower.totalMeters),
                                        ((state?.fraction ?? 0) * 100).round(),
                                      ],
                                    ),
                                    excludeSemantics: true,
                                    child: Row(
                                      spacing: LiquidSpacing.m,
                                      children: [
                                        Expanded(
                                          child: LiquidMetric(
                                            value: RouteFormat.distance(
                                              state?.remainingMeters ?? _follower.totalMeters,
                                            ),
                                            label: tr('noch'),
                                            fitted: true,
                                          ),
                                        ),
                                        Expanded(
                                          child: LiquidMetric(
                                            value: RouteFormat.distance(state?.progressMeters ?? 0),
                                            label: tr('geschafft'),
                                            fitted: true,
                                          ),
                                        ),
                                        Expanded(
                                          child: LiquidMetric(
                                            value: _clock(_watch.elapsed),
                                            label: tr('unterwegs'),
                                            fitted: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  LiquidProgressBar(
                                    value: state?.fraction ?? 0,
                                    color: offRoute ? AppColors.of(context).alert : color,
                                  ),
                                  Text(
                                    _keepScreenOn
                                        ? tr('Bildschirm bleibt an.')
                                        : tr(
                                            'Du kannst den Bildschirm sperren – Warnungen kommen als Mitteilung mit Vibration.',
                                          ),
                                    style: LiquidText.label(context),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  osmAttribution(routingSource: route.engine.isEmpty ? null : route.engine),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Nächster Abbiegehinweis: Pfeil, Entfernung, Anweisung und was kurz danach folgt.
class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({super.key, required this.guidance});

  final NavigationUpdate guidance;

  static IconData icon(ManeuverType type) => switch (type) {
    ManeuverType.depart || ManeuverType.straight => Icons.straight,
    ManeuverType.slightLeft => Icons.turn_slight_left,
    ManeuverType.left => Icons.turn_left,
    ManeuverType.sharpLeft => Icons.turn_sharp_left,
    ManeuverType.slightRight => Icons.turn_slight_right,
    ManeuverType.right => Icons.turn_right,
    ManeuverType.sharpRight => Icons.turn_sharp_right,
    ManeuverType.uTurn => Icons.u_turn_left,
    ManeuverType.roundabout => Icons.roundabout_right,
    ManeuverType.arrive => Icons.sports_score,
  };

  @override
  Widget build(BuildContext context) {
    final next = guidance.next;
    final then = guidance.then;
    final scheme = Theme.of(context).colorScheme;
    final distance = guidance.distanceToNext;
    final title = next == null ? tr('Geradeaus bis zum Ziel') : next.instruction;
    final label = next == null || distance == null ? title : 'In ${NavigationMath.shownDistance(distance)}: $title';
    return Semantics(
      liveRegion: true,
      label: then == null ? label : tr('{0}, danach {1}', [label, then.instruction]),
      excludeSemantics: true,
      child: LiquidCard(
        strong: true,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          spacing: 12,
          children: [
            Icon(next == null ? Icons.straight : icon(next.type), size: 40, color: scheme.primary),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (next != null && distance != null)
                    Text(NavigationMath.shownDistance(distance), style: LiquidText.kpi(context, size: 26)),
                  Text(title, style: AppText.callout(context).copyWith(fontWeight: FontWeight.w600)),
                  if (then != null)
                    Row(
                      spacing: 4,
                      children: [
                        Text(tr('danach'), style: LiquidText.label(context)),
                        Icon(icon(then.type), size: 18, color: AppColors.muted(context)),
                        Flexible(child: Text(then.instruction, style: LiquidText.label(context))),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
