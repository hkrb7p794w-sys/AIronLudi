import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/widgets/widget_providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../indoor/indoor_providers.dart';
import '../record/record_providers.dart';

/// Neuen Stand sofort zeigen bzw. beenden und die Mitteilungen neu planen.
Future<void> _applyLockScreen(WidgetRef ref) async {
  // Vor dem Warten lesen: Die Seite kann inzwischen geschlossen sein.
  final model = ref.read(appModelProvider);
  await ref.read(widgetPublisherProvider).publish();
  await model.refreshReminders();
}

/// Live-Aktivitäten auf dem Sperrbildschirm an einem Ort: welche Bereiche (Gym, Fahrt in AIronQuads, Ernährung)
/// erscheinen dürfen, was die Karte der Einheit zeigt und ob die Erinnerung an Mahlzeiten dort statt als Mitteilung
/// steht. Während einer Einheit oder Fahrt hat sie Vorrang (`LockScreenActivities`).
class LockScreenSettingsScreen extends ConsumerStatefulWidget {
  const LockScreenSettingsScreen({super.key, this.ios});

  /// Für Tests; sonst die Plattform des Geräts.
  final bool? ios;

  @override
  ConsumerState<LockScreenSettingsScreen> createState() => _LockScreenSettingsScreenState();
}

class _LockScreenSettingsScreenState extends ConsumerState<LockScreenSettingsScreen> {
  late final SettingsStore _store = ref.read(settingsStoreProvider);

