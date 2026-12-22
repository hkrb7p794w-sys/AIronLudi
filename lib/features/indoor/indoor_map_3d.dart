import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_route_views.dart';

/// Wahl zwischen 3D und 2D; [failed]: 3D ließ sich nicht laden, bis zum nächsten Einschalten gilt 2D.
final class Map3dState {
  const Map3dState({required this.on, this.failed = false});

  final bool on;
  final bool failed;

  /// Ohne WebView (Tests, andere Plattformen) gibt es nur 2D.
  static bool get supported => WebViewPlatform.instance != null;

  bool get shown => on && !failed && supported;
}

final class Map3dSetting extends Notifier<Map3dState> {
  @override
  Map3dState build() {
    final store = ref.watch(settingsStoreProvider);
    return Map3dState(on: !store.contains(SettingsKeys.trainerMap3d) || store.boolValue(SettingsKeys.trainerMap3d));
  }

  void show(bool on) {
    state = Map3dState(on: on);
    unawaited(ref.read(settingsStoreProvider).setBool(SettingsKeys.trainerMap3d, on));
  }

  void fail() => state = Map3dState(on: state.on, failed: true);
}

final map3dProvider = NotifierProvider<Map3dSetting, Map3dState>(Map3dSetting.new);

/// Herausgeber der gezeigten Luftbilder, wie die 3D-Seite sie meldet (leer = gezeichnete Landschaft).
final class Map3dPhotos extends Notifier<String> {
  @override
  String build() => '';

  void show(String credit) => state = credit;
}

final map3dPhotosProvider = NotifierProvider<Map3dPhotos, String>(Map3dPhotos.new);

/// Knopf auf der Karte: 3D ↔ 2D.
class Map3dToggle extends ConsumerWidget {
  const Map3dToggle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!Map3dState.supported) return const SizedBox.shrink();
    final shown = ref.watch(map3dProvider).shown;
    return IconButton.filledTonal(
      key: const ValueKey('quads:karte-3d'),
      tooltip: shown ? 'Karte in 2D' : 'Karte in 3D',
      icon: Icon(shown ? Icons.map_outlined : Icons.view_in_ar),
      onPressed: () => ref.read(map3dProvider.notifier).show(!shown),
    );
  }
}

/// Quellenangabe der 3D-Karte (Lizenzen von OpenStreetMap, OpenMapTiles, Gelände und Luftbildern verlangen sie).
class Map3dAttribution extends ConsumerWidget {
  const Map3dAttribution({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final photos = ref.watch(map3dPhotosProvider);
    return LiquidSurface(
      radius: LiquidRadii.pill,
      strong: true,
      shadow: false,
      blur: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          [
            '© OpenStreetMap © OpenMapTiles · OpenFreeMap · Mapzen',
            if (photos.isNotEmpty) 'Luftbild: © $photos',
          ].join('\n'),
          textAlign: TextAlign.end,
          style: AppText.caption(context),
        ),
      ),
    );
  }
}

/// Karte während der Fahrt (Wunsch vom 22.12.2026): 3D aus der Sicht hinter dem Fahrer, sonst die Navigationskarte.
class IndoorRideMap extends ConsumerWidget {
  const IndoorRideMap({
    super.key,
    required this.route,
    required this.distance,
    this.ghost,
    this.friends = const [],
    required this.height,
    this.radius = LiquidRadii.card,
    this.attribution = true,
  });

  final IndoorRoute route;
  final double distance;
  final double? ghost;
  final List<RouteFriend> friends;
  final double height;
  final double radius;

