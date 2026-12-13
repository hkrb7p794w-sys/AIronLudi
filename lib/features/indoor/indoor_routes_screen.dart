import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/providers.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import 'indoor_providers.dart';
import 'indoor_race_catalog_screen.dart';
import 'indoor_route_detail_screen.dart';
import 'indoor_route_views.dart';

/// Gewählte Datei: Name und Inhalt.
typedef PickedRouteFile = ({String name, Uint8List bytes});

/// Dateiauswahl des Systems (GPX oder ZIP; jede Datei zulassen, weil iOS „gpx“ nicht überall kennt).
Future<PickedRouteFile?> pickRouteFile() async {
  final files = await FilePicker.pickFiles();
  final file = files.firstOrNull;
  final path = file?.path;
  if (file == null || path == null) return null;
  final length = await File(path).length();
  if (length > IndoorRouteStore.maxBytes) throw const GpxFormatException('Die Datei ist zu groß');
  return (name: file.name, bytes: await File(path).readAsBytes());
}

/// Öffnet eine Seite im Browser des Systems.
Future<bool> openExternalUrl(Uri url) => launchUrl(url, mode: LaunchMode.externalApplication);

/// AIronSquads › Strecken: eigene GPX-Strecken und Rennstrecken von Ironman und Challenge. Gibt die gewählte Strecke mit Wind
/// an AIronSquads zurück (`Navigator.pop` mit [RouteRide]).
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

  /// Rennen, dessen Seite zuletzt geöffnet wurde: die nächste geladene Datei bekommt seinen Namen.
  RaceCourse? _pending;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run(String busy, Future<SavedIndoorRoute?> Function(IndoorRouteStore store) action) async {
    setState(() {
      _busy = busy;
      _error = null;
      _retry = () => unawaited(_run(busy, action));
    });
    final store = ref.read(indoorRouteStoreProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await action(store);
      if (picked case var saved?) {
        ref.invalidate(indoorRoutesProvider);
        var message = '„${saved.title}“ gespeichert';
        if (saved.heights == RouteHeights.none) {
          // Datei ohne Höhen: gleich aus dem Geländemodell holen, sonst wäre die Strecke flach.
          if (mounted) setState(() => _busy = 'hoehen');
          try {
            saved = await store.fillHeights(saved, ref.read(routingBackendProvider).elevations);
            ref.invalidate(indoorRoutesProvider);
            message = '„${saved.title}“ gespeichert, Höhen aus dem Geländemodell';
          } on Object {
            message = '„${saved.title}“ gespeichert, aber ohne Höhen. Öffne die Strecke, um sie später zu laden.';
          }
        }
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    } on GpxFormatException catch (error) {
      _error = '${error.message}. Wähle eine GPX-Datei oder ein ZIP mit einer GPX-Datei.';
    } on IndoorRouteDownloadException catch (error) {
      _error = '${error.message} Prüfe die Verbindung oder lade die Datei auf der Seite des Veranstalters.';
    } on Object {
      _error = 'Die Datei ließ sich nicht lesen. Wähle eine GPX-Datei oder ein ZIP mit einer GPX-Datei.';
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _import() => _run('import', (store) async {
    final file = await widget.pickFile();
    if (file == null) return null;
    final saved = await store.import(file.bytes, fileName: file.name, courseId: _pending?.id);
    if (mounted) setState(() => _pending = null);
    return saved;
  });

  Future<void> _course(RaceCourse course) async {
    if (course.download != null) {
      await _run(course.id, (store) => store.download(course));
      return;
    }
    setState(() => _pending = course);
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
    if (!opened && mounted) setState(() => _error = 'Die Seite ließ sich nicht öffnen.');
  }

  Future<void> _catalog() async {
    final course = await Navigator.of(context)
        .push<RaceCourse>(MaterialPageRoute(builder: (_) => IndoorRaceCatalogScreen(openUrl: _open)));
    if (course != null && mounted) await _course(course);
  }

  Future<void> _openRoute(SavedIndoorRoute saved) async {
    final ride = await Navigator.of(context)
        .push<RouteRide>(MaterialPageRoute(builder: (_) => IndoorRouteDetailScreen(saved: saved)));
    if (ride != null && mounted) Navigator.of(context).pop(ride);
  }

  List<Widget> _courseRows(RaceCourse course) => raceCourseRows(
    course,
    onTap: _busy == null ? () => _course(course) : null,
    onOpen: _open,
    busy: _busy == course.id,
  );

  @override
  Widget build(BuildContext context) {
    final routes = ref.watch(indoorRoutesProvider);
    final importing = _busy == 'import' || _busy == 'hoehen';
    return Scaffold(
      appBar: AppBar(title: const Text('Strecken')),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_error case final error?)
            FormSection(
              children: [ErrorNotice(title: 'Strecke nicht geladen', message: error, onRetry: _retry ?? _import)],
            ),
          FormSection(
            header: 'Meine Strecken',
            footer: 'GPX-Datei oder ZIP mit GPX, z. B. die Radstrecke von der Seite deines Rennens.',
            children: [
              ...switch (routes) {
                AsyncData(:final value) when value.isEmpty => [
                  EmptyNotice(
                    text: 'Noch keine Strecke gespeichert.',
                    action: 'Datei laden',
                    icon: Icons.map_outlined,
                    onAction: _import,
                  ),
                ],
                AsyncData(:final value) => [
                  for (final saved in value)
                    ListTile(
                      key: ValueKey('squads:strecke:${saved.id}'),
                      leading: const Icon(Icons.route_outlined),
                      title: Text(saved.title),
                      subtitle: Text(
                        [
                          routeFacts(length: saved.length, gain: saved.elevationGain, isLoop: saved.isLoop),
                          if (saved.heights == RouteHeights.none) 'ohne Höhen',
                        ].join(' · '),
                      ),
                      trailing: const DisclosureChevron(),
                      onTap: () => _openRoute(saved),
                    ),
                ],
                AsyncError() => [
                  ErrorNotice(
                    title: 'Strecken nicht geladen',
                    message: 'Die gespeicherten Strecken ließen sich nicht lesen.',
                    onRetry: () => ref.invalidate(indoorRoutesProvider),
                  ),
                ],
                _ => [const LoadingNotice()],
              },
              if (_pending case final course?)
                ListTile(
                  key: const ValueKey('squads:zuordnung'),
                  leading: const Icon(Icons.flag_outlined),
                  title: Text('Nächste Datei: ${course.name}'),
                  subtitle: const Text(
                    'Radstrecke auf der geöffneten Seite laden und hier unter „Datei laden“ wählen.',
                  ),
                  trailing: IconButton(
                    key: const ValueKey('squads:zuordnung-aufheben'),
                    icon: const Icon(Icons.close),
                    tooltip: 'Zuordnung aufheben',
                    onPressed: () => setState(() => _pending = null),
                  ),
                ),
              ListTile(
                key: const ValueKey('squads:strecke-laden'),
                enabled: _busy == null,
                leading: importing
                    ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.file_open_outlined),
                title: const Text('Datei laden'),
                subtitle: Text(_busy == 'hoehen' ? 'Höhen aus dem Geländemodell …' : 'GPX oder ZIP'),
                onTap: _import,
              ),
            ],
          ),
          FormSection(
            header: 'Deine Rennen',
            footer:
                'Die Dateien kommen von den Veranstaltern. Wo es keinen direkten Download gibt, öffnet sich die Seite '
                'mit der Radstrecke bzw. die Suche danach: GPX dort laden und hier unter „Datei laden“ wählen. Hat die '
                'Datei keine Höhen, holt die App sie aus dem Geländemodell.',
            children: [
              for (final course in RaceCourses.all)
                if (RaceCourses.featured.contains(course.id)) ..._courseRows(course),
              ListTile(
                key: const ValueKey('squads:alle-rennen'),
                enabled: _busy == null,
                leading: const Icon(Icons.list_alt),
                title: const Text('Alle Rennen'),
                subtitle: Text('${RaceCourses.all.length} Rennen von Ironman, Ironman 70.3 und Challenge'),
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
