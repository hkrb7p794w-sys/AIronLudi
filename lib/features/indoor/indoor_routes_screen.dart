import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/edition.dart';
import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import 'indoor_providers.dart';
import 'indoor_race_catalog_screen.dart';
import 'indoor_route_detail_screen.dart';
import 'indoor_route_import.dart';
import 'indoor_route_views.dart';
import 'indoor_shared_routes.dart';

/// Gewählte Datei: Name und Inhalt.
typedef PickedRouteFile = ({String name, Uint8List bytes});

/// Dateiauswahl des Systems (GPX oder ZIP; jede Datei zulassen, weil iOS „gpx“ nicht überall kennt).
Future<PickedRouteFile?> pickRouteFile() async {
  final files = await FilePicker.pickFiles();
  final file = files.firstOrNull;
  final path = file?.path;
  if (file == null || path == null) return null;
  final length = await File(path).length();
  if (length > IndoorRouteStore.maxBytes) throw GpxFormatException(tr('Die Datei ist zu groß'));
  return (name: file.name, bytes: await File(path).readAsBytes());
}

/// Öffnet eine Seite im Browser des Systems.
Future<bool> openExternalUrl(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// AIronQuads › Strecken: eigene GPX-Strecken und Rennstrecken von Ironman und Challenge. Gibt die gewählte Strecke mit Wind
/// an AIronQuads zurück (`Navigator.pop` mit [RouteRide]).
class IndoorRoutesScreen extends ConsumerStatefulWidget {
  const IndoorRoutesScreen({super.key, this.pickFile = pickRouteFile, this.openUrl = openExternalUrl});

  final Future<PickedRouteFile?> Function() pickFile;
  final Future<bool> Function(Uri url) openUrl;

  @override
  ConsumerState<IndoorRoutesScreen> createState() => _IndoorRoutesScreenState();
}

class _IndoorRoutesScreenState extends ConsumerState<IndoorRoutesScreen> {
  /// Was gerade geladen wird: `import` oder die Kennung einer Rennstrecke.
  String? _busy;
  String? _error;

  /// Letzter Versuch, für „Erneut versuchen“.
  VoidCallback? _retry;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Auch Strecken, die vor dem Teilen oder ohne Konto gespeichert wurden, für alle mit Konto freigeben.
    unawaited(shareOwnRoutes(ref));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Lädt eine Strecke und gibt sie zurück (`null` bei Fehler oder ohne Auswahl).
  Future<SavedIndoorRoute?> _run(String busy, Future<SavedIndoorRoute?> Function(IndoorRouteStore store) action) async {
    setState(() {
      _busy = busy;
      _error = null;
      _retry = () => unawaited(_run(busy, action));
    });
    final store = ref.read(indoorRouteStoreProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await action(store);
      if (picked == null) return null;
      final (complete, message) = await completeRouteImport(
        ref,
        picked,
        onHeights: () {
          if (mounted) setState(() => _busy = 'hoehen');
        },
      );
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      return complete;
    } on Object catch (error) {
      _error = error is AIClientError ? sharedRouteError(error) : routeImportError(error);
      return null;
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _import() => _run('import', (store) async {
    final file = await widget.pickFile();
    if (file == null) return null;
    final saved = await store.import(
      file.bytes,
      fileName: file.name,
      courseId: ref.read(pendingRaceCourseProvider)?.id,
    );
    ref.read(pendingRaceCourseProvider.notifier).set(null);
    return saved;
  });

  /// Gespeicherte Strecke eines Rennens, falls schon eine Datei dazu geladen ist.
  SavedIndoorRoute? _savedFor(RaceCourse course) =>
      IndoorRouteStore.byCourse(ref.read(indoorRoutesProvider).value ?? const [])[course.id];

  /// Geteilte Strecke eines Rennens (die neueste), falls jemand mit Konto sie geladen hat.
  SharedRoute? _sharedFor(RaceCourse course) =>
      SharedRoute.byCourse(ref.read(sharedRoutesProvider).value ?? const [])[course.id];

  /// Geteilte Strecke laden, speichern und öffnen.
  Future<void> _loadShared(SharedRoute shared) async {
    final saved = await _run(shared.id, (_) => ref.read(sharedRouteServiceProvider).download(shared));
    if (saved != null && mounted) await _openRoute(saved);
  }

  Future<void> _course(RaceCourse course) async {
    // Strecke schon gespeichert: Das Rennen öffnet sie statt der Seite mit der Radstrecke.
    if (_savedFor(course) case final saved?) return _openRoute(saved);
    // Hat sie jemand geteilt, gleich diese laden.
    if (_sharedFor(course) case final shared?) {
      final saved = await _run(course.id, (_) => ref.read(sharedRouteServiceProvider).download(shared));
      if (saved != null && mounted) await _openRoute(saved);
      return;
    }
    if (course.download != null) {
      await _run(course.id, (store) => store.download(course));
      return;
    }
    ref.read(pendingRaceCourseProvider.notifier).set(course);
    // Nach oben zu „Datei laden“, wo die Zuordnung steht.
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(0, duration: LiquidMotion.of(context, LiquidMotion.medium), curve: LiquidMotion.easeOut),
      );
    }
    await _open(course.source);
  }

  Future<void> _open(Uri url) async {
    var opened = false;
    try {
      opened = await widget.openUrl(url);
    } on Object {
      opened = false;
    }
    if (!opened && mounted) setState(() => _error = tr('Die Seite ließ sich nicht öffnen.'));
  }

  Future<void> _catalog([RaceFilter filter = RaceFilter.all]) async {
    final course = await Navigator.of(context).push<RaceCourse>(
      MaterialPageRoute(
        builder: (_) => IndoorRaceCatalogScreen(openUrl: _open, filter: filter),
      ),
    );
    if (course != null && mounted) await _course(course);
  }

  Future<void> _openRoute(SavedIndoorRoute saved) async {
    final ride = await Navigator.of(context)
        .push<RouteRide>(MaterialPageRoute(builder: (_) => IndoorRouteDetailScreen(saved: saved)));
    if (ride != null && mounted) Navigator.of(context).pop(ride);
  }

  List<Widget> _courseRows(RaceCourse course, SavedIndoorRoute? saved, SharedRoute? shared) => raceCourseRows(
    course,
    saved: saved,
    shared: shared,
    onTap: _busy == null ? () => _course(course) : null,
    onOpen: _open,
    time: ref.watch(routeTimeProvider),
    busy: _busy == course.id,
  );

  @override
  Widget build(BuildContext context) {
    final routes = ref.watch(indoorRoutesProvider);
    final pending = ref.watch(pendingRaceCourseProvider);
    final raceRoutes = IndoorRouteStore.byCourse(routes.value ?? const []);
    final sharedRaces = SharedRoute.byCourse(ref.watch(sharedRoutesProvider).value ?? const []);
    final time = ref.watch(routeTimeProvider);
    final importing = _busy == 'import' || _busy == 'hoehen';
    return Scaffold(
      appBar: AppBar(title: Text(tr('Strecken'))),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_error case final error?)
            FormSection(
              children: [ErrorNotice(title: tr('Strecke nicht geladen'), message: error, onRetry: _retry ?? _import)],
            ),
          FormSection(
            header: tr('Meine Strecken'),
            footer: tr('GPX-Datei oder ZIP mit GPX, z. B. die Radstrecke von der Seite deines Rennens.'),
            children: [
              ...switch (routes) {
                AsyncData(:final value) when value.isEmpty => [
                  EmptyNotice(
                    text: tr('Noch keine Strecke gespeichert.'),
                    action: tr('Datei laden'),
                    icon: Icons.map_outlined,
                    onAction: _import,
                  ),
                ],
                AsyncData(:final value) => [
                  for (final saved in value)
                    ListTile(
                      key: ValueKey('quads:strecke:${saved.id}'),
                      leading: const Icon(Icons.route_outlined),
                      title: Text(saved.title),
                      subtitle: Text(
                        [
                          routeFacts(
                            length: saved.length,
                            gain: saved.elevationGain,
                            isLoop: saved.isLoop,
                            time: time(saved.length, saved.elevationGain),
                          ),
                          if (saved.heights == RouteHeights.none) tr('ohne Höhen'),
                          if (saved.private) tr('nur für mich'),
                          if (saved.sharedBy case final by? when by.isNotEmpty) tr('von {0}', [by]),
                        ].join(' · '),
                      ),
                      trailing: const DisclosureChevron(),
                      onTap: () => _openRoute(saved),
                    ),
                ],
                AsyncError() => [
                  ErrorNotice(
                    title: tr('Strecken nicht geladen'),
                    message: tr('Die gespeicherten Strecken ließen sich nicht lesen.'),
                    onRetry: () => ref.invalidate(indoorRoutesProvider),
                  ),
                ],
                _ => [const LoadingNotice()],
              },
              if (pending case final course?)
                ListTile(
                  key: const ValueKey('quads:zuordnung'),
                  leading: const Icon(Icons.flag_outlined),
                  title: Text(tr('Nächste Datei: {0}', [course.label])),
                  subtitle: Text(
                    course.onRideWithGps
                        ? tr(
                            'Bei Ride with GPS anmelden (kostenlos), die Strecke als GPX exportieren und mit „Teilen › '
                            'AIronLudi“ öffnen – oder hier unter „Datei laden“ wählen.',
                          )
                        : tr(
                            'Radstrecke auf der geöffneten Seite laden und antippen oder hier unter „Datei laden“ wählen.',
                          ),
                  ),
                  trailing: IconButton(
                    key: const ValueKey('quads:zuordnung-aufheben'),
                    icon: const Icon(Icons.close),
                    tooltip: tr('Zuordnung aufheben'),
                    onPressed: () => ref.read(pendingRaceCourseProvider.notifier).set(null),
                  ),
                ),
              ListTile(
                key: const ValueKey('quads:strecke-laden'),
                enabled: _busy == null,
                leading: importing
                    ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.file_open_outlined),
                title: Text(tr('Datei laden')),
                subtitle: Text(_busy == 'hoehen' ? tr('Höhen aus dem Geländemodell …') : tr('GPX oder ZIP')),
                onTap: _import,
              ),
            ],
          ),
          SharedRoutesSection(
            saved: routes.value ?? const [],
            busy: _busy,
            onLoad: _busy == null ? _loadShared : null,
            onImport: _import,
          ),
          if (ref.watch(editionProvider).hasRaceCatalog)
            FormSection(
              header: tr('Deine Rennen'),
              footer: tr(
                'Hat jemand mit AIronLudi-Konto die Strecke schon geteilt, lädt die App sie direkt. Sonst laden Roth '
                'und Mallorca 312 sie beim Veranstalter, Almere öffnet dessen Seite. Bei den übrigen öffnet sich die Radstrecke bei '
                'Ride with GPS: mit kostenlosem Konto als GPX exportieren und mit „Teilen › AIronLudi“ öffnen oder '
                'hier unter „Datei laden“ wählen. Hat die Datei keine Höhen, holt die App sie aus dem Geländemodell. '
                'Danach öffnet das Rennen die gespeicherte Strecke.',
              ),
              children: [
                for (final course in RaceCourses.all)
                  if (RaceCourses.featured.contains(course.id))
                    ..._courseRows(course, raceRoutes[course.id], sharedRaces[course.id]),
                ListTile(
                  key: const ValueKey('quads:tour-de-france'),
                  enabled: _busy == null,
                  leading: const Icon(Icons.directions_bike),
                  title: const Text(CyclingCourses.tour),
                  subtitle: Text(tr('Alle 21 Etappen')),
                  trailing: const DisclosureChevron(),
                  onTap: () => _catalog(RaceFilter.tourDeFrance),
                ),
                ListTile(
                  key: const ValueKey('quads:alle-rennen'),
                  enabled: _busy == null,
                  leading: const Icon(Icons.list_alt),
                  title: Text(tr('Alle Rennen')),
                  subtitle: Text(tr('{0} Rennen: Ironman, 70.3, Challenge und Radrennen', [RaceCourses.all.length])),
                  trailing: const DisclosureChevron(),
                  onTap: _catalog,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
