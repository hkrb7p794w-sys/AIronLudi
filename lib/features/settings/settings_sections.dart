import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:share_plus/share_plus.dart';

import '../../app/language.dart';
import '../../data/settings/appearance.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/design_theme.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/platform_names.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import '../onboarding/personalization_widgets.dart';
import 'data_sources_screen.dart';
import 'diagnostics_screens.dart';

DateFormat get _dateFormat => dateFormat('d. MMM y');

/// Uhrzeit wählen (wie `DatePicker` mit `.hourAndMinute`).
Future<TimeOfDay?> pickTime(BuildContext context, int hour, int minute) => showTimePicker(
  context: context,
  initialTime: TimeOfDay(hour: hour, minute: minute),
);

String timeText(BuildContext context, int hour, int minute) => MaterialLocalizations.of(context).formatTimeOfDay(
  TimeOfDay(hour: hour, minute: minute),
  alwaysUse24HourFormat: !L10n.isAmerican,
);

/// Darstellung: Design (Schlicht, Athletisch, Ausdauer) und Wie System, Hell, Dunkel.
class AppearanceSettingsSection extends ConsumerWidget {
  const AppearanceSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appearanceProvider);
    final design = ref.watch(appDesignProvider);
    return Column(
      children: [
        if (ref.watch(offersEnglishProvider)) const _LanguageSection(),
        const _UnitsSection(),
        FormSection(
          header: tr('Design'),
          footer: tr(
            'Athletisch und Ausdauer sind immer dunkel und zeigen unter „Heute“ ein Bild zu deiner Einheit des '
            'Tages – Schwimmen, Rad, Laufen, Kraft oder Ruhetag.',
          ),
          children: [
            for (final option in AppDesign.values)
              ListTile(
                leading: _DesignSwatch(design: DesignTheme.forDesign(option)),
                title: Text(option.title),
                subtitle: Text(option.subtitle),
                trailing: option == design
                    ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary, semanticLabel: tr('ausgewählt'))
                    : null,
                selected: option == design,
                onTap: () => ref.read(appDesignProvider.notifier).select(option),
              ),
          ],
        ),
        FormSection(
          header: tr('Darstellung'),
          footer: design.isSporty
              ? tr('Das Design „{0}“ ist immer dunkel. Widgets richten sich nach dem System.', [design.title])
              : tr('„Wie System“ folgt dem Dunkelmodus des Geräts. Widgets richten sich immer nach dem System.'),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<AppAppearance>(
                showSelectedIcon: false,
                segments: [
                  for (final appearance in AppAppearance.values)
                    ButtonSegment(value: appearance, label: SegmentLabel(appearance.title)),
                ],
                selected: {current},
                onSelectionChanged: design.isSporty
                    ? null
                    : (selection) => ref.read(appearanceProvider.notifier).select(selection.first),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Sprache der App: wie das Gerät, Deutsch oder Englisch.
class _LanguageSection extends ConsumerWidget {
  const _LanguageSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(languageProvider);
    final controller = ref.read(languageProvider.notifier);
    final choice = controller.choice;
    return FormSection(
      header: tr('Sprache'),
      children: [
        for (final option in [null, ...AppLanguage.values])
          ListTile(
            title: Text(option?.title ?? tr('Wie das Gerät')),
            trailing: option == choice
                ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary, semanticLabel: tr('ausgewählt'))
                : null,
            selected: option == choice,
            onTap: () => controller.select(option),
          ),
      ],
    );
  }
}

/// Maßeinheiten: wie das Gerät, metrisch oder amerikanisch.
class _UnitsSection extends ConsumerWidget {
  const _UnitsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(unitsProvider);
    final controller = ref.read(unitsProvider.notifier);
    final choice = controller.choice;
    return FormSection(
      header: tr('Maßeinheiten'),
      children: [
        for (final option in [null, ...UnitSystem.values])
          ListTile(
            title: Text(tr(option?.title ?? 'Wie das Gerät')),
            trailing: option == choice
                ? Icon(Icons.check, color: Theme.of(context).colorScheme.primary, semanticLabel: tr('ausgewählt'))
                : null,
            selected: option == choice,
            onTap: () => controller.select(option),
          ),
      ],
    );
  }
}

/// Kleine Vorschau eines Designs: Grundton mit Akzentstreifen.
class _DesignSwatch extends StatelessWidget {
  const _DesignSwatch({required this.design});

  final DesignTheme design;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 40,
      height: 40,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: design.isSporty ? design.heroBase : LiquidTheme.of(context).base,
        borderRadius: LiquidRadii.innerAll,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Transform.rotate(
        angle: -0.5,
        child: Center(child: Container(width: 10, height: 64, color: design.accent)),
      ),
    ),
  );
}