  /// Quellenangabe auf der 3D-Karte; im Vollbild steht sie über den Werten.
  final bool attribution;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(map3dProvider).shown) {
      return IndoorRouteMap(
        route: route,
        distance: distance,
        ghost: ghost,
        friends: friends,
        height: height,
        radius: radius,
      );
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      container: true,
      label: '3D-Karte der Strecke in Fahrtrichtung',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Ride3dView(
                // Neue Seite bei anderer Strecke oder anderem Farbschema.
                key: ValueKey((identityHashCode(route), dark)),
                route: route,
                distance: distance,
                ghost: ghost,
                friends: friends,
                dark: dark,
                // Liegt das Vollbild darüber, ruht die Karte darunter (Akku).
                active: ModalRoute.of(context)?.isCurrent ?? true,
              ),
              if (attribution)
                const Align(
                  alignment: Alignment.bottomRight,
                  child: Padding(padding: EdgeInsets.all(6), child: Map3dAttribution()),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ride3dView extends ConsumerStatefulWidget {
  const _Ride3dView({
    super.key,
    required this.route,
    required this.distance,
    required this.ghost,
    required this.friends,
    required this.dark,
    required this.active,
  });

  final IndoorRoute route;
  final double distance;
  final double? ghost;
  final List<RouteFriend> friends;
  final bool dark;
  final bool active;

  @override
  ConsumerState<_Ride3dView> createState() => _Ride3dViewState();
}

class _Ride3dViewState extends ConsumerState<_Ride3dView> {
  /// So lange darf die 3D-Karte laden, bevor die App zur 2D-Karte wechselt.
  static const patience = Duration(seconds: 25);

  final _web = WebViewController();
  Timer? _timeout;
  bool _page = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _timeout = Timer(patience, _fail);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      Future<String> asset(String name) => rootBundle.loadString('assets/map3d/$name', cache: false);
      final [page, css, library, photos, ride] = await [
        asset('ride.html'),
        asset('maplibre-gl.css'),
        asset('maplibre-gl.js'),
        asset('photos.js'),
        asset('ride.js'),
      ].wait;
      if (!mounted) return;
      await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
      await _web.addJavaScriptChannel('Ride3d', onMessageReceived: (message) => _onMessage(message.message));
      // Mit einer https-Adresse als Herkunft, sonst dürfen die Kacheln nicht geladen werden.
      await _web.loadHtmlString(
        page
            .replaceFirst('{{DARK}}', '${widget.dark}')
            .replaceFirst('{{CSS}}', css)
            .replaceFirst('{{LIBRARY}}', library)
            .replaceFirst('{{PHOTOS}}', photos)
            .replaceFirst('{{RIDE}}', ride),
        baseUrl: 'https://aironludi.invalid/',
      );
    } on Object catch (error) {
      debugPrint('AIronQuads: 3D-Karte: $error');
      _fail();
    }
  }

  void _onMessage(String message) {
    if (!mounted) return;
    switch (message) {
      case 'page':
        _page = true;
        final points = widget.route.points;
        final line = [for (final point in points) _place(point.longitude, point.latitude)];
        final along = [for (final point in points) point.distance.round()];
        _run('ride3d.setRoute(${jsonEncode(line)},${jsonEncode(along)});ride3d.start(${_position()})');
      case 'ready':
        _timeout?.cancel();
        setState(() => _ready = true);
      case 'error':
        _fail();
      case _ when message.startsWith('photos:'):
        ref.read(map3dPhotosProvider.notifier).show(message.substring('photos:'.length));
    }
  }

  void _run(String script) => unawaited(
    _web.runJavaScript(script).catchError((Object error) {
      debugPrint('AIronQuads: 3D-Karte: $error');
    }),
  );

  void _fail() {
    _timeout?.cancel();
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Die 3D-Karte lädt nicht – hier ist die 2D-Karte. Mit dem 3D-Knopf neu versuchen.')),
    );
    ref.read(map3dProvider.notifier).fail();
  }

  static List<double> _place(double longitude, double latitude) => [
    double.parse(longitude.toStringAsFixed(6)),
    double.parse(latitude.toStringAsFixed(6)),
  ];

  static String _css(Color color) => '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  String _position() {
    final here = RideCamera.at(widget.route, widget.distance);
    Map<String, Object> other(double meters, Color color) {
      final at = widget.route.at(meters);
      return {'lng': at.longitude, 'lat': at.latitude, 'color': _css(color)};
    }

    return jsonEncode({
      'lng': here.longitude,
      'lat': here.latitude,
      'bearing': here.bearing,
      'distance': here.lapDistance,
      'others': [
        if (widget.ghost case final ghost?) other(ghost, AppPalette.mapGrey),
        for (final friend in widget.friends) other(friend.meters, friend.color),
      ],
    });
  }

  @override
  void didUpdateWidget(_Ride3dView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_page && widget.active) _run('ride3d.move(${_position()})');
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // Berührungen gehen an die Seite darunter: Die Karte folgt der Fahrt, scrollen bleibt möglich.
      IgnorePointer(
        child: ExcludeSemantics(child: WebViewWidget(controller: _web)),
      ),
      if (!_ready)
        ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          child: const Center(child: LoadingNotice(text: '3D-Karte lädt …')),
        ),
    ],
  );
}
