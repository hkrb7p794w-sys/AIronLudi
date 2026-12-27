import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_model.dart';
import '../../app/edition.dart';
import '../../app/user_providers.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/large_title.dart';
import '../../ui/platform_names.dart';
import '../../ui/sport_style.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import '../account/account_views.dart';
import '../ai/ai_screen.dart';
import '../ai/coach_exchange.dart';
import '../evidence/evidence_views.dart';
import '../gym/gym_library.dart';
import '../me/me_screen.dart';
import '../motivation/motivation_views.dart';
import '../onboarding/consent_views.dart';
import '../onboarding/onboarding_screen.dart';
import '../onboarding/schedule_editor.dart';
import '../record/record_settings_screen.dart';
import '../social/social_views.dart';
import '../subscription/plus_views.dart';
import '../training/sleep_coach_screen.dart';
import 'ai_settings.dart';
import 'backup_screen.dart';
import 'data_sources_screen.dart';
import 'demo_section.dart';
import 'diagnostics_screens.dart';
import 'discipline_settings.dart';
import 'error_log_screen.dart';
import 'heart_rate_sensor_screen.dart';
import 'legal_screen.dart';
import 'lock_screen_settings.dart';
import 'notification_settings_screen.dart';
import 'nutrition_settings_screen.dart';
import 'races_screen.dart';
import 'review_tile.dart';
import 'season_plan_settings.dart';
import 'settings_controller.dart';
import 'settings_index.dart';
import 'settings_sections.dart';
import 'store_test_section.dart';
import 'users_screen.dart';
import 'whoop_section.dart';