extension<T> on T {
  T let(void Function(T value) action) {
    action(this);
    return this;
  }
}

/// Datenschutz: Was an die KI geht.
class PrivacySettingsSection extends ConsumerWidget {
  const PrivacySettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    return FormSection(
      header: tr('Datenschutz'),
      children: [
        RadioGroup<PrivacyMode>(
          groupValue: settings.privacy,
          onChanged: (mode) {
            if (mode != null) settings.privacy = mode;
          },
          child: Column(
            children: [
              RadioListTile(value: PrivacyMode.reduced, title: Text(tr('Nur Einordnungen (empfohlen)'))),
              RadioListTile(value: PrivacyMode.full, title: Text(tr('Auch Messwerte'))),
            ],
          ),
        ),
      ],
    );
  }
}

/// Urlaub oder Trainingspause: Zeitraum ohne Erinnerungen und ohne „verpasst“ (`TrainingBreak`).
class TrainingBreakSection extends ConsumerStatefulWidget {
  const TrainingBreakSection({super.key});

  @override
  ConsumerState<TrainingBreakSection> createState() => _TrainingBreakSectionState();
}

class _TrainingBreakSectionState extends ConsumerState<TrainingBreakSection> {
  DateTime _start = DateTime.now();
  DateTime _end = DateTime.now().add(const Duration(days: 7));

  Future<DateTime?> _pick(DateTime initial, DateTime first) => showDatePicker(
    context: context,
    initialDate: initial.isBefore(first) ? first : initial,
    firstDate: first,
    lastDate: DateTime(DateTime.now().year + 3),
  );

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final pause = settings.activeBreak(CalendarDay.today());
    return FormSection(
      header: tr('Urlaub oder Pause'),
      footer: tr(
        'Im Zeitraum keine Erinnerungen an Einheiten, nichts gilt als verpasst, und Begleiter und Rangliste zählen '
        'die Tage nicht. Training, das du trotzdem machst, wird normal erfasst.',
      ),
      children: pause != null
          ? [
              LabeledRow(label: tr('Pause'), value: pause.label),
              ListTile(
                title: Text(tr('Pause beenden'), style: TextStyle(color: AppColors.of(context).alert)),
                onTap: () => settings.trainingBreak = null,
              ),
            ]
          : [
              ListTile(
                title: Text(tr('Von')),
                trailing: Text(_dateFormat.format(_start)),
                onTap: () async {
                  final date = await _pick(_start, DateTime(2000));
                  if (date != null) setState(() => _start = date.isAfter(_end) ? (_end = date) : date);
                },
              ),
              ListTile(
                title: Text(tr('Bis')),
                trailing: Text(_dateFormat.format(_end)),
                onTap: () async {
                  final date = await _pick(_end, _start);
                  if (date != null) setState(() => _end = date);
                },
              ),
              ListTile(
                leading: const Icon(Icons.luggage_outlined),
                title: Text(tr('Pause eintragen')),
                onTap: () {
                  settings.trainingBreak = TrainingBreak(CalendarDay.fromDate(_start), CalendarDay.fromDate(_end));
                  unawaited(ref.read(appModelProvider).refreshReminders());
                },
              ),
            ],
    );
  }
}

String healthImportFooter({required bool isAndroid}) {
  final scope = tr(
    'Übernimmt Schlaf mit Phasen, Ruhepuls, Schritte, Kalorien, Atemfrequenz, Sauerstoff, VO2max, Gewicht und '
    'Trainings. Eine verbundene Uhr hat Vorrang: {0} füllt nur Lücken, Trainings, die die Uhr '
    'schon kennt, kommen nicht doppelt.',
    [healthStoreName],
  );
  final variability = isAndroid
      ? tr('Die HRV übernimmt die App nur ohne Uhr, damit sich die Werte zweier Geräte nicht mischen.')
      : tr('Die HRV übernimmt die App nur ohne Uhr, weil sie hier anders gemessen wird (SDNN statt RMSSD).');
  return '$scope $variability';
}