  Future<void> _setMealReminders(bool on) async {
    // Der Speicher kennt den neuen Wert sofort; geschrieben wird im Hintergrund.
    final saved = _store.setBool(SettingsKeys.mealsLiveReminders, on);
    setState(() {});
    final applied = _applyLockScreen(ref);
    await saved;
    await applied;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final gym = settings.gym;
    final meals = _store.boolValue(SettingsKeys.mealsLiveActivity);
    final replacesNotifications = ref.watch(mealsReplaceNotificationsProvider);
    void change(void Function(GymSettings gym) edit) {
      edit(gym);
      settings.gym = gym;
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('Sperrbildschirm'))),
      body: ListView(
        children: [
          LiveActivitySection(header: tr('Erlaubte Bereiche'), onChanged: () => setState(() {})),
          if (gym.liveActivity)
            FormSection(
              header: tr('Ansicht der Gym-Einheit'),
              children: [
                // Vorschau der gewählten Ansicht mit Beispielwerten.
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: LiquidSwitcher(
                    child: LiveActivityPreview(key: ValueKey(gym.liveActivityLayout), layout: gym.liveActivityLayout),
                  ),
                ),
                RadioGroup<WorkoutActivityLayout>(
                  groupValue: gym.liveActivityLayout,
                  onChanged: (layout) {
                    if (layout != null) change((gym) => gym.liveActivityLayout = layout);
                  },
                  child: Column(
                    children: [
                      for (final layout in WorkoutActivityLayout.values)
                        RadioListTile<WorkoutActivityLayout>(
                          value: layout,
                          title: Text(layout.label),
                          subtitle: Text(layout.detail),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          FormSection(
            header: tr('Erinnerung an Mahlzeiten'),
            footer: replacesNotifications
                ? tr(
                    'Statt einer Mitteilung zeigt „Mahlzeiten heute“ die nächste Mahlzeit – zur gewohnten Zeit (Ich › Ernährung '
                    '› Erinnerungen an Mahlzeiten) als „Zeit fürs Mittagessen“, ohne Ton und ohne Banner. Mitteilungen für Mahlzeiten '
                    'entfallen dann. Ohne eingeschaltete Essenszeiten gelten 8:00, 12:30 und 19:00 Uhr. Öffnest du die App '
                    'länger nicht, blendet das System die Karte nach einigen Stunden aus – dann erscheint auch keine '
                    'Erinnerung.',
                  )
                : tr(
                    'Die Daueranzeige „Mahlzeiten heute“ nennt auch die nächste Mahlzeit, ohne Ton und ohne Banner. Android erneuert '
                    'sie nur, während die App läuft. Mitteilungen für Mahlzeiten kommen deshalb weiter zur gewohnten Zeit (Ich › '
                    'Ernährung › Erinnerungen an Mahlzeiten). Ohne eingeschaltete Essenszeiten gelten in der Anzeige 8:00, 12:30 '
                    'und 19:00 Uhr.',
                  ),
            children: [
              SwitchListTile.adaptive(
                title: Text(
                  replacesNotifications
                      ? tr('Auf dem Sperrbildschirm statt als Mitteilung')
                      : tr('Nächste Mahlzeit auch auf dem Sperrbildschirm'),
                ),
                value: meals && _store.boolValue(SettingsKeys.mealsLiveReminders),
                onChanged: meals ? (on) => unawaited(_setMealReminders(on)) : null,
              ),
            ],
          ),
          if (widget.ios ?? Platform.isIOS) const _LockScreenButtons(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Anleitung für die Knöpfe unten am Sperrbildschirm und das Widget „Kurzbefehl“ (nur iPhone; einrichten kann sie nur
/// die Person selbst in iOS). Die Knöpfe stehen in `ios/CoachWidgets/Controls.swift`.
class _LockScreenButtons extends StatelessWidget {
  const _LockScreenButtons();

  @override
  Widget build(BuildContext context) => FormSection(
    header: tr('Knöpfe zum Schnellstart'),
    footer: tr(
      'Zur Wahl stehen Mahlzeit erfassen, Mahlzeit fotografieren, Barcode scannen, 250 ml Wasser, Training starten, '
      'Aufzeichnen, AIronQuads und „Bereich öffnen“ (frei wählbar). Dieselben Knöpfe gibt es im Kontrollzentrum und für die '
      'Aktionstaste.',
    ),
    children: [
      ListTile(
        leading: Icon(Icons.flashlight_on_outlined),
        title: Text(tr('Statt Taschenlampe oder Kamera')),
        subtitle: Text(
          tr(
            'Sperrbildschirm gedrückt halten › Anpassen › Sperrbildschirm. Unten beim Knopf auf „–“ und dann auf „+“ '
            'tippen, AIronLudi suchen und wählen. Zum Auslösen den Knopf kurz gedrückt halten.',
          ),
        ),
      ),
      ListTile(
        leading: Icon(Icons.widgets_outlined),
        title: Text(tr('Unter der Uhr')),
        subtitle: Text(
          tr(
            'An derselben Stelle das Feld unter der Uhr antippen und bei AIronLudi „Kurzbefehl“ wählen. Noch einmal '
            'antippen legt fest, was er öffnet.',
          ),
        ),
      ),
    ],
  );
}

/// Schalter der Live-Aktivitäten (Gym-Einheit, Aufzeichnung, Fahrt, Ernährung), unter „Sperrbildschirm“ und „Mitteilungen“.
class LiveActivitySection extends ConsumerStatefulWidget {
  const LiveActivitySection({super.key, required this.header, this.onChanged});

  final String header;

  /// „Ernährung“ umgeschaltet (steht nicht in [CoachSettings], die umgebende Seite erfährt es sonst nicht).
  final VoidCallback? onChanged;

  @override
  ConsumerState<LiveActivitySection> createState() => _LiveActivitySectionState();
}

class _LiveActivitySectionState extends ConsumerState<LiveActivitySection> {
  late final SettingsStore _store = ref.read(settingsStoreProvider);

  Future<void> _setMeals(bool on) async {
    final saved = _store.setBool(SettingsKeys.mealsLiveActivity, on);
    setState(() {});
    widget.onChanged?.call();
    final applied = _applyLockScreen(ref);
    await saved;
    await applied;
  }

  /// Fahrt in AIronQuads (fehlt = an); eine laufende Fahrt erscheint bzw. verschwindet sofort.
  Future<void> _setRide(bool on) async {
    // Der Speicher kennt den neuen Wert sofort; geschrieben wird im Hintergrund.
    final saved = on
        ? _store.remove(SettingsKeys.trainerLiveActivity)
        : _store.setBool(SettingsKeys.trainerLiveActivity, false);
    setState(() {});
    ref.read(rideLiveActivityProvider).update();
    await saved;
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final gym = settings.gym;
    final trainsStrength = settings.profile.trains(TrainingSport.strength);
    final meals = _store.boolValue(SettingsKeys.mealsLiveActivity);
    final ride =
        !_store.contains(SettingsKeys.trainerLiveActivity) || _store.boolValue(SettingsKeys.trainerLiveActivity);
    final record = ref.watch(recordProvider);
    final android = !Platform.isIOS;
    return FormSection(
      header: widget.header,
      footer: tr(
        'Läuft eine Gym-Einheit, Aufzeichnung oder Fahrt, hat sie Vorrang: „Mahlzeiten heute“ tritt so lange zurück und '
        'erscheint danach wieder. {0}',
        [
          android
              ? tr('Unter Android als dauerhafte, lautlose Mitteilung.')
              : tr(
                  'Abschalten '
                  'lässt sich alles auch in den iOS-Einstellungen unter AIronLudi › Live-Aktivitäten.',
                ),
        ],
      ),
      children: [
        SwitchListTile.adaptive(
          secondary: const Icon(Icons.fitness_center),
          title: Text(tr('Gym-Einheit')),
          subtitle: Text(trainsStrength ? tr('Pause und nächster Satz') : tr('Krafttraining ist nicht im Profil')),
          value: gym.liveActivity,
          onChanged: (value) => settings.gym = gym..liveActivity = value,
        ),
        SwitchListTile.adaptive(
          key: const ValueKey('sperrbildschirm:aufzeichnung'),
          secondary: const Icon(Icons.directions_run),
          title: Text(tr('Aufzeichnung unterwegs')),
          subtitle: Text(tr('Strecke, Zeit und Pace; Pause per Knopf')),
          value: record.settings.liveActivity,
          onChanged: (on) => record.updateSettings(record.settings.copyWith(liveActivity: on)),
        ),
        SwitchListTile.adaptive(
          key: const ValueKey('sperrbildschirm:fahrt'),
          secondary: const Icon(Icons.directions_bike),
          title: Text(tr('Fahrt in AIronQuads')),
          subtitle: Text(tr('Abschnitt, Watt und Restzeit; Pause und Verpflegung per Knopf')),
          value: ride,
          onChanged: (on) => unawaited(_setRide(on)),
        ),
        SwitchListTile.adaptive(
          secondary: const Icon(Icons.restaurant),
          title: Text(tr('Ernährung')),
          subtitle: Text(tr('Mahlzeiten heute, Serie und übrige Kalorien')),
          value: meals,
          onChanged: (on) => unawaited(_setMeals(on)),
        ),
      ],
    );
  }
}

/// Vorschau der Live-Aktivität einer Gym-Einheit auf dem Sperrbildschirm (Beispielwerte). Das echte Widget bleibt
/// nativ (ActivityKit bzw. Android-Mitteilung); die Vorschau zeigt nur, welche Teile die gewählte Ansicht enthält.
class LiveActivityPreview extends StatelessWidget {
  const LiveActivityPreview({super.key, required this.layout});

  final WorkoutActivityLayout layout;

  @override
  Widget build(BuildContext context) {
    // Sperrbildschirm-Karten sind immer dunkel – unabhängig vom Erscheinungsbild der App.
    const label = TextStyle(fontSize: 13, color: Color(0x99FFFFFF), fontWeight: FontWeight.w500);
    const accent = Color(0xFF30D158);
    Widget control(String value, String unit) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0x1AFFFFFF),
          borderRadius: LiquidRadii.innerAll,
          border: Border.all(color: const Color(0x1FFFFFFF), width: 0.5),
        ),
        child: Row(
          children: [
            const Icon(Icons.remove, size: 16, color: Colors.white70),
            Expanded(
              child: Text(
                '$value $unit',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppPalette.onColor, fontWeight: FontWeight.w600, fontSize: 15),
              ),
            ),
            const Icon(Icons.add, size: 16, color: Colors.white70),
          ],
        ),
      ),
    );
    return Semantics(
      label: tr('Vorschau: {0}', [layout.label]),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: LiquidRadii.cardAll,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xE61C2233), Color(0xF20B0E16)],
          ),
          border: Border.all(color: const Color(0x33FFFFFF), width: 1),
          boxShadow: LiquidTheme.of(context).ambientShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                const Icon(Icons.fitness_center, size: 16, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    layout.showsExercise ? tr('Bankdrücken · Satz 2 von 4') : tr('Satzpause'),
                    style: const TextStyle(color: AppPalette.onColor, fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                ),
                Text(tr('Beispiel'), style: label),
              ],
            ),
            if (layout.showsTimer)
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '1:30',
                    style: LiquidText.kpi(
                      context,
                      size: layout.showsExercise ? 34 : 48,
                    ).copyWith(color: AppPalette.onColor),
                  ),
                  const SizedBox(width: 10),
                  Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text(tr('Pause'), style: label),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 90,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: const LinearProgressIndicator(
                        value: 0.6,
                        minHeight: 6,
                        color: accent,
                        backgroundColor: Color(0x26FFFFFF),
                      ),
                    ),
                  ),
                ],
              ),
            if (layout.showsExercise)
              Row(
                spacing: 8,
                children: [control(Units.isImperial ? '175' : '80', Units.weightUnit), control('8', tr('Wdh.'))],
              ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                gradient: LiquidGradients.linear(accent),
                borderRadius: BorderRadius.circular(LiquidRadii.pill),
              ),
              child: Text(
                tr('Satz erledigt'),
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.onColor, fontWeight: FontWeight.w600, fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
