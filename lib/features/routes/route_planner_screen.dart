import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../services/routing/location_source.dart';
import '../../services/routing/routing_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'address_field.dart';
import 'my_location.dart';
import 'route_detail_screen.dart';
import 'route_draw_screen.dart';
import 'route_parts.dart';
import 'route_planner_controller.dart';
import 'route_surface_card.dart';

part 'route_planner_parts.dart';

/// Routenplaner auf OpenStreetMap: Start (Adresse, Standort oder Pin), Rundweg / zum Ziel / Richtung, Distanz,
/// Wegearten und optional Höhenmeter; zeigt bis zu drei Vorschläge, sobald sie einzeln fertig sind – mit Karte,
/// Richtungspfeilen, Kilometermarken, Höhenprofil, Kennzahlen, „Neu würfeln“, Übernahme und Export. Der Stand liegt im
/// [RoutePlannerController] und bleibt beim Verlassen erhalten. Liegen Vorschläge vor, ist die Karte nur zum Ansehen:
/// Antippen öffnet das Vollbild, Punkte setzt langes Drücken oder „Startpunkt ändern“.
class RoutePlannerScreen extends ConsumerStatefulWidget {
  const RoutePlannerScreen({super.key});

  @override
  ConsumerState<RoutePlannerScreen> createState() => _RoutePlannerScreenState();
}

class _RoutePlannerScreenState extends ConsumerState<RoutePlannerScreen> {
  final _map = MapController();
  late final TextEditingController _distanceField;
  bool _locating = false;
  int _fitted = 0;

  RoutePlannerController get _c => ref.read(routePlannerControllerProvider);

  @override
  void initState() {
    super.initState();
    _distanceField = TextEditingController(text: _fieldText(_c.kilometers));
    // Bei vorhandenen Vorschlägen (Rückkehr in den Planer) die Karte darauf ausrichten.
    _fitted = _c.routes.isEmpty ? _c.fitGeneration : _c.fitGeneration - 1;
  }

  @override
  void dispose() {
    _distanceField.dispose();
    super.dispose();
  }

  static String _kmText(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : GermanFormat.mark(value.toStringAsFixed(1));

  /// Wert im Eingabefeld, in Kilometern oder Meilen.
  static String _fieldText(double kilometers) => _kmText(Units.fromKilometers(kilometers));

  Future<void> _useLocation() async {
    setState(() => _locating = true);
    _c.update((planner) => planner.problem = null);
    try {
      final point = await ref.read(locationSourceProvider).current();
      if (!mounted) return;
      _c.useLocation(point);
      PlannerMap.fit(_map, [point, ?_c.destination]);
    } on LocationProblem catch (problem) {
      if (!mounted) return;
      _c.update((planner) => planner.problem = problem.message);
      if (problem.canOpenSettings) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(problem.message),
            action: SnackBarAction(label: tr('Einstellungen'), onPressed: DeviceLocationSource.openSettings),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Antippen öffnet die Karte im Vollbild; nur nach „Startpunkt ändern“ setzt der Tipp einen Punkt.
  void _tapMap(GeoPoint point) {
    if (_c.editingPins) {
      _placePin(point);
      return;
    }
    unawaited(_openFullscreen());
  }

  Future<void> _openFullscreen() {
    final c = _c;
    return FullscreenRouteMap.open(
      context,
      start: c.start,
      destination: c.shape == RouteShape.toDestination ? c.destination : null,
      routes: c.routes,
      selected: c.selected,
      onSelect: c.select,
      onLongPress: c.planning
          ? null
          : (point) {
              _longPressMap(point);
              return (start: c.start, destination: c.shape == RouteShape.toDestination ? c.destination : null);
            },
    );
  }

  /// Langes Drücken setzt immer einen Punkt (ausdrücklich), auch über vorhandenen Vorschlägen.
  void _longPressMap(GeoPoint point) {
    unawaited(HapticFeedback.mediumImpact());
    _placePin(point);
  }

  void _placePin(GeoPoint point) {
    unawaited(HapticFeedback.selectionClick());
    _c.placePin(point);
  }

  void _selectAddress(Place place, {required bool isDestination}) {
    final c = _c..selectAddress(place, isDestination: isDestination);
    PlannerMap.fit(_map, [?c.start, if (c.shape == RouteShape.toDestination) ?c.destination]);
  }

  /// Bezugspunkt für Vorschläge: Start, sonst Kartenmitte.
  GeoPoint? get _near {
    if (_c.start case final start?) return start;
    try {
      final center = _map.camera.center;
      return _map.camera.zoom < 8 ? null : geoPoint(center);
    } on Object {
      return null;
    }
  }

  void _openDrawing() {
    final c = _c;
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => RouteDrawScreen(start: c.start, discipline: c.discipline, preferences: c.preferences),
        ),
      ),
    );
  }