/// Apple Health / Health Connect als zweite Quelle neben Garmin.
class HealthImportSection extends ConsumerWidget {
  const HealthImportSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final health = ref.watch(healthImportServiceProvider);
    final garminConfigured = ref.read(appModelProvider).garmin.isConfigured;
    return FutureBuilder<bool>(
      future: health.isAvailable,
      builder: (context, snapshot) {
        final available = snapshot.data ?? false;
        return FormSection(
          header: Platform.isAndroid ? tr('Health Connect') : tr('Apple Health / Apple Watch'),
          footer: healthImportFooter(isAndroid: Platform.isAndroid),
          children: available
              ? [
                  SwitchListTile.adaptive(
                    title: Text(
                      Platform.isAndroid
                          ? tr('Daten aus Health Connect übernehmen')
                          : tr('Daten aus Apple Health übernehmen'),
                    ),
                    value: health.isEnabled,
                    onChanged: (on) {
                      health.isEnabled = on;
                      if (on) unawaited(health.importNow(garminConnected: garminConfigured));
                    },
                  ),
                  if (health.isEnabled)
                    ListTile(
                      title: Text(tr('Jetzt importieren')),
                      enabled: !health.isImporting,
                      onTap: () => health.importNow(garminConnected: garminConfigured),
                    ),
                  if (health.isImporting)
                    const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator())
                  else if (health.lastResult case final result?)
                    ListTile(title: Text(result, style: Theme.of(context).textTheme.bodySmall)),
                ]
              : [
                  // Vorher „(siehe Diagnose)“ – eine Seite dieses Namens gibt es nicht; die Zeile führt jetzt hin.
                  ListTile(
                    title: Text(tr('{0} ist in dieser Installation nicht verfügbar.', [healthStoreName])),
                    subtitle: Text(tr('Die Prüfung zeigt den Grund.')),
                    trailing: const DisclosureChevron(),
                    onTap: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => const HealthDiagnosticsScreen())),
                  ),
                ],
        );
      },
    );
  }
}

/// Saison & Rennen: Renntermine und Saisonphasen. Phasen, Wochen-Soll und Plantexte rechnen sich daraus.
class SeasonSettingsScreen extends ConsumerWidget {
  const SeasonSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final season = settings.season;
    void change(void Function(SeasonConfig config) update) => settings.season = season.copy()..let(update);
    Widget text(String label, String value, void Function(SeasonConfig config, String text) update, {int lines = 1}) =>
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextFormField(
            initialValue: value,
            minLines: 1,
            maxLines: lines,
            decoration: InputDecoration(labelText: label),
            onChanged: (text) => change((config) => update(config, text)),
          ),
        );
    Widget day(String label, CalendarDay value, void Function(SeasonConfig config, CalendarDay day) update) => ListTile(
      title: Text(label),
      trailing: Text(GermanFormat.date(value)),
      onTap: () async {
        final date = await showDatePicker(
          context: context,
          initialDate: DateTime(value.year, value.month, value.day),
          firstDate: DateTime(2020),
          lastDate: DateTime(2040),
        );
        if (date != null) change((config) => update(config, CalendarDay.fromDate(date)));
      },
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Saison & Rennen'))),
      body: ListView(
        key: ValueKey(season.toJson().toString().hashCode),
        children: [
          FormSection(
            header: tr('Hauptrennen'),
            children: [
              text(tr('Name'), season.mainRaceName, (config, text) => config.mainRaceName = text),
              text(
                tr('Beschreibung'),
                season.mainRaceDescription,
                (config, text) => config.mainRaceDescription = text,
                lines: 4,
              ),
              day(tr('Datum'), season.mainRaceDate, (config, day) => config.mainRaceDate = day),
              text(tr('Ziel'), season.raceGoal, (config, text) => config.raceGoal = text),
            ],
          ),
          FormSection(
            header: tr('Saison'),
            footer: tr(
              'Daraus ergeben sich die Phasen: Marathon-Taper 3 Wochen, danach 2 Wochen Regeneration; Peak 3 Wochen '
              'und Taper ab dem Montag der vorletzten Rennwoche.',
            ),
            children: [
              day(tr('Marathon'), season.marathonDate, (config, day) => config.marathonDate = day),
              day(tr('Grundlage ab'), season.baseStart, (config, day) => config.baseStart = day),
              day(tr('Marathonblock ab'), season.marathonBlockStart, (config, day) => config.marathonBlockStart = day),
            ],
          ),
          FormSection(
            footer: tr(
              'FTP, CSS, Paces und Herzfrequenz stehen unter Ich › Training und Fitness › Disziplinen (Laufen, Rad, Schwimmen).',
            ),
            children: [],
          ),
          FormSection(
            children: [
              ListTile(
                title: Text(tr('Auf Standardwerte zurücksetzen'), style: TextStyle(color: AppColors.of(context).alert)),
                onTap: () => settings.season = SeasonConfig.standard,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ich › Ziele & Prioritäten: jederzeit änderbar, gilt ab heute (frühere Zeiträume behalten ihre Ziele).
class PersonalGoalsSettingsScreen extends ConsumerStatefulWidget {
  const PersonalGoalsSettingsScreen({super.key});

  @override
  ConsumerState<PersonalGoalsSettingsScreen> createState() => _PersonalGoalsSettingsScreenState();
}

class _PersonalGoalsSettingsScreenState extends ConsumerState<PersonalGoalsSettingsScreen> {
  late PersonalGoals _goals;
  late TrackerSetup _tracker;
  final _today = CalendarDay.today();

  @override
  void initState() {
    super.initState();
    final profile = ref.read(coachSettingsProvider).profile;
    _goals = profile.effectiveGoals(_today);
    _tracker = profile.tracker;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          PersonalizationApply.apply(
            goals: _goals,
            tracker: _tracker,
            model: ref.read(appModelProvider),
            today: _today,
          );
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Ziele & Prioritäten'))),
        body: ListView(
          children: [
            FormSection(
              header: tr('Ziele'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: GoalsPicker(goals: _goals, onChanged: (goals) => setState(() => _goals = goals)),
                ),
              ],
            ),
            FormSection(
              header: tr('Was dir besonders wichtig ist'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: PrioritiesPicker(goals: _goals, onChanged: (goals) => setState(() => _goals = goals)),
                ),
              ],
            ),
            FormSection(
              header: tr('Fitness-Tracker'),
              footer: tr('Uhr, WHOOP und {0} verbindest du unter Ich › Training und Fitness.', [healthStoreName]),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TrackerPicker(setup: _tracker, onChanged: (setup) => setState(() => _tracker = setup)),
                ),
                ListTile(
                  title: Text(tr('Datenquellen und Vorrang')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DataSourcesScreen())),
                ),
              ],
            ),
            FormSection(
              footer: tr(
                'Änderungen gelten ab heute für Empfehlungen, Plan-Vorschläge und KI. Frühere Wochen behalten die '
                'Ziele, die damals galten.',
              ),
              children: [],
            ),
          ],
        ),
      ),
    );
  }
}

