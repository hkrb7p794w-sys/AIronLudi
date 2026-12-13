import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/trainer/indoor_route_store.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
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

/// Rolle › Strecken: eigene GPX-Strecken und Rennstrecken von Ironman und Challenge. Gibt die gewählte Strecke an die
/// Rolle zurück (`Navigator.pop`).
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
      final saved = await action(store);
      if (saved != null) {
        ref.invalidate(indoorRoutesProvider);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('„${saved.title}“ gespeichert')));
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
    final route = await Navigator.of(context)
        .push<IndoorRoute>(MaterialPageRoute(builder: (_) => IndoorRouteDetailScreen(saved: saved)));
    if (route != null && mounted) Navigator.of(context).pop(route);
  }

  @override
  Widget build(BuildContext context) {
    final routes = ref.watch(indoorRoutesProvider);
    final importing = _busy == 'import';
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
                      subtitle: Text(routeFacts(length: saved.length, gain: saved.elevationGain, isLoop: saved.isLoop)),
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
                subtitle: const Text('GPX oder ZIP'),
                onTap: _import,
              ),
            ],
          ),
          FormSection(
            header: 'Rennstrecken',
            footer:
                'Die Dateien kommen von den Veranstaltern. Wo es keinen direkten Download gibt, öffnet sich die Seite '
                'mit der Radstrecke: GPX dort laden und hier unter „Datei laden“ wählen.',
            children: [
              for (final course in RaceCourses.all) ...[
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
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Vorschau einer Strecke: Karte, Höhenprofil, Glättung; „Losfahren“ gibt sie an die Rolle zurück.
class IndoorRouteDetailScreen extends ConsumerStatefulWidget {
  const IndoorRouteDetailScreen({super.key, required this.saved});

  final SavedIndoorRoute saved;

  @override
  ConsumerState<IndoorRouteDetailScreen> createState() => _IndoorRouteDetailScreenState();
}

class _IndoorRouteDetailScreenState extends ConsumerState<IndoorRouteDetailScreen> {
  late final SettingsStore _settings = ref.read(settingsStoreProvider);
  late int _smoothing = (_settings.intValue(SettingsKeys.trainerSmoothing) ?? RouteSmoothing.defaultLevel).clamp(
    0,
    RouteSmoothing.maxLevel,
  );
  late Future<IndoorRoute> _route = _load();

  Future<IndoorRoute> _load() => ref.read(indoorRouteStoreProvider).load(widget.saved, smoothing: _smoothing);

  void _setSmoothing(int level) {
    if (level == _smoothing) return;
    unawaited(_settings.setInt(SettingsKeys.trainerSmoothing, level));
    setState(() {
      _smoothing = level;
      _route = _load();
    });
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Strecke löschen?'),
        content: Text('„${widget.saved.title}“ wird von diesem Telefon gelöscht.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Löschen')),
        ],
      ),
    );
    if (!(confirmed ?? false) || !mounted) return;
    await ref.read(indoorRouteStoreProvider).delete(widget.saved.id);
    ref.invalidate(indoorRoutesProvider);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final ready =
        ref.watch(trainerDevicesProvider.select((devices) => devices.trainerState)) == TrainerLinkState.connected;
    return Scaffold(
      appBar: AppBar(title: Text(widget.saved.title)),
      body: FutureBuilder<IndoorRoute>(
        future: _route,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ListView(
              children: [
                FormSection(
                  children: [
                    ErrorNotice(
                      title: 'Strecke nicht geladen',
                      message: 'Die Datei ließ sich nicht lesen. Lösche die Strecke und lade sie neu.',
                      onRetry: () => setState(() => _route = _load()),
                    ),
                  ],
                ),
              ],
            );
          }
          final route = snapshot.data;
          if (route == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.s, LiquidSpacing.page, 32),
            children: [
              IndoorRouteMap(route: route),
              const SizedBox(height: LiquidSpacing.m),
              LiquidCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: LiquidSpacing.l,
                      runSpacing: LiquidSpacing.s,
                      children: [
                        LiquidMetric(value: GermanFormat.decimal(route.length / 1000), unit: 'km', label: 'Länge'),
                        LiquidMetric(value: '${route.elevationGain.round()}', unit: 'hm', label: 'Bergauf'),
                        LiquidMetric(value: GermanFormat.decimal(route.steepest), unit: '%', label: 'Steilste Stelle'),
                      ],
                    ),
                    const SizedBox(height: LiquidSpacing.m),
                    IndoorElevationProfile(route: route),
                    if (route.isLoop) ...[
                      const SizedBox(height: LiquidSpacing.s),
                      Text(
                        'Rundkurs: nach dem Ziel geht es in die nächste Runde.',
                        style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                      ),
                    ],
                  ],
                ),
              ),
              if (route.hasElevation) ...[
                const SizedBox(height: LiquidSpacing.m),
                LiquidCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Höhen glätten', style: AppText.headline(context)),
                      Text(
                        _smoothing == 0
                            ? 'Aus: Höhen wie in der Datei.'
                            : 'Stufe $_smoothing von ${RouteSmoothing.maxLevel}: GPS-Zacken werden ausgeglichen, '
                                  'die Steigung fühlt sich ruhiger an.',
                        style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                      ),
                      Slider(
                        key: const ValueKey('rolle:glaettung'),
                        max: RouteSmoothing.maxLevel.toDouble(),
                        divisions: RouteSmoothing.maxLevel,
                        value: _smoothing.toDouble(),
                        label: _smoothing == 0 ? 'Aus' : '$_smoothing',
                        semanticFormatterCallback: (value) =>
                            value == 0 ? 'Glättung aus' : 'Glättung Stufe ${value.round()}',
                        onChanged: (value) => _setSmoothing(value.round()),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: LiquidSpacing.l),
              FilledButton.icon(
                key: const ValueKey('rolle:losfahren'),
                onPressed: ready ? () => Navigator.of(context).pop(route) : null,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Losfahren'),
              ),
              if (!ready)
                Padding(
                  padding: const EdgeInsets.only(top: LiquidSpacing.s),
                  child: Text(
                    'Verbinde zuerst den Trainer.',
                    style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: LiquidSpacing.s),
              TextButton.icon(
                key: const ValueKey('rolle:strecke-loeschen'),
                onPressed: _delete,
                style: TextButton.styleFrom(foregroundColor: AppColors.of(context).alert),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Strecke löschen'),
              ),
            ],
          );
        },
      ),
    );
  }
}
