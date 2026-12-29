import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:collection/collection.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/share/export_folders.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/error_text.dart';
import '../../ui/share_origin.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../gym/gym_screen.dart';
import '../indoor/custom_workout_screens.dart';
import '../indoor/indoor_providers.dart';
import '../plan/my_week_screen.dart';
import '../settings/races_screen.dart';
import 'external_chat_section.dart';

part 'coach_import_screen.dart';

/// Trainingsplan aus einer geteilten Datei (z. B. Claude › Teilen › AIronLudi) im KI-Import öffnen: Die Regeln prüfen
/// ihn sofort, übernommen wird erst mit „Übernehmen“.
void openPlanImport(BuildContext context, String text) {
  unawaited(
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => CoachImportScreen(initialText: text))),
  );
}

/// Daten der App für Export und Prompts (Port von `ExportInput.make`).
/// Saisonplan für Export und Import der KI (nur im Modus Saisonplan): Plan ohne Anpassungen, Testwerte, übernommene
/// Anpassungen.
SeasonExchange? seasonExchange(WidgetRef ref, {Set<String> done = const {}}) {
  final settings = ref.read(coachSettingsProvider);
  final base = ref.read(seasonPlanDataProvider);
  if (base == null || settings.profile.mode != ProfileMode.season) return null;
  return SeasonExchange(
    base: base,
    config: settings.season,
    settings: settings.seasonPlan,
    today: CalendarDay.today(),
    done: done,
  );
}

Future<CoachExportInput> loadExportInput(WidgetRef ref) async {
  final settings = ref.read(coachSettingsProvider);
  final today = CalendarDay.today();
  final model = ref.read(appModelProvider);
  final reports = ref.read(garminSyncServiceProvider).reportStore;
  final season = seasonExchange(ref);
  final results = await (
    ref.read(metricsRepositoryProvider).all(),
    ref.read(activityRepositoryProvider).all(includeParallel: true),
    ref.read(gymRepositoryProvider).all(),
    ref.read(mealRepositoryProvider).all(),
  ).wait;
  final metrics = [...results.$1]..sort((a, b) => a.day.compareTo(b.day));
  final activities = [...results.$2]..sort((a, b) => (a.startLocal ?? '').compareTo(b.startLocal ?? ''));
  final gym = [for (final record in results.$3) record.session]..sort((a, b) => a.start.compareTo(b.start));
  final meals = [...results.$4]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  return CoachExportInput(
    profile: settings.coachingProfile,
    schedule: settings.schedule(CalendarDay.today()),
    routines: settings.gym.routines,
    custom: settings.gym.customExercises,
    equipment: settings.gym.equipment,
    metrics: metrics,
    activities: activities,
    gym: gym,
    meals: [
      for (final meal in meals)
        if (!meal.isWater)
          ExportMeal(
            day: meal.day,
            category: L10n.inGerman(() => meal.category.label),
            title: meal.title,
            items: meal.items,
          ),
    ],
    weights: model.allWeights,
    userSources: settings.userSources,
    reports: reports.load().values.toList(),
    insights: settings.insights,
    season: season,
    now: DateTime.now(),
    reportedToday: settings.morningChecks
        .applyTo(metrics, today: today)
        .where((day) => day.day == today && day.morningCheck != null)
        .firstOrNull,
    includesReportedNumbers: settings.privacy == PrivacyMode.full,
  );
}