/// Link zur Android-App mit eigenem Gastzugang für die KI: Download-Seite plus `#zugang=<Gast-Token>` im Anker (geht
/// nie an den Server; die Seite baut daraus „In der App verbinden“). Jeder Link ist ein eigener Zugang.
class AndroidShareRow extends ConsumerStatefulWidget {
  const AndroidShareRow({super.key});

  @override
  ConsumerState<AndroidShareRow> createState() => _AndroidShareRowState();
}

class _AndroidShareRowState extends ConsumerState<AndroidShareRow> {
  Uri? _link;
  String? _error;
  bool _working = false;

  Future<void> _create() async {
    final ai = ref.read(aiClientProvider);
    final base = ai.androidDownloadURL;
    if (base == null) return;
    setState(() => _working = true);
    try {
      final token = await ai.createGuestToken();
      if (!mounted) return;
      setState(() {
        _link = AndroidLink.url(base: base, guestToken: token);
        _error = null;
      });
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = tr('Link nicht erstellt: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]),
        );
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (_link case final link?)
        ListTile(
          leading: const Icon(Icons.ios_share),
          title: Text(tr('Android-Link teilen')),
          onTap: () => SharePlus.instance.share(
            ShareParams(
              sharePositionOrigin: shareOrigin(),
              subject: tr('IronLudi für Android'),
              text: tr('Hier kannst du IronLudi (Gym und Ernährung) für Android laden und mit der KI verbinden: {0}', [
                link,
              ]),
            ),
          ),
        )
      else
        ListTile(
          leading: const Icon(Icons.add_link),
          title: Text(tr('Android-Link erstellen')),
          enabled: !_working,
          onTap: _create,
        ),
      if (_error case final error?)
        ListTile(
          title: Text(error, style: TextStyle(color: AppColors.of(context).alert)),
        ),
    ],
  );
}

/// SideStore-Quelle teilen oder kopieren.
class SideStoreRows extends StatelessWidget {
  const SideStoreRows({super.key, required this.source});

  final Uri source;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        leading: const Icon(Icons.ios_share),
        title: Text(tr('SideStore-Quelle teilen')),
        onTap: () => SharePlus.instance.share(ShareParams(sharePositionOrigin: shareOrigin(), uri: source)),
      ),
      ListTile(
        leading: const Icon(Icons.copy),
        title: Text(tr('SideStore-Quelle kopieren')),
        onTap: () => Clipboard.setData(ClipboardData(text: '$source')),
      ),
    ],
  );
}