/// Einstellungen: Profil, dann die Bereiche als eigene Seiten (wie `SettingsView.swift`).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.isTab = false});

  /// Als Reiter „Ich“ (Stufe 4 des Roasts): großer Titel, kein „Fertig“, oben Freunde & Liga und KI.
  final bool isTab;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final SettingsController _controller;
  final _search = TextEditingController();
  String _query = '';

  AppEdition get _edition => ref.read(editionProvider);
  bool get _isStoreTest => ref.read(storeTestProvider);

  @override
  void initState() {
    super.initState();
    _controller = SettingsController(
      model: ref.read(appModelProvider),
      ai: ref.read(aiClientProvider),
      settings: ref.read(settingsStoreProvider),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  void _push(Widget screen, {bool fullscreen = false}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: fullscreen, builder: (_) => screen));

  /// Eine Kategorie: eigene Seite mit denselben Abschnitten wie zuvor.
  Widget _area(SettingsPage area, IconData icon) => ListTile(
    leading: Icon(icon),
    title: Text(area.title),
    trailing: const DisclosureChevron(),
    onTap: () => _push(_destination(area)),
  );

  /// Abschnitte eines Bereichs.
  List<Widget> _sections(SettingsPage area) => switch (area) {
    SettingsPage.general => [
      const StoreTestSection(),
      const AppearanceSettingsSection(),
      const PrivacySettingsSection(),
      const ConsentSettingsSection(),
      // Sicherung unter „Allgemein“ wie bei iOS (vorher versteckt unter „KI und Automatisierung“).
      FormSection(
        header: tr('Daten'),
        footer: tr('Alles dieses Benutzers sichern oder einspielen, z. B. beim Wechsel auf ein neues Gerät.'),
        children: [
          ListTile(
            title: Text(tr('Datensicherung')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const BackupScreen()),
          ),
        ],
      ),
      FormSection(
        header: tr('Motivation'),
        children: [
          ListTile(
            title: Text(tr('Begleiter & Rangliste')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const MotivationSettingsScreen()),
          ),
        ],
      ),
    ],
    SettingsPage.training => [
      const DisciplineSettingsSection(),
      const TrainingBreakSection(),
      if (ref.read(coachSettingsProvider).profile.mode == ProfileMode.season)
        FormSection(
          header: tr('Saison'),
          children: [
            ListTile(
              title: Text(tr('Saison & Rennen')),
              trailing: const DisclosureChevron(),
              onTap: () => _push(const SeasonSettingsScreen()),
            ),
            ListTile(
              title: Text(tr('Saisonplan')),
              subtitle: Text(tr('Zeitrahmen Schwimmen, Übertragung an Uhr und Zwift, KI-Anpassungen')),
              trailing: const DisclosureChevron(),
              onTap: () => _push(const SeasonPlanSettingsScreen()),
            ),
          ],
        ),
      FormSection(
        children: [
          ListTile(
            title: Text(tr('Aufzeichnung')),
            subtitle: Text(tr('Runden und Ansagen beim Laufen und Radfahren mit GPS')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const RecordSettingsScreen()),
          ),
        ],
      ),
      FormSection(
        header: tr('Geräte'),
        children: [_HeartRateSensorTile(onTap: () => _push(const HeartRateSensorScreen()))],
      ),
      if (_edition.hasGarminAccess) _ConnectSection(controller: _controller),
      if (_edition.hasWhoopAccess) const WhoopSection(),
    ],
    SettingsPage.health => [
      FormSection(
        children: [
          ListTile(
            title: Text(tr('Schlaf-Coach')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const SleepCoachScreen()),
          ),
        ],
      ),
      const HealthImportSection(),
      FormSection(
        footer: tr('Mehrere Geräte: welche Quelle für Schlaf, HRV, Aktivitäten usw. zählt.'),
        children: [
          ListTile(
            title: Text(tr('Datenquellen und Vorrang')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const DataSourcesScreen()),
          ),
        ],
      ),
    ],
    SettingsPage.ai => [
      const AISettingsSection(),
      FormSection(
        header: tr('Eigene Quellen und Austausch'),
        children: [
          ListTile(
            title: Text(tr('Eigene Quellen')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const UserSourcesScreen()),
          ),
          ListTile(
            title: Text(tr('Daten für KI exportieren')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const CoachExportScreen()),
          ),
          ListTile(
            title: Text(tr('KI-Antwort importieren')),
            trailing: const DisclosureChevron(),
            onTap: () => _push(const CoachImportScreen()),
          ),
        ],
      ),
    ],
    SettingsPage.technik => [
      if (_edition.showsServerSettings || _isStoreTest) _AISection(controller: _controller),
      if (_edition.hasGarminAccess) _GarminKeySection(controller: _controller),
      const DemoSection(),
      FormSection(
        header: tr('Diagnose'),
        children: [
          if (_edition.hasDiagnostics)
            ListTile(
              title: Text(tr('Garmin-Diagnose')),
              trailing: const DisclosureChevron(),
              onTap: () => _push(const GarminDiagnosticsScreen()),
            ),
          if (_edition.hasDiagnostics)
            ListTile(
              title: Text(healthStoreName),
              trailing: const DisclosureChevron(),
              onTap: () => _push(const HealthDiagnosticsScreen()),
            ),
          Consumer(
            builder: (context, ref, _) => ListTile(
              title: Text(tr('Fehlerprotokoll')),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Text(
                    errorLogSummary(ref.watch(errorLogProvider).entries),
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                  const DisclosureChevron(),
                ],
              ),
              onTap: () => _push(const ErrorLogScreen()),
            ),
          ),
        ],
      ),
    ],
    _ => const [],
  };

  /// Seite zu einem Treffer der Suche (bzw. einem Bereich).
  Widget _destination(SettingsPage page) => switch (page) {
    SettingsPage.general ||
    SettingsPage.training ||
    SettingsPage.health ||
    SettingsPage.ai ||
    SettingsPage.technik => _AreaScreen(title: page.title, controller: _controller, sections: () => _sections(page)),
    SettingsPage.notifications => const NotificationSettingsScreen(),
    SettingsPage.backup => const BackupScreen(),
    SettingsPage.motivation => const MotivationSettingsScreen(),
    SettingsPage.gym => const GymSettingsScreen(),
    SettingsPage.exercises => const ExerciseSettingsScreen(),
    SettingsPage.equipment => const EquipmentSettingsScreen(),
    SettingsPage.run => const EnduranceSettingsScreen(sport: TrainingSport.run),
    SettingsPage.bike => const EnduranceSettingsScreen(sport: TrainingSport.bike),
    SettingsPage.swim => const EnduranceSettingsScreen(sport: TrainingSport.swim),
    SettingsPage.season => const SeasonSettingsScreen(),
    SettingsPage.seasonPlan => const SeasonPlanSettingsScreen(),
    SettingsPage.nutrition => const NutritionSettingsScreen(),
    SettingsPage.lockScreen => const LockScreenSettingsScreen(),
    SettingsPage.sleep => const SleepCoachScreen(),
    SettingsPage.dataSources => const DataSourcesScreen(),
    SettingsPage.aiUsage => const AIUsageScreen(),
    SettingsPage.userSources => const UserSourcesScreen(),
    SettingsPage.coachExport => const CoachExportScreen(),
    SettingsPage.coachImport => const CoachImportScreen(),
    SettingsPage.recording => const RecordSettingsScreen(),
    SettingsPage.heartRateSensor => const HeartRateSensorScreen(),
    SettingsPage.garminDiagnostics => const GarminDiagnosticsScreen(),
    SettingsPage.healthDiagnostics => const HealthDiagnosticsScreen(),
    SettingsPage.errorLog => const ErrorLogScreen(),
    SettingsPage.goals => const PersonalGoalsSettingsScreen(),
    SettingsPage.races => const RacesScreen(),
    SettingsPage.users => const UsersScreen(),
    SettingsPage.friends => const FriendsScreen(),
    SettingsPage.aiHub => const AIScreen(),
    SettingsPage.subscription => const SubscriptionScreen(),
    SettingsPage.legal => const LegalScreen(),
  };

  List<InputIssue> _profileIssues(AppModel model) {
    final today = CalendarDay.today();
    final body = model.settings.nutrition.profile(model.sync.profile, on: today);
    return [
      ...InputCheck.body(body),
      ...InputCheck.goals(
        profile: model.settings.profile,
        body: body,
        predictions: model.sync.racePredictions,
        today: today,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final model = ref.watch(appModelProvider);
    final profile = settings.profile;
    final season = profile.mode == ProfileMode.season;
    return Scaffold(
      appBar: widget.isTab
          ? AppBar(title: CollapsingTitle(child: Text(tr('Ich'))))
          : AppBar(
              title: Text(tr('Einstellungen')),
              actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
            ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (widget.isTab) LargeTitleHeader(tr('Ich')),
          _searchField(),
          if (_query.trim().isNotEmpty)
            ..._results(profile)
          else ...[
            if (widget.isTab) const MeShortcutsSection(),
            if (_edition.hasDeviceUsers)
              FormSection(
                children: [
                  ListTile(
                    leading: const Icon(Icons.switch_account),
                    title: Text(
                      ref.watch(currentUserProvider).title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(tr('Benutzer dieses Geräts: wechseln, hinzufügen')),
                    trailing: const DisclosureChevron(),
                    onTap: () => _push(const UsersScreen()),
                  ),
                ],
              ),
            const AccountSettingsSection(),
            const SubscriptionSection(),
            FormSection(
              header: tr('Profil'),
              footer: season
                  ? tr(
                      'Mit einem persönlichen Profil wählst du Sportarten, Ziel und Wochenplan selbst; der Saisonplan wird '
                      'dann nicht mehr verwendet. Werte deiner Datenquellen, Gym-Einheiten und Mahlzeiten bleiben erhalten.',
                    )
                  : tr('Plan, Ernährung und Empfehlungen passen sich an dein Profil an.'),
              children: [
                if (season) ...[
                  // Klarer als „Du nutzt den Saisonplan (…)“ (Rückmeldung vom 21.12.2026): Plan und Ziele nennen.
                  ListTile(
                    leading: Icon(AppSymbols.of('flag.checkered')),
                    title: Text(tr('Saisonplan')),
                    subtitle: Text(
                      tr(
                        'Training auf {0} '
                        '({1}) und Marathon '
                        '({2})',
                        [
                          settings.season.mainRaceName,
                          GermanFormat.date(settings.season.mainRaceDate),
                          GermanFormat.date(settings.season.marathonDate),
                        ],
                      ),
                    ),
                    trailing: const DisclosureChevron(),
                    onTap: () => _push(_destination(SettingsPage.season)),
                  ),
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    trailing: const DisclosureChevron(),
                    title: Text(tr('Zu persönlichem Profil wechseln')),
                    onTap: () => _push(
                      OnboardingScreen(isEditing: true, initial: UserProfile.personalDraft(settings.season)),
                      fullscreen: true,
                    ),
                  ),
                ] else ...[
                  ListTile(
                    leading: Icon(AppSymbols.of('figure.mixed.cardio')),
                    trailing: const DisclosureChevron(),
                    title: Text(tr('Sportarten, Ziel, Körperdaten')),
                    subtitle: Text(
                      '${profile.sports.map((sport) => sport.shortLabel).join(', ')} · '
                      '${settings.coachingProfile.goal.label}',
                    ),
                    onTap: () => _push(OnboardingScreen(isEditing: true, initial: profile), fullscreen: true),
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.track_changes),
                  title: Text(tr('Ziele & Prioritäten')),
                  subtitle: Text(profile.effectiveGoals(CalendarDay.today()).primary.label),
                  trailing: const DisclosureChevron(),
                  onTap: () => _push(const PersonalGoalsSettingsScreen()),
                ),
                ListTile(
                  leading: Icon(AppSymbols.of('flag.checkered')),
                  title: Text(tr('Wettkämpfe')),
                  trailing: const DisclosureChevron(),
                  subtitle: Text(
                    // Hauptrennen und Marathon zählen mit (Rückmeldung vom 21.12.2026); ab heute, ein Rennen je Tag.
                    switch (EnduranceGoals.known(
                      profile,
                      settings.season,
                      today: CalendarDay.today().adding(-1),
                    ).length) {
                      0 => tr('Noch keiner eingetragen'),
                      final count => tr('{0} geplant', [count]),
                    },
                  ),
                  onTap: () => _push(const RacesScreen()),
                ),
              ],
            ),
            if (!season) InputIssuesSection(issues: _profileIssues(model)),
            FormSection(
              children: [
                _area(SettingsPage.general, Icons.settings_outlined),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text(tr('Mitteilungen')),
                  subtitle: Text(tr('Jede einzeln ein- und ausschalten')),
                  trailing: const DisclosureChevron(),
                  onTap: () => _push(const NotificationSettingsScreen()),
                ),
                _area(SettingsPage.training, Icons.sports_gymnastics),
                _area(SettingsPage.nutrition, Icons.restaurant),
                ListTile(
                  leading: const Icon(Icons.phone_iphone),
                  title: Text(tr('Sperrbildschirm')),
                  subtitle: Text(tr('Live-Aktivitäten für Gym und Ernährung')),
                  trailing: const DisclosureChevron(),
                  onTap: () => _push(const LockScreenSettingsScreen()),
                ),
                _area(SettingsPage.health, Icons.monitor_heart_outlined),
                _area(SettingsPage.ai, Icons.auto_awesome),
                _area(SettingsPage.technik, Icons.build_outlined),
                if (ref.watch(reviewServiceProvider).canOpenStore) const ReviewTile(),
                _area(SettingsPage.legal, Icons.gavel),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ],
      ),
    );
  }

  /// Suchfeld über allen Einstellungen (Verbesserungen Punkt 12).
  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: TextField(
      key: const ValueKey('einstellungen-suche'),
      controller: _search,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: tr('Einstellungen durchsuchen'),
        prefixIcon: const Icon(Icons.search),
        isDense: true,
        // Wie die Suche beim Erfassen: gefüllte Pille.
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(99), borderSide: BorderSide.none),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: tr('Suche leeren'),
                icon: const Icon(Icons.cancel),
                onPressed: () => setState(() {
                  _search.clear();
                  _query = '';
                }),
              ),
      ),
      onChanged: (text) => setState(() => _query = text),
    ),
  );

  /// Treffer mit Weg; Antippen öffnet die Seite, auf der die Einstellung steht.
  List<Widget> _results(UserProfile profile) {
    final hits = SettingsSearch.find(_query, profile: profile, edition: _edition, storeTest: _isStoreTest);
    if (hits.isEmpty) {
      return [
        FormSection(
          children: [
            ListTile(title: Text(tr('Keine Einstellung zu „{0}“ gefunden.', [_query.trim()]))),
          ],
        ),
      ];
    }
    return [
      FormSection(
        header: hits.length == 1 ? tr('1 Treffer') : tr('{0} Treffer', [hits.length]),
        children: [
          for (final entry in hits)
            ListTile(
              key: ValueKey('suche:$entry'),
              title: Text(entry.title),
              subtitle: Text(entry.trail),
              trailing: const DisclosureChevron(),
              onTap: () {
                FocusScope.of(context).unfocus();
                _push(_destination(entry.page));
              },
            ),
        ],
      ),
    ];
  }
}

