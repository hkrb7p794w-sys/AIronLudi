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
import '../../ui/state_views.dart';
import 'indoor_providers.dart';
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

/// Rolle › Strecken: eigene GPX-Strecken und Rennstrecken von Ironman und Challenge. Gibt die gewählte Strecke mit Wind
/// an die Rolle zurück (`Navigator.pop` mit [RouteRide]).
class IndoorRoutesScreen extends ConsumerStatefulWidget {
  const IndoorRoutesScreen({super.key, this.pickFile = pickRouteFile});

  final Future<PickedRouteFile?> Function() pickFile;

  @override
  ConsumerState<IndoorRoutesScreen> createState() => _IndoorRoutesScreenState();
}

class _IndoorRoutesScreenState extends ConsumerState<IndoorRoutesScreen> {
  /// Was gerade geladen wird: `import` oder die Kennung einer Rennstrecke.
  String? _busy;
  String? _error;

  /// Letzter Versuch, für „Erneut versuchen“.
  VoidCallback? _retry;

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
    return store.import(file.bytes, fileName: file.name);
  });

  Future<void> _course(RaceCourse course) async {
    if (course.download != null) {
      await _run(course.id, (store) => store.download(course));
      return;
    }
    await _open(course.source);
  }

  Future<void> _open(Uri url) async {
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Object {
      if (mounted) setState(() => _error = 'Die Seite ließ sich nicht öffnen.');
    }
  }

  Future<void> _openRoute(SavedIndoorRoute saved) async {
    final ride = await Navigator.of(context)
        .push<RouteRide>(MaterialPageRoute(builder: (_) => IndoorRouteDetailScreen(saved: saved)));
    if (ride != null && mounted) Navigator.of(context).pop(ride);
  }

  List<Widget> _courseRows(RaceCourse course) => [
    ListTile(
      key: ValueKey('rolle:rennen:${course.id}'),
      enabled: _busy == null,
      leading: const Icon(Icons.emoji_events_outlined),
      title: Text(course.name),
      subtitle: Text([course.distanceClass, ?course.note].join(' · ')),
      trailing: _busy == course.id
          ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(
              course.download != null ? Icons.download : Icons.open_in_new,
              semanticLabel: course.download != null ? 'Laden' : 'Seite öffnen',
            ),
      onTap: () => _course(course),
    ),
    if (course.trainingLap case final lap?)
      ListTile(
        key: ValueKey('rolle:training:${course.id}'),
        leading: const Icon(Icons.loop),
        title: Text('Trainingsrunde ${course.name}'),
        trailing: const Icon(Icons.open_in_new, semanticLabel: 'Seite öffnen'),
        onTap: () => _open(Uri.parse(lap)),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final routes = ref.watch(indoorRoutesProvider);
    final importing = _busy == 'import' || _busy == 'hoehen';
    return Scaffold(
      appBar: AppBar(title: const Text('Strecken')),
      body: ListView(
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
                      key: ValueKey('rolle:strecke:${saved.id}'),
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
              ListTile(
                key: const ValueKey('rolle:strecke-laden'),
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
            children: [
              for (final course in RaceCourses.all)
                if (RaceCourses.featured.contains(course.id)) ..._courseRows(course),
            ],
          ),
          FormSection(
            header: 'Weitere Rennen',
            footer:
                'Die Dateien kommen von den Veranstaltern. Wo es keinen direkten Download gibt, öffnet sich die Seite '
                'mit der Radstrecke: GPX dort laden und hier unter „Datei laden“ wählen. Hat die Datei keine Höhen, '
                'holt die App sie aus dem Geländemodell.',
            children: [
              for (final course in RaceCourses.all)
                if (!RaceCourses.featured.contains(course.id)) ..._courseRows(course),
            ],
          ),
        ],
      ),
    );
  }
}
