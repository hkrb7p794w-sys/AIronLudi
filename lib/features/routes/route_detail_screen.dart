import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../endurance/endurance_controller.dart';
import '../record/record_screen.dart';
import 'follow_route_screen.dart';
import 'offline_map_card.dart';
import 'route_parts.dart';
import 'route_surface_card.dart';
import 'route_weather_card.dart';

/// Gespeicherte Route: Karte, Kennzahlen, Höhenprofil; übernehmen in eine Einheit, exportieren, umbenennen, löschen.
class RouteDetailScreen extends ConsumerStatefulWidget {
  const RouteDetailScreen({super.key, required this.routeID});

  final String routeID;

  @override
  ConsumerState<RouteDetailScreen> createState() => _RouteDetailScreenState();
}

class _RouteDetailScreenState extends ConsumerState<RouteDetailScreen> {
  /// Route wird gerade für AIronQuads gespeichert.
  bool _toTrainerBusy = false;

  final _map = MapController();

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(routeStoreProvider);
    final route = store.route(widget.routeID);
    if (route == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(tr('Diese Route gibt es nicht mehr.'))),
      );
    }
    final planned = plannedLabel(route);
    return Scaffold(
      appBar: AppBar(
        title: Text(route.name, overflow: TextOverflow.ellipsis),
        actions: [
          PopupMenuButton<String>(
            tooltip: tr('Mehr'),
            onSelected: (action) => switch (action) {
              'rename' => _rename(route),
              'delete' => _delete(route),
              _ => null,
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'rename', child: Text(tr('Umbenennen'))),
              PopupMenuItem(value: 'delete', child: Text(tr('Löschen'))),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 8, LiquidSpacing.page, 32),
        children: [
          PlannerMap(
            controller: _map,
            start: route.points.first,
            destination: route.isLoop ? null : route.points.last,
            routes: [route],
            selected: route,
            onTap: (_) => unawaited(
              FullscreenRouteMap.open(
                context,
                start: route.points.first,
                destination: route.isLoop ? null : route.points.last,
                routes: [route],
                title: route.name,
              ),
            ),
            routingSource: route.engine.isEmpty ? null : route.engine,
          ),
          const SizedBox(height: LiquidSpacing.l),
          LiquidCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: LiquidSpacing.m,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    AppChip(text: route.discipline.label, color: variantColor(route.variant)),
                    AppChip(
                      text: route.request.shape == RouteShape.drawn ? route.originLabel : route.headline,
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                    if (route.request.preferences.isNotEmpty)
                      AppChip(
                        text: RoutePreference.describe(route.request.preferences),
                        color: Theme.of(context).colorScheme.tertiary,
                      ),
                  ],
                ),
                RouteStatsRow(route: route),
                if (showsHeights(ref, route)) ElevationProfileChart(route: route),
                if (ref.watch(routePoisProvider(route)).value case final pois? when pois.isNotEmpty)
                  Row(
                    spacing: 8,
                    children: [
                      Icon(Icons.place_outlined, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
                      Expanded(child: Text(tr('Unterwegs: {0}', [PoiFormat.summary(pois)]))),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: LiquidSpacing.m),
          RouteSurfaceCard(route: route),
          OfflineMapCard(route: route),
          if (!route.isCompleted) ...[
            const SizedBox(height: LiquidSpacing.m),
            RouteWeatherCard(
              route: route,
              onReverse: (reversed) => unawaited(saveReversedRoute(context, ref, reversed)),
            ),
          ],
          FormSection(
            header: tr('Training'),
            footer: planned == null
                ? tr(
                    'Übernimm die Route in eine Einheit des Ausdauerplans oder lege einen Tag fest – sie erscheint dann '
                    'unter „Heute“.',
                  )
                : null,
            children: [
              ListTile(
                leading: const Icon(Icons.event_available),
                title: Text(planned ?? tr('In Einheit übernehmen')),
                subtitle: planned == null ? null : Text(tr('Antippen zum Ändern')),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(assignRouteToSession(context, ref, route)),
              ),
              if (route.isCompleted)
                ListTile(
                  leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
                  title: Text(
                    tr(
                      'Erledigt am {0}'
                      '{1}',
                      [
                        GermanFormat.date(CalendarDay.fromDate(route.completedAt!.toLocal())),
                        route.activityID == null ? '' : tr(' (Aktivität erkannt)'),
                      ],
                    ),
                  ),
                  subtitle: Text(tr('Antippen holt die Route zurück in die Planung.')),
                  onTap: () => unawaited(ref.read(routeStoreProvider).setCompleted(route, completed: false)),
                )
              else
                ListTile(
                  leading: const Icon(Icons.task_alt),
                  title: Text(tr('Als erledigt markieren')),
                  subtitle: Text(tr('Die Route wandert ins Archiv.')),
                  onTap: () => unawaited(ref.read(routeStoreProvider).setCompleted(route, completed: true)),
                ),
            ],
          ),
          FormSection(
            footer: tr(
              'Aufzeichnen misst Strecke, Zeit und Pace mit dem Telefon, sagt jede Runde an und speichert die '
              'Aktivität im Verlauf – mit Abbiegehinweisen wie bei „Route folgen“.',
            ),
            children: [
              ListTile(
                key: const ValueKey('route:aufzeichnen'),
                leading: const Icon(Icons.radio_button_checked),
                title: Text(route.discipline.isBike ? tr('Abfahren und aufzeichnen') : tr('Ablaufen und aufzeichnen')),
                trailing: const DisclosureChevron(),
                onTap: () => RecordScreen.open(context, ref, route: route),
              ),
            ],
          ),
          FormSection(
            footer: tr(
              'Zeigt deinen Standort live auf der Route, die Restdistanz und warnt mit Vibration, wenn du die '
              'Route verlässt – auch bei gesperrtem Bildschirm (dann als Mitteilung). Beenden stoppt die Ortung.',
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.navigation),
                title: Text(tr('Route folgen')),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => FollowRouteScreen(route: route)),
                  ),
                ),
              ),
            ],
          ),
          if (route.discipline.isBike)
            FormSection(
              footer: tr(
                'Speichert die Route unter AIronQuads › Strecke fahren: Der Smart-Trainer stellt die Steigung aus dem '
                'Höhenprofil ein, dazu Wind und Schaltung wie draußen.',
              ),
              children: [
                ListTile(
                  key: const ValueKey('route:rolle'),
                  enabled: !_toTrainerBusy,
                  leading: _toTrainerBusy
                      ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.directions_bike),
                  title: Text(tr('In AIronQuads fahren')),
                  onTap: () => unawaited(_toTrainer(route)),
                ),
              ],
            ),
          FormSection(
            header: tr('Export'),
            footer: tr('GPX für Uhren, Radcomputer und Karten-Apps; FIT-Kurs für Garmin (z. B. über Garmin Connect).'),
            children: [
              Builder(
                builder: (context) => ListTile(
                  leading: const Icon(Icons.watch_outlined),
                  title: Text(tr('An Uhr senden')),
                  subtitle: Text(tr('Garmin, Apple Watch, Coros, Suunto, Polar, Wahoo')),
                  trailing: const DisclosureChevron(),
                  onTap: () => unawaited(showSendToWatchSheet(context, route)),
                ),
              ),
              Builder(
                builder: (context) => ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: Text(tr('Als GPX teilen')),
                  onTap: () => unawaited(shareRoute(context, route, fit: false)),
                ),
              ),
              Builder(
                builder: (context) => ListTile(
                  leading: const Icon(Icons.watch),
                  title: Text(tr('Als FIT-Kurs teilen')),
                  onTap: () => unawaited(shareRoute(context, route, fit: true)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Route als Strecke in AIronQuads speichern; fehlen Höhen, kommen sie aus dem Geländemodell.
  Future<void> _toTrainer(PlannedRoute route) async {
    final messenger = ScaffoldMessenger.of(context);
    final store = ref.read(indoorRouteStoreProvider);
    setState(() => _toTrainerBusy = true);
    String message;
    try {
      var saved = await store.importPoints(route.points, title: route.name);
      message = tr('„{0}“ liegt jetzt unter AIronQuads › Strecke fahren.', [saved.title]);
      if (saved.heights == RouteHeights.none) {
        final released = await ref.read(confirmedMapServicesProvider)();
        try {
          if (released?.height ?? true) {
            saved = await store.fillHeights(saved, ref.read(routingBackendProvider).elevations);
          }
        } on Object {
          message = tr(
            '„{0}“ liegt unter AIronQuads › Strecke fahren, noch ohne Höhen. Dort lassen sie sich '
            'später laden.',
            [saved.title],
          );
        }
      }
    } on Object {
      message = tr('Die Route ließ sich nicht für AIronQuads speichern. Versuche es erneut.');
    }
    if (mounted) setState(() => _toTrainerBusy = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _rename(PlannedRoute route) async {
    final name = await showTextDialog<String>(
      context,
      initial: route.name,
      title: tr('Route umbenennen'),
      content: (context, controller) =>
          TextField(controller: controller, autofocus: true, textCapitalization: TextCapitalization.sentences),
      actions: (context, controller) => [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Abbrechen'))),
        FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: Text(tr('Sichern'))),
      ],
    );
    if (name == null || name.isEmpty) return;
    route.name = name;
    await ref.read(routeStoreProvider).save(route);
  }

  Future<void> _delete(PlannedRoute route) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Route löschen?')),
        content: Text(tr('„{0}“ wird entfernt.', [route.name])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Abbrechen'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Löschen'))),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(routeStoreProvider).delete(route.id);
    // Mit der Route verschwindet auch der einzige Weg, ihre Offline-Karte zu löschen.
    final offline = ref.read(offlineMapStoreProvider)..cancel(route.id);
    await offline.remove(route.id);
    if (mounted) Navigator.of(context).pop();
  }
}

/// Wählt eine Einheit (Ausdauerplan, passende Sportart, nächste 14 Tage) oder einen Tag und speichert die Route
/// mit dieser Zuordnung. Ungespeicherte Vorschläge werden dabei gespeichert.
Future<bool> assignRouteToSession(BuildContext context, WidgetRef ref, PlannedRoute route) async {
  final plan = ref.read(enduranceControllerProvider).plan;
  // Spaziergänge haben keine Einheiten im Ausdauerplan: nur Tag wählen.
  final sport = switch (route.discipline) {
    RouteDiscipline.run => EnduranceSport.run,
    RouteDiscipline.roadBike || RouteDiscipline.gravel => EnduranceSport.bike,
    RouteDiscipline.walk => null,
  };
  final today = CalendarDay.today();
  final slots = [
    if (plan != null)
      for (var offset = 0; offset < 14; offset++)
        for (final slot in plan.slotsOn(today.adding(offset)))
          if (sport != null && !slot.current.isRest && slot.current.sport == sport) slot,
  ];
  final choice = await showModalBottomSheet<_Assignment>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(tr('In Einheit übernehmen'), style: Theme.of(context).textTheme.titleLarge),
            ),
            ListTile(
              leading: const Icon(Icons.today),
              title: Text(tr('Heute')),
              onTap: () => Navigator.pop(context, _Assignment(day: today)),
            ),
            for (final slot in slots)
              ListTile(
                leading: const Icon(Icons.event_note),
                title: Text(slot.current.title),
                subtitle: Text(
                  tr('{0} · {1} min', [
                    slot.day == today ? tr('Heute') : GermanFormat.date(slot.day),
                    slot.current.minutes,
                  ]),
                ),
                onTap: () =>
                    Navigator.pop(context, _Assignment(day: slot.day, slotID: slot.id, slotTitle: slot.current.title)),
              ),
            ListTile(
              leading: const Icon(Icons.calendar_month),
              title: Text(tr('Anderen Tag wählen …')),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  firstDate: today.referenceDate.toLocal(),
                  lastDate: today.adding(365).referenceDate.toLocal(),
                  initialDate: today.referenceDate.toLocal(),
                  locale: pickerLocale,
                );
                if (picked != null && context.mounted) {
                  Navigator.pop(context, _Assignment(day: CalendarDay.fromDate(picked)));
                }
              },
            ),
            if (route.plannedDay != null)
              ListTile(
                leading: const Icon(Icons.event_busy),
                title: Text(tr('Zuordnung entfernen')),
                onTap: () => Navigator.pop(context, const _Assignment(day: null)),
              ),
            if (plan == null)
              Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Text(tr('Mit einem Ausdauerplan erscheinen hier auch die kommenden Einheiten.')),
              ),
          ],
        ),
      ),
    ),
  );
  if (choice == null) return false;
  route
    ..plannedDay = choice.day
    ..slotID = choice.slotID
    ..slotTitle = choice.slotTitle;
  await ref.read(routeStoreProvider).save(route);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(choice.day == null ? tr('Zuordnung entfernt.') : tr('{0} – gespeichert.', [plannedLabel(route)])),
      ),
    );
  }
  return true;
}

final class _Assignment {
  const _Assignment({required this.day, this.slotID, this.slotTitle});

  final CalendarDay? day;
  final String? slotID;
  final String? slotTitle;
}
