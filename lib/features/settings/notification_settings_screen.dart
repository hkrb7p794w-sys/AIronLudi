import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../platform/notifications.dart';
import '../../services/providers.dart';
import '../../services/routing/location_source.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'lock_screen_settings.dart';
import 'settings_sections.dart';

/// Alle Mitteilungen der App an einem Ort, jede mit eigenem Schalter. Manche stehen zusätzlich bei ihrem Thema
/// (Ernährung, Schwimmen, Schlaf-Coach) – es ist dieselbe Einstellung. Geplant wird nach jeder Änderung neu
/// (`RootShell`).
class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});

  @override
  ConsumerState<NotificationSettingsScreen> createState() => _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends ConsumerState<NotificationSettingsScreen> {
  /// Erlaubnis im System; `null`: noch nicht geprüft oder nicht feststellbar.
  bool? _allowed;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Nach dem Umweg über die Systemeinstellungen stimmt der Hinweis wieder.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_check()));
    unawaited(_check());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<bool> _check({bool ask = false}) async {
    final center = ref.read(notificationCenterProvider);
    if (center == null) return false;
    final allowed = await center.permission(requestIfNeeded: ask) == NotificationPermission.allowed;
    if (mounted) setState(() => _allowed = allowed);
    return allowed;
  }

  /// Fragt das System; wer schon abgelehnt hat, bekommt keine Frage mehr und landet in den Systemeinstellungen.
  Future<void> _allow() async {
    final model = ref.read(appModelProvider);
    if (await _check(ask: true)) {
      await model.refreshReminders();
    } else {
      await DeviceLocationSource.openSettings();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final reminders = settings.reminders;
    final season = settings.profile.mode == ProfileMode.season;
    void change(void Function(ReminderSettings value) update) {
      final copy = reminders.copy();
      update(copy);
      settings.reminders = copy;
    }

    Widget toggle(
      String title,
      String subtitle,
      bool value,
      void Function(ReminderSettings value, bool on) update, {
      Key? key,
    }) => SwitchListTile.adaptive(
      key: key ?? ValueKey('mitteilung:$title'),
      title: Text(title),
      subtitle: Text(subtitle),
      value: value,
      onChanged: (on) => change((value) => update(value, on)),
    );

    Widget time(String title, int hour, int minute, void Function(ReminderSettings value, TimeOfDay time) update) =>
        ListTile(
          title: Text(title),
          trailing: Text(timeText(context, hour, minute)),
          onTap: () async {
            final picked = await pickTime(context, hour, minute);
            if (picked != null) change((value) => update(value, picked));
          },
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Mitteilungen')),
      body: ListView(
        children: [
          if (_allowed == false)
            FormSection(
              children: [
                ListTile(
                  key: const ValueKey('mitteilungen:erlauben'),
                  leading: Icon(Icons.notifications_off_outlined, color: AppColors.of(context).caution),
                  title: const Text('Mitteilungen erlauben'),
                  subtitle: const Text('Im System sind sie für AIronLudi aus. Bis dahin kommt keine davon an.'),
                  trailing: const DisclosureChevron(),
                  onTap: () => unawaited(_allow()),
                ),
              ],
            ),
          FormSection(
            header: 'Training',
            footer: season
                ? 'Erinnert an die festen Einheiten des Saisonplans.'
                : 'In der Mitteilung kannst du die Einheit verschieben oder diese Woche auslassen. Der Wochenplan '
                      'selbst bleibt dabei unverändert.',
            children: [
              toggle(
                'An Trainingstagen erinnern',
                'Was heute ansteht',
                reminders.enabled,
                (value, on) => value.enabled = on,
              ),
              if (reminders.enabled)
                time(
                  'Uhrzeit',
                  reminders.hour,
                  reminders.minute,
                  (value, time) => value
                    ..hour = time.hour
                    ..minute = time.minute,
                ),
              toggle(
                'Sonntags „Nächste Woche planen“',
                'Kurz auf die kommende Woche schauen',
                reminders.weekPlanning,
                (value, on) => value.weekPlanning = on,
              ),
              if (reminders.weekPlanning)
                time(
                  'Uhrzeit am Sonntag',
                  reminders.planningHour,
                  reminders.planningMinute,
                  (value, time) => value
                    ..planningHour = time.hour
                    ..planningMinute = time.minute,
                ),
              if (season)
                toggle(
                  'Ausrüstung am Vorabend (18 Uhr)',
                  'Vor dem Schwimmen: Badesachen, Brille, Schloss',
                  reminders.equipment,
                  (value, on) => value.equipment = on,
                ),
              toggle(
                'An den FTP-Test erinnern',
                'AIronQuads: nach dem letzten Test an einen neuen erinnern',
                reminders.ftpRetest,
                (value, on) => value.ftpRetest = on,
                key: const ValueKey('erinnerung:ftp'),
              ),
              if (reminders.ftpRetest)
                ListTile(
                  key: const ValueKey('erinnerung:ftp-takt'),
                  title: const Text('Abstand des FTP-Tests'),
                  trailing: DropdownButton<int>(
                    value: reminders.ftpRetestWeeks,
                    items: [
                      for (final weeks in ({...FtpRetest.weekChoices, reminders.ftpRetestWeeks}.toList()..sort()))
                        DropdownMenuItem(value: weeks, child: Text('$weeks Wochen')),
                    ],
                    onChanged: (weeks) {
                      if (weeks != null) change((value) => value.ftpRetestWeeks = weeks);
                    },
                  ),
                ),
            ],
          ),
          FormSection(
            header: 'Während Einheit, Fahrt und Route',
            footer: 'Ist die App offen, meldet sie sich selbst mit Ton oder Vibration.',
            children: [
              toggle(
                'Pause vorbei',
                'Gym: Ende der Satzpause mit der nächsten Übung',
                reminders.restOver,
                (value, on) => value.restOver = on,
              ),
              toggle(
                'Event in AIronQuads',
                'Zehn Minuten vor dem Start, wenn du dabei bist',
                reminders.squadEvent,
                (value, on) => value.squadEvent = on,
              ),
              toggle(
                'Abseits der Route',
                'Route folgen: wenn du die Linie verlässt',
                reminders.offRoute,
                (value, on) => value.offRoute = on,
              ),
              toggle(
                'Ziel der Route erreicht',
                'Route folgen: bei der Ankunft',
                reminders.routeArrival,
                (value, on) => value.routeArrival = on,
              ),
            ],
          ),
          FormSection(
            header: 'Gesundheit und Schlaf',
            children: [
              toggle(
                'Morgens um 8 Uhr Morgenbericht',
                'Einordnung der letzten Nacht',
                reminders.morningReport,
                (value, on) => value.morningReport = on,
              ),
              SwitchListTile.adaptive(
                key: const ValueKey('mitteilung:schlafenszeit'),
                title: const Text('30 min vor der Schlafenszeit'),
                subtitle: const Text('Zeit aus dem Schlaf-Coach; braucht Schlafdaten von drei Nächten'),
                value: settings.sleep.reminder,
                onChanged: (on) => settings.sleep = settings.sleep..reminder = on,
              ),
            ],
          ),
          const MealReminderSection(),
          FormSection(
            header: 'Ernährung und KI',
            children: [
              toggle(
                'Abends um 20 Uhr „Tag auswerten“',
                'Ernährung und Training des Tages ansehen',
                reminders.nutritionReview,
                (value, on) => value.nutritionReview = on,
              ),
              toggle(
                'Mahlzeit nachgetragen',
                'Wenn ein wartendes Foto im Hintergrund eingetragen wurde',
                reminders.loggedMeal,
                (value, on) => value.loggedMeal = on,
              ),
              toggle(
                'Neue Wochenanalyse',
                settings.weeklyAnalysis.enabled
                    ? 'Wenn die KI neue Empfehlungen hat'
                    : 'Die Wochenanalyse ist aus (Ich › KI und Automatisierung)',
                reminders.weeklyAnalysis,
                (value, on) => value.weeklyAnalysis = on,
              ),
            ],
          ),
          const LiveActivitySection(header: 'Live auf dem Sperrbildschirm'),
          if (Platform.isAndroid)
            const FormSection(
              footer:
                  'Solange die App im Hintergrund Puls oder Standort liest, verlangt Android eine laufende Mitteilung. '
                  'Sie verschwindet mit dem Ende von Einheit, Fahrt oder Route.',
              children: [],
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Erinnerungen an Mahlzeiten, je Mahlzeit Schalter und Uhrzeit (unter „Mitteilungen“ und „Ernährung“).
class MealReminderSection extends ConsumerWidget {
  const MealReminderSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final store = ref.watch(settingsStoreProvider);
    final meals = settings.reminders.meals;
    void change(MealCategory category, MealReminderSlot slot) {
      final copy = settings.reminders.copy();
      copy.meals[category] = slot;
      settings.reminders = copy;
    }

    // „Statt als Mitteilung auf dem Sperrbildschirm“ steht nicht in [CoachSettings]: auf den Speicher hören.
    return StreamBuilder<String>(
      stream: store.changes,
      builder: (context, _) => FormSection(
        header: 'Erinnerungen an Mahlzeiten',
        footer: store.boolValue(SettingsKeys.mealsLiveActivity) && store.boolValue(SettingsKeys.mealsLiveReminders)
            ? 'Zur gewohnten Zeit steht die Erinnerung auf dem Sperrbildschirm statt als Mitteilung (Ich › '
                  'Sperrbildschirm).'
            : 'Zur gewohnten Zeit kommt eine Mitteilung – aber nur, wenn die Mahlzeit an dem Tag noch nicht erfasst '
                  'ist. Die Zeiten gelten in der aktuellen Zeitzone, auch auf Reisen.',
        children: [
          for (final category in MealReminderSettings.categories) ...[
            SwitchListTile.adaptive(
              title: Text(category.label),
              value: meals[category]?.enabled ?? false,
              onChanged: (on) =>
                  change(category, (meals[category] ?? MealReminderSlot(hour: 12, minute: 0)).copyWith(enabled: on)),
            ),
            if (meals[category] case final slot? when slot.enabled)
              ListTile(
                title: const Text('Uhrzeit'),
                trailing: Text(timeText(context, slot.hour, slot.minute)),
                onTap: () async {
                  final time = await pickTime(context, slot.hour, slot.minute);
                  if (time != null) {
                    change(category, MealReminderSlot(enabled: true, hour: time.hour, minute: time.minute));
                  }
                },
              ),
          ],
        ],
      ),
    );
  }
}