  Future<void> _plan({bool reroll = false}) async {
    FocusScope.of(context).unfocus();
    await _c.plan(reroll: reroll);
  }

  Future<void> _save(PlannedRoute route, {bool open = false}) async {
    await _c.save(route);
    if (!mounted) return;
    if (open) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteDetailScreen(routeID: route.id)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Route gespeichert.'))));
    }
  }

  /// Aktuelle Vorgaben samt Start als Vorlage („Gassi 3 km ab Zuhause“).
  Future<void> _saveTemplate() async {
    final c = _c;
    final start = c.start;
    if (start == null) return;
    final favorite = ref.read(routeStoreProvider).favoriteNear(start);
    final place = favorite?.name ?? c.startAddress?.split(', ').first;
    final suggestion =
        '${c.discipline == RouteDiscipline.walk ? tr('Gassi') : c.discipline.label} '
        '${Units.text('${_kmText(c.kilometers)} km')}${place == null ? '' : tr(' ab {0}', [place])}';
    final name = await askName(
      context,
      title: tr('Als Vorlage speichern'),
      initial: suggestion,
      hint: tr('z. B. Gassi 3 km'),
    );
    if (name == null || !mounted) return;
    await ref
        .read(routeStoreProvider)
        .saveTemplate(
          RouteTemplate(
            id: const Uuid().v4(),
            name: name,
            discipline: c.discipline,
            shape: c.shape,
            kilometers: c.kilometers,
            start: start,
            startLabel: favorite?.name ?? c.startAddress,
            preferences: c.preferences,
          ),
        );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Vorlage „{0}“ gespeichert – unter Routen.', [name]))));
    }
  }

  Future<void> _assign(PlannedRoute route) async {
    if (await assignRouteToSession(context, ref, route) && mounted) _c.markSaved(route);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(routePlannerControllerProvider);
    final current = c.current;
    if (c.fitGeneration != _fitted) {
      _fitted = c.fitGeneration;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => PlannerMap.fit(_map, [for (final route in c.routes) ...Geo.thin(route.points, 200)]),
      );
    }
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Route planen')),
        actions: [
          if (c.start != null && c.shape != RouteShape.toDestination)
            IconButton(
              tooltip: tr('Als Vorlage speichern'),
              onPressed: c.planning ? null : () => unawaited(_saveTemplate()),
              icon: const Icon(Icons.bookmark_add_outlined),
            ),
          if (c.start != null)
            IconButton(
              tooltip: tr('Planer zurücksetzen'),
              onPressed: c.planning ? null : c.reset,
              icon: const Icon(Icons.restart_alt),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          if (c.forSlot case final slot?)
            Padding(
              padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 4, LiquidSpacing.page, 4),
              child: LiquidCard(
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                tint: theme.colorScheme.primary,
                child: Row(
                  spacing: 10,
                  children: [
                    const Icon(Icons.event_note),
                    Expanded(
                      child: Text(tr('Für „{0}“ am {1}', [slot.title, GermanFormat.date(slot.day)]), maxLines: 2),
                    ),
                    IconButton(
                      tooltip: tr('Ohne Einheit planen'),
                      icon: const Icon(Icons.close),
                      onPressed: () => c.update((planner) => planner.forSlot = null),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 4, LiquidSpacing.page, 12),
            child: PlannerModeSwitch(automatic: true, onChanged: (automatic) => automatic ? null : _openDrawing()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 8, LiquidSpacing.page, 0),
            child: Stack(
              children: [
                PlannerMap(
                  controller: _map,
                  start: c.start,
                  destination: c.shape == RouteShape.toDestination ? c.destination : null,
                  routes: c.routes,
                  selected: current,
                  onTap: c.planning ? null : _tapMap,
                  onLongPress: c.planning ? null : _longPressMap,
                  myLocation: c.myLocation,
                  showsAttribution: false,
                ),
                Positioned(
                  left: 60,
                  right: 8,
                  bottom: 8,
                  child: MapControls(
                    routingSource: current?.engine,
                    buttons: [
                      const MapStyleButton(),
                      LocateMeButton(
                        map: _map,
                        onLocated: (point) => c.update((planner) => planner.myLocation = point),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: LiquidSurface(
                    radius: LiquidRadii.pill,
                    strong: true,
                    shadow: false,
                    child: IconButton(
                      tooltip: tr('Karte im Vollbild'),
                      icon: const Icon(Icons.open_in_full, size: 20),
                      onPressed: () => unawaited(_openFullscreen()),
                    ),
                  ),
                ),
                Positioned(
                  left: 10,
                  right: 10,
                  top: 10,
                  child: IgnorePointer(
                    child: LiquidSwitcher(
                      child: _MapHint(key: ValueKey('$c.start$c.destination$c.shape$c.pin$c.pinsLocked'), text: _hint),
                    ),
                  ),
                ),
              ],
            ),
          ),
          FormSection(
            header: tr('Start'),
            children: [
              AddressField(
                hint: tr('Startadresse oder Ort'),
                icon: Icons.flag,
                color: AppColors.of(context).good,
                value: c.startAddress,
                near: _near,
                enabled: !c.planning,
                point: c.start,
                onSelected: (place) => _selectAddress(place, isDestination: false),
              ),
              ListTile(
                leading: _locating
                    ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Icon(Icons.my_location, color: c.startFromLocation ? theme.colorScheme.primary : null),
                title: Text(tr('Aktueller Standort')),
                subtitle: Text(
                  c.start == null
                      ? tr('oder einen Pin auf der Karte setzen')
                      : c.startFromLocation
                      ? tr('Start: dein Standort')
                      : c.startAddress != null
                      ? tr('Start: gesuchte Adresse')
                      : tr('Start: Pin auf der Karte'),
                ),
                onTap: _locating || c.planning ? null : () => unawaited(_useLocation()),
              ),
              if (c.routes.isNotEmpty)
                ListTile(
                  leading: Icon(
                    Icons.edit_location_alt_outlined,
                    color: c.editingPins ? theme.colorScheme.primary : null,
                  ),
                  title: Text(
                    c.shape == RouteShape.toDestination ? tr('Start oder Ziel ändern') : tr('Startpunkt ändern'),
                  ),
                  subtitle: Text(
                    c.editingPins
                        ? tr('Tippe jetzt auf die Karte.')
                        : tr('Oder einen Punkt auf der Karte lange drücken.'),
                  ),
                  onTap: c.planning ? null : c.changeStart,
                ),
            ],
          ),
          FormSection(
            header: tr('Disziplin'),
            footer: c.discipline.surfaces,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<RouteDiscipline>(
                  showSelectedIcon: false,
                  segments: [
                    for (final discipline in RouteDiscipline.values)
                      ButtonSegment(
                        value: discipline,
                        label: SegmentLabel(discipline == RouteDiscipline.walk ? tr('Gehen') : discipline.label),
                      ),
                  ],
                  selected: {c.discipline},
                  onSelectionChanged: (selection) {
                    c.setDiscipline(selection.single);
                    _distanceField.text = _fieldText(c.kilometers);
                  },
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Umgebung'),
            footer: c.preferences.isEmpty
                ? tr('Ausgewogener Mix aus Natur- und befestigten Wegen.')
                : [
                    for (final preference in RoutePreference.values)
                      if (c.preferences.contains(preference)) preference.detail,
                  ].join(' · '),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: PreferenceChips(
                  discipline: c.discipline,
                  selected: c.preferences,
                  onChanged: (selection) => c.update((planner) {
                    planner.preferences = selection;
                    planner.clearResults();
                  }),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Strecke'),
            footer: switch (c.shape) {
              RouteShape.loop => tr('Start und Ziel sind gleich – die Route schließt sich als Runde.'),
              RouteShape.laps => tr(
                'Dieselbe kleine Runde mehrfach, bis die Distanz stimmt – mit „Wald & Natur“ im nächsten Wald, mit „Am '
                'Wasser“ um einen See. Der Weg dorthin zählt mit.',
              ),
              RouteShape.outAndBack => tr(
                'Bis zur halben Distanz, wenden und denselben Weg zurück – mit „Am Wasser“ ans nächste Ufer und dort am '
                'Kanal oder Fluss entlang, mit „Wald & Natur“ durch den Wald.',
              ),
              RouteShape.toDestination when c.direct => tr(
                'Ziel als Adresse eingeben oder mit einem Pin setzen. Der Planer sucht den besten Weg dorthin – beim '
                'Laufen bevorzugt auf Fuß-, Park- und Uferwegen statt an Hauptstraßen.',
              ),
              RouteShape.toDestination => tr(
                'Ziel als Adresse eingeben oder mit einem Pin setzen. Ist es näher als die Wunschdistanz, baut der Planer '
                'einen Umweg ein.',
              ),
              RouteShape.direction => tr('Offenes Ziel: Die Route führt genau die Wunschdistanz in diese Richtung.'),
              RouteShape.drawn => null,
            },
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final shape in RouteShape.generated)
                        ChoiceChip(
                          key: ValueKey('form:${shape.rawValue}'),
                          avatar: Icon(_shapeIcon(shape), size: 18),
                          label: Text(shape.label),
                          selected: c.shape == shape,
                          showCheckmark: false,
                          shape: const StadiumBorder(),
                          onSelected: (_) => c.setShape(shape),
                        ),
                    ],
                  ),
                ),
              ),
              if (c.shape == RouteShape.toDestination)
                SwitchListTile(
                  title: Text(tr('Mit Wunschdistanz')),
                  subtitle: Text(
                    c.direct
                        ? tr('Aus: direkt zum Ziel, z. B. Lauf zur Arbeit')
                        : tr('Ein: bei Bedarf mit Umweg auf die gewählte Distanz'),
                  ),
                  value: !c.direct,
                  onChanged: c.planning
                      ? null
                      : (value) => c.update((planner) {
                          planner.direct = !value;
                          planner.clearResults();
                        }),
                ),
              if (c.shape == RouteShape.toDestination)
                AddressField(
                  hint: tr('Zieladresse oder Ort'),
                  icon: Icons.sports_score,
                  color: AppColors.of(context).alert,
                  value: c.destinationAddress,
                  near: _near,
                  enabled: !c.planning,
                  point: c.destination,
                  onSelected: (place) => _selectAddress(place, isDestination: true),
                ),
              if (c.shape == RouteShape.toDestination)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: SegmentedButton<PinTarget>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: PinTarget.start,
                        label: SegmentLabel(tr('Pin: Start')),
                        icon: Icon(Icons.flag),
                      ),
                      ButtonSegment(
                        value: PinTarget.destination,
                        label: SegmentLabel(tr('Pin: Ziel')),
                        icon: Icon(Icons.sports_score),
                      ),
                    ],
                    selected: {c.pin},
                    onSelectionChanged: (selection) => c.update((planner) => planner.pin = selection.single),
                  ),
                ),
              if (c.shape.repeats)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(tr('Wohin?'), style: LiquidText.label(context)),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final heading in [null, ...CompassDirection.values])
                            ChoiceChip(
                              label: Text(heading?.label ?? tr('Egal')),
                              tooltip: heading == null ? null : tr('Nach {0}', [heading.region]),
                              selected: c.heading == heading,
                              showCheckmark: false,
                              onSelected: (_) => c.update((planner) {
                                planner.heading = heading;
                                planner.clearResults();
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              if (c.shape == RouteShape.direction)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final direction in CompassDirection.values)
                        ChoiceChip(
                          label: Text(direction.label),
                          selected: c.direction == direction,
                          onSelected: (_) => c.update((planner) {
                            planner.direction = direction;
                            planner.clearResults();
                          }),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          FormSection(
            header: tr('Ziel'),
            footer: c.isDirect
                ? tr('Ohne Wunschdistanz ergibt sich die Länge aus dem Weg zum Ziel.')
                : tr(
                    'Der Planer passt die Wegpunkte an, bis die Distanz auf ±{0} % '
                    'stimmt (bei Strecken zum festen Ziel, soweit das Wegenetz es zulässt).',
                    [GermanFormat.decimal(RouteRequest.tolerance * 100)],
                  ),
            children: [
              if (c.isDirect)
                ListTile(
                  leading: const Icon(Icons.straighten),
                  title: Text(tr('Distanz')),
                  subtitle: Text(switch ((c.start, c.destination)) {
                    (final start?, final destination?) => tr('ca. {0}', [
                      RouteFormat.distance(RouteRequest.directEstimate(start, destination)),
                    ]),
                    _ => tr('ergibt sich aus dem Ziel'),
                  }),
                ),
              if (!c.isDirect) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
                  child: Row(
                    children: [
                      Expanded(child: Text(tr('Distanz'))),
                      SizedBox(
                        width: 72,
                        child: TextField(
                          controller: _distanceField,
                          textAlign: TextAlign.end,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            suffixText: Units.distanceUnit,
                          ),
                          onSubmitted: _setDistanceText,
                          onTapOutside: (_) => _setDistanceText(_distanceField.text),
                        ),
                      ),
                    ],
                  ),
                ),
                Slider(
                  value: c.kilometers.clamp(c.minKm, c.maxKm),
                  min: c.minKm,
                  max: c.maxKm,
                  divisions: ((c.maxKm - c.minKm) * (c.discipline.isBike ? 1 : 2)).round(),
                  label: Units.text('${_kmText(c.kilometers)} km'),
                  onChanged: (value) {
                    c.update((planner) {
                      final step = planner.discipline.isBike ? 1.0 : 0.5;
                      final shown = (Units.fromKilometers(value) / step).round() * step;
                      planner.kilometers = Units.toKilometers(shown).clamp(planner.minKm, planner.maxKm);
                      planner.clearResults();
                    });
                    _distanceField.text = _fieldText(c.kilometers);
                  },
                ),
              ],
              if (!c.shape.repeats)
                SwitchListTile(
                  title: Text(tr('Höhenmeter vorgeben')),
                  subtitle: Text(
                    c.wantsElevation ? tr('ca. {0} hm Anstieg', [c.elevation]) : tr('flach oder hügelig – egal'),
                  ),
                  value: c.wantsElevation,
                  onChanged: (value) => c.update((planner) {
                    planner.wantsElevation = value;
                    planner.clearResults();
                  }),
                ),
              if (c.wantsElevation && !c.shape.repeats)
                Slider(
                  value: c.elevation.toDouble().clamp(0, c.maxElevation.toDouble()),
                  max: c.maxElevation.toDouble(),
                  divisions: c.maxElevation ~/ (c.discipline.isBike ? 50 : 10),
                  label: Units.text('${c.elevation} hm'),
                  onChanged: (value) => c.update((planner) {
                    planner.elevation = value.round();
                    planner.clearResults();
                  }),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 16, LiquidSpacing.page, 4),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: c.planning ? null : () => unawaited(_plan()),
              icon: c.planning
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.route),
              label: Text(c.planning ? (c.progress ?? tr('Wird berechnet …')) : tr('Routen vorschlagen')),
            ),
          ),
          if (c.problem case final problem?)
            Padding(
              padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 12, LiquidSpacing.page, 0),
              child: LiquidCard(
                tint: AppColors.of(context).caution,
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(Icons.info_outline, color: AppColors.of(context).caution),
                    Expanded(child: Text(problem)),
                  ],
                ),
              ),
            ),
          if (c.notice case final notice?)
            Padding(
              padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 12, LiquidSpacing.page, 0),
              child: LiquidCard(
                tint: theme.colorScheme.primary,
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(Icons.info_outline, color: theme.colorScheme.primary),
                    Expanded(child: Text(notice)),
                  ],
                ),
              ),
            ),
          LiquidSwitcher(
            child: current == null
                ? const SizedBox.shrink(key: ValueKey('leer'))
                : _Results(
                    key: ValueKey(c.fitGeneration),
                    routes: c.routes,
                    selected: c.selected,
                    saved: c.saved,
                    onSelect: (index) {
                      c.select(index);
                      PlannerMap.fit(_map, Geo.thin(c.routes[index].points, 200));
                    },
                    onReroll: c.planning ? null : () => unawaited(_plan(reroll: true)),
                    onSave: (route) => unawaited(_save(route)),
                    onOpen: (route) => unawaited(_save(route, open: true)),
                    onAssign: (route) => unawaited(_assign(route)),
                  ),
          ),
        ],
      ),
    );
  }

  static IconData _shapeIcon(RouteShape shape) => switch (shape) {
    RouteShape.loop => Icons.loop,
    RouteShape.laps => Icons.repeat,
    RouteShape.outAndBack => Icons.swap_calls,
    RouteShape.toDestination => Icons.sports_score,
    RouteShape.direction => Icons.explore_outlined,
    RouteShape.drawn => Icons.draw_outlined,
  };

  String get _hint {
    final c = ref.read(routePlannerControllerProvider);
    final places = ref.read(mapServicesProvider).places;
    if (c.start == null) {
      return places
          ? tr('Start: Adresse eingeben, Standort nutzen oder Karte lange drücken.')
          : tr('Start: Standort nutzen oder Karte lange drücken.');
    }
    if (c.editingPins) {
      return c.pin == PinTarget.destination
          ? tr('Tippe auf die Karte für das neue Ziel.')
          : tr('Tippe auf die Karte für den neuen Start.');
    }
    if (c.pinsLocked) return tr('Antippen: Vollbild · lange drücken verschiebt den Start.');
    if (c.shape == RouteShape.toDestination && (c.destination == null || c.pin == PinTarget.destination)) {
      return places ? tr('Ziel: Adresse eingeben oder Karte lange drücken.') : tr('Ziel: Karte lange drücken.');
    }
    return tr('Antippen: Vollbild · lange drücken verschiebt den Start.');
  }

  void _setDistanceText(String text) {
    final c = ref.read(routePlannerControllerProvider);
    if (text.trim() == _fieldText(c.kilometers)) return;
    final entered = parseNumber(text);
    final value = entered == null ? null : Units.toKilometers(entered);
    c.update((planner) {
      if (value != null) planner.kilometers = value.clamp(planner.minKm, planner.maxKm).toDouble();
      planner.clearResults();
    });
    _distanceField.text = _fieldText(c.kilometers);
  }
}