/// Zeile „Pulssender“ mit dem gekoppelten Sender; aktualisiert sich nach dem Koppeln oder Vergessen (nur der Name,
/// nicht jeder Pulswert).
class _HeartRateSensorTile extends ConsumerWidget {
  const _HeartRateSensorTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(heartRateMonitorProvider.select((monitor) => monitor.paired?.name));
    return ListTile(
      leading: const Icon(Icons.monitor_heart_outlined),
      title: Text(tr('Pulssender')),
      subtitle: Text(name ?? tr('Brustgurt oder Uhr per Bluetooth')),
      trailing: const DisclosureChevron(),
      onTap: onTap,
    );
  }
}

/// Seite eines Bereichs; zeigt während Anmeldung oder Abruf einen Fortschritt.
class _AreaScreen extends StatelessWidget {
  const _AreaScreen({required this.title, required this.controller, required this.sections});

  final String title;
  final SettingsController controller;
  final List<Widget> Function() sections;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Stack(
        children: [
          AbsorbPointer(
            absorbing: controller.isBusy,
            child: Consumer(
              builder: (context, ref, _) {
                ref.watch(coachSettingsProvider);
                return ListView(children: [...sections(), const SizedBox(height: 24)]);
              },
            ),
          ),
          if (controller.isBusy) const Center(child: CircularProgressIndicator()),
        ],
      ),
    ),
  );
}