class ExportLoadError extends StatelessWidget {
  const ExportLoadError({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => FormSection(
    children: [
      ErrorNotice(
        title: tr('Export nicht möglich'),
        message: tr('Deine Daten konnten nicht geladen werden. Versuche es erneut oder starte die App neu.'),
        onRetry: onRetry,
      ),
    ],
  );
}

/// Schreibt die Dateien in einen eigenen temporären Ordner (alte Exporte werden ersetzt).
Future<List<XFile>> writeExportFiles(List<ExportFile> files) async {
  final folder = await ExportFolders.fresh(ExportFolders.aiExport);
  return [
    for (final file in files)
      () {
        final path = p.join(folder.path, file.name);
        File(path).writeAsStringSync(file.content);
        return XFile(path, mimeType: file.name.endsWith('.json') ? 'application/json' : 'text/plain');
      }(),
  ];
}

/// Zeitraum eines Exports: Vorgabe (7, 30, 90, 365 Tage) oder eigene Daten.
final class ExportRange {
  ExportRange({this.presetDays = 30, CalendarDay? from, CalendarDay? to})
    : from = from ?? CalendarDay.today().adding(-29),
      to = to ?? CalendarDay.today();

  int? presetDays;
  CalendarDay from;
  CalendarDay to;

  CalendarDay get start {
    if (presetDays case final days?) return CalendarDay.today().adding(-(days - 1));
    return from <= to ? from : to;
  }

  CalendarDay get end => presetDays == null ? (from <= to ? to : from) : CalendarDay.today();
}

class ExportRangeSection extends StatelessWidget {
  const ExportRangeSection({super.key, required this.range, required this.onChanged});

  final ExportRange range;
  final VoidCallback onChanged;

  Future<void> _pick(BuildContext context, {required bool from}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (from ? range.from : range.to).referenceDate,
      firstDate: DateTime(now.year - 10),
      lastDate: now,
      locale: pickerLocale,
    );
    if (picked == null) return;
    if (from) {
      range.from = CalendarDay.fromDate(picked);
    } else {
      range.to = CalendarDay.fromDate(picked);
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) => FormSection(
    footer: tr('Zeitraum: {0} bis {1}', [range.start.iso, range.end.iso]),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DropdownButtonFormField<int?>(
          initialValue: range.presetDays,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Zeitraum')),
          items: [
            for (final preset in CoachExport.presets) DropdownMenuItem(value: preset.days, child: Text(preset.label)),
            DropdownMenuItem(child: Text(tr('Eigener'))),
          ],
          onChanged: (days) {
            range.presetDays = days;
            onChanged();
          },
        ),
      ),
      if (range.presetDays == null) ...[
        ListTile(
          title: Text(tr('Von')),
          trailing: Text(GermanFormat.date(range.from)),
          onTap: () => _pick(context, from: true),
        ),
        ListTile(
          title: Text(tr('Bis')),
          trailing: Text(GermanFormat.date(range.to)),
          onTap: () => _pick(context, from: false),
        ),
      ],
    ],
  );
}

/// KI-Export: Zeitraum, Daten und Format wählen; als Datei teilen oder kopieren. Mit „Antwortformat beilegen“ ist es
/// Teil 1 des manuellen KI-Coachs (Port von `CoachExportView`).
class CoachExportScreen extends ConsumerStatefulWidget {
  const CoachExportScreen({super.key});

  @override
  ConsumerState<CoachExportScreen> createState() => _CoachExportScreenState();
}

class _CoachExportScreenState extends ConsumerState<CoachExportScreen> {
  final _range = ExportRange();
  final _categories = {...ExportCategory.values};
  ExportFormat _format = ExportFormat.markdown;
  bool _withImportFormat = true;
  CoachExportInput? _input;
  bool _failed = false;
  List<ExportFile> _files = const [];
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final input = await loadExportInput(ref);
      if (mounted) setState(() => _input = input);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _reset() => setState(() {
    _files = const [];
    _copied = false;
  });

  String get _formatNote => switch (_format) {
    ExportFormat.markdown => tr(
      'Lesbar für Menschen und jede KI. Mit Antwortformat schlägt die KI Planänderungen so vor, dass die App sie '
      'prüfen und übernehmen kann.',
    ),
    ExportFormat.json => tr('Strukturiert mit festen Feldnamen; fehlende Werte sind null. Gut für längere Analysen.'),
    ExportFormat.csv => tr('Eine Tabelle je Bereich – gut für Tabellenkalkulationen und Datenanalyse-Werkzeuge.'),
  };