/// Eingabefeld, das einen Wert des Controllers spiegelt.
class _ControllerField extends StatefulWidget {
  const _ControllerField({
    required this.label,
    required this.value,
    required this.onChanged,
    this.obscure = false,
    this.keyboard,
  });

  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final bool obscure;
  final TextInputType? keyboard;

  @override
  State<_ControllerField> createState() => _ControllerFieldState();
}

class _ControllerFieldState extends State<_ControllerField> {
  late final _text = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_ControllerField old) {
    super.didUpdateWidget(old);
    if (widget.value != _text.text) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: TextField(
      controller: _text,
      obscureText: widget.obscure,
      autocorrect: false,
      enableSuggestions: !widget.obscure,
      keyboardType: widget.keyboard,
      textCapitalization: TextCapitalization.none,
      decoration: InputDecoration(labelText: widget.label),
      onChanged: widget.onChanged,
    ),
  );
}

Widget _status(BuildContext context, String? text) => text == null
    ? const SizedBox.shrink()
    : ListTile(
        title: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );

/// Garmin-Konto (inoffizieller Zugang mit Bestätigungscode).
class _ConnectSection extends ConsumerWidget {
  const _ConnectSection({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(appModelProvider);
    final problem = model.lastReport?.connectProblem;
    return FormSection(
      header: tr('Garmin-Konto'),
      footer: tr(
        'Inoffizieller Zugang wie die Garmin-Connect-App: mehr Werte (Training Readiness, Trainingsstatus, '
        'Endurance Score, Wettkampfprognosen). Das Passwort wird nicht gespeichert, nur das Anmelde-Token im '
        'sicheren Speicher. Fällt der Zugang aus, springt die Personal API ein, sofern ein Key hinterlegt ist.',
      ),
      children: [
        if (controller.connectLoggedIn) ...[
          ListTile(
            leading: Icon(Icons.verified_user, color: AppColors.of(context).good),
            title: Text(
              model.garmin.connect?.email ?? tr('Angemeldet'),
              style: TextStyle(color: AppColors.of(context).good),
            ),
          ),
          ListTile(title: Text(tr('Jetzt abrufen')), onTap: () => unawaited(model.syncNow())),
          ListTile(
            title: Text(tr('Abmelden'), style: TextStyle(color: AppColors.of(context).alert)),
            onTap: controller.logoutConnect,
          ),
        ] else if (controller.awaitingCodeVia != null) ...[
          _ControllerField(
            label: tr('Bestätigungscode'),
            value: controller.connectCode,
            keyboard: TextInputType.number,
            onChanged: controller.setConnectCode,
          ),
          ListTile(
            title: Text(tr('Code bestätigen')),
            enabled: controller.connectCode.length >= 4,
            onTap: controller.submitConnectCode,
          ),
        ] else ...[
          _ControllerField(
            label: tr('E-Mail'),
            value: controller.connectEmail,
            keyboard: TextInputType.emailAddress,
            onChanged: (text) => controller.connectEmail = text,
          ),
          _ControllerField(
            label: tr('Passwort'),
            value: controller.connectPassword,
            obscure: true,
            onChanged: (text) => controller.connectPassword = text,
          ),
          ListTile(title: Text(tr('Anmelden')), onTap: controller.loginConnect),
        ],
        _status(context, controller.connectStatus),
        if (problem != null && controller.connectLoggedIn)
          ListTile(
            leading: Icon(Icons.call_split, color: AppColors.of(context).caution),
            title: Text(
              tr('Personal API ist eingesprungen: {0}', [problem]),
              style: TextStyle(color: AppColors.of(context).caution),
            ),
          ),
      ],
    );
  }
}

/// Garmin Personal API (Rückfall): Key, Ablaufdatum, Abruf.
class _GarminKeySection extends ConsumerWidget {
  const _GarminKeySection({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(appModelProvider);
    final expiry = controller.keyExpiry;
    return FormSection(
      header: tr('Garmin Personal API (Rückfall)'),
      footer: tr(
        'Key erzeugen: Garmin Connect im Browser › Einstellungen › Personal API Key (Laufzeit 1 Jahr). Der Key '
        'bleibt nur im sicheren Speicher dieses Geräts.',
      ),
      children: [
        if (controller.hasGarminKey)
          ListTile(
            leading: Icon(Icons.verified, color: AppColors.of(context).good),
            title: Text(tr('Key hinterlegt'), style: TextStyle(color: AppColors.of(context).good)),
          ),
        if (controller.expiryWarning case final warning?)
          ListTile(
            leading: Icon(Icons.schedule, color: AppColors.of(context).caution),
            title: Text(warning, style: TextStyle(color: AppColors.of(context).caution)),
          ),
        _ControllerField(
          label: controller.hasGarminKey ? tr('Neuen Key einfügen') : tr('Personal API Key'),
          value: controller.garminKeyInput,
          obscure: true,
          onChanged: (text) => controller.garminKeyInput = text,
        ),
        ListTile(
          title: Text(tr('Gültig bis')),
          trailing: Text(GermanFormat.date(CalendarDay.fromDate(expiry))),
          onTap: () async {
            final date = await showDatePicker(
              context: context,
              initialDate: expiry,
              firstDate: DateTime(2020),
              lastDate: DateTime(DateTime.now().year + 2),
            );
            if (date != null) await controller.saveExpiry(date);
          },
        ),
        ListTile(title: Text(tr('Speichern und verbinden')), onTap: controller.saveGarminKey),
        if (controller.hasGarminKey) ...[
          ListTile(title: Text(tr('Jetzt abrufen')), onTap: () => unawaited(model.syncNow())),
          ListTile(
            title: Text(tr('Key entfernen'), style: TextStyle(color: AppColors.of(context).alert)),
            onTap: controller.removeGarminKey,
          ),
        ],
        _status(context, controller.garminStatus),
      ],
    );
  }
}

/// KI-Worker: Adresse, App-Token, Test, SideStore-Quelle und Android-Link.
class _AISection extends ConsumerWidget {
  const _AISection({required this.controller});

  final SettingsController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ai = ref.watch(aiClientProvider);
    return FormSection(
      header: tr('KI-Worker'),
      footer: tr(
        'Adresse und App-Token aus der Einrichtung des Cloudflare Workers (siehe docs/einrichtung.md). '
        'SideStore-Quelle und Android-Link sind privat: Wer den Link hat, kann die App laden – nur an Vertraute '
        'weitergeben.',
      ),
      children: [
        _ControllerField(
          label: 'https://coach-ai.<name>.workers.dev',
          value: controller.workerURLInput,
          keyboard: TextInputType.url,
          onChanged: (text) => controller.workerURLInput = text,
        ),
        _ControllerField(
          label: controller.hasAIToken ? tr('App-Token (gespeichert)') : tr('App-Token'),
          value: controller.appTokenInput,
          obscure: true,
          onChanged: (text) => controller.appTokenInput = text,
        ),
        ListTile(title: Text(tr('Speichern und testen')), onTap: controller.saveAndTestAI),
        _status(context, controller.aiStatus),
        if (ai.sideStoreSourceURL case final source?) SideStoreRows(source: source),
        if (ai.androidDownloadURL != null) const AndroidShareRow(),
      ],
    );
  }
}