  void _make(CoachExportInput input) {
    final (from, to) = (_range.start, _range.end);
    final stem = '${AppTerms.filePrefix}-${from.iso}-bis-${to.iso}';
    setState(() {
      _files = switch (_format) {
        ExportFormat.markdown => [
          ExportFile(
            name: '$stem.md',
            content: DataExport.markdown(
              input,
              from: from,
              to: to,
              categories: _categories,
              withImportFormat: _withImportFormat,
            ),
          ),
        ],
        ExportFormat.json => [
          ExportFile(
            name: '$stem.json',
            content: DataExport.json(input, from: from, to: to, categories: _categories),
          ),
        ],
        ExportFormat.csv => DataExport.csv(input, from: from, to: to, categories: _categories),
      };
      _copied = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final input = _input;
    final counts = input == null
        ? const <ExportCategory, int>{}
        : DataExport.counts(input, from: _range.start, to: _range.end);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Daten für KI exportieren'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_failed) ExportLoadError(onRetry: () => unawaited(_load())),
          ExportRangeSection(range: _range, onChanged: _reset),
          FormSection(
            header: tr('Daten'),
            footer: tr('Profil und Ziel sind immer dabei. Ohne Einträge im Zeitraum bleibt ein Bereich leer.'),
            children: [
              for (final category in ExportCategory.values)
                SwitchListTile.adaptive(
                  title: Text(category.label),
                  subtitle: Text(
                    _failed ? category.detail : tr('{0} Einträge · {1}', [counts[category] ?? 0, category.detail]),
                  ),
                  value: _categories.contains(category),
                  onChanged: (on) {
                    on ? _categories.add(category) : _categories.remove(category);
                    _reset();
                  },
                ),
            ],
          ),
          FormSection(
            footer: _formatNote,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButtonFormField<ExportFormat>(
                  initialValue: _format,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Format')),
                  items: [
                    for (final format in ExportFormat.values)
                      DropdownMenuItem(value: format, child: Text(format.label)),
                  ],
                  onChanged: (format) {
                    _format = format ?? _format;
                    _reset();
                  },
                ),
              ),
              if (_format == ExportFormat.markdown)
                SwitchListTile.adaptive(
                  title: Text(tr('Antwortformat für den Import beilegen')),
                  subtitle: switch (input?.openInsights.length ?? 0) {
                    0 => null,
                    final count => Text(
                      count == 1
                          ? tr(
                              'Mit Prüfauftrag für 1 offene Empfehlung aus „KI“ – die externe KI bestätigt, verbessert '
                              'oder verwirft sie.',
                            )
                          : tr(
                              'Mit Prüfauftrag für {0} offene Empfehlungen aus „KI“ – die externe KI bestätigt, '
                              'verbessert oder verwirft sie.',
                              [count],
                            ),
                    ),
                  },
                  value: _withImportFormat,
                  onChanged: (on) {
                    _withImportFormat = on;
                    _reset();
                  },
                ),
            ],
          ),
          FormSection(
            footer: tr(
              'Die Dateien enthalten Gesundheitsdaten. Teile sie nur mit Diensten, denen du sie anvertrauen willst – '
              'oder nutze ein lokales Modell.',
            ),
            children: [
              ListTile(
                enabled: input != null && _categories.isNotEmpty,
                leading: const Icon(Icons.upload_file),
                title: Text(tr('Export erstellen')),
                onTap: input == null ? null : () => _make(input),
              ),
              if (_files.isNotEmpty) ...[
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: Text(_files.length == 1 ? tr('Datei teilen') : tr('{0} Dateien teilen', [_files.length])),
                  onTap: () async {
                    final files = await writeExportFiles(_files);
                    await SharePlus.instance.share(ShareParams(sharePositionOrigin: shareOrigin(), files: files));
                  },
                ),
                if (_format != ExportFormat.csv)
                  ListTile(
                    leading: Icon(_copied ? Icons.check : Icons.copy),
                    title: Text(_copied ? tr('Kopiert') : tr('Als Text kopieren')),
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: _files.first.content));
                      if (mounted) setState(() => _copied = true);
                    },
                  ),
              ],
              if (input == null && !_failed)
                ListTile(
                  title: Text(tr('Daten werden geladen …'), style: TextStyle(color: secondary)),
                ),
            ],
          ),
          // Ein Text (Markdown oder JSON): direkt in Claude bzw. einer anderen KI-App auswerten.
          if (_files.length == 1 && _format != ExportFormat.csv)
            ExternalChatSection(compose: () => _files.isEmpty ? null : _files.first.content),
        ],
      ),
    );
  }
}
