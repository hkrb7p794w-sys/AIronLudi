import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/edition.dart';
import '../../app/user_providers.dart';
import '../../services/endurance/workout_exporter_service.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/error_text.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import '../../ui/weekday_picker.dart';
import '../fuel/fuel_for_slot.dart';
import '../plan/start_unit.dart';
import '../routes/route_for_slot.dart';
import '../subscription/plus_views.dart';
import 'endurance_controller.dart';

part 'endurance_detail_screens.dart';
part 'endurance_setup_screens.dart';

/// „4:30“ bzw. „1:50“ in Sekunden; `null` bei leerer oder ungültiger Eingabe.
int? parseClock(String text) {
  final match = RegExp(r'^\s*(\d{1,2}):(\d{2})\s*$').firstMatch(text);
  if (match == null) return null;
  final seconds = int.parse(match.group(2)!);
  if (seconds >= 60) return null;
  return int.parse(match.group(1)!) * 60 + seconds;
}

String clockText(int seconds) => '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

String _weekdayDate(CalendarDay day) => '${Weekday.values[day.weekdayIndex].short} ${GermanFormat.date(day)}';

Color _phaseColor(EndurancePhase phase) => switch (phase) {
  EndurancePhase.base => AppPalette.blue,
  EndurancePhase.build => AppPalette.orange,
  EndurancePhase.peak => AppPalette.red,
  EndurancePhase.taper => AppPalette.teal,
  EndurancePhase.recovery => AppPalette.green,
  EndurancePhase.race => AppPalette.purple,
};

Color _sportColor(EnduranceSport sport) => switch (sport) {
  EnduranceSport.run => AppPalette.orange,
  EnduranceSport.bike => AppPalette.green,
  EnduranceSport.swim => AppPalette.blue,
};

void _push(BuildContext context, Widget Function(BuildContext) builder) =>
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: builder)));

/// Übersicht des Ausdauerplans im Reiter Training.
class EnduranceScreen extends ConsumerStatefulWidget {
  const EnduranceScreen({super.key});

  @override
  ConsumerState<EnduranceScreen> createState() => _EnduranceScreenState();
}

class _EnduranceScreenState extends ConsumerState<EnduranceScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ref.read(enduranceControllerProvider).refresh());
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(enduranceControllerProvider);
    ref.watch(coachSettingsProvider); // Ziele und Wettkämpfe aus dem Profil
    final plan = controller.plan;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Ausdauerplan')),
        actions: [
          if (controller.isBusy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(appModelProvider).syncNow();
          await controller.refresh();
        },
        child: plan == null ? _empty(context, controller) : _plan(context, controller, plan),
      ),
    );
  }

  Future<void> _setup([KnownGoal? goal]) async {
    final access = ref.read(appAccessProvider);
    if (!await requirePlus(context, PlusFeature.endurancePlan, allowed: access.hasEndurancePlan) || !mounted) return;
    _push(context, (_) => EndurancePlanSetupScreen(goal: goal));
  }

  Widget _empty(BuildContext context, EnduranceController controller) => ListView(
    padding: const EdgeInsets.only(bottom: 32),
    children: [
      FormSection(
        footer: tr(
          'Plan für Laufen, Rad{0} und Schwimmen – auf einen Wettkampf hin (mit Aufbau, Spitze und '
          'Tapering) oder für einen Zeitraum. Kommende Einheiten passen sich an absolvierte Trainings, ausgefallene '
          'Einheiten und deine Erholungswerte an.',
          [AppTerms.pick(tr(' (auch Zwift)'), '')],
        ),
        children: [
          ListTile(
            leading: SportIcon(symbol: 'figure.run', color: AppColors.of(context).caution),
            title: Text(tr('Plan erstellen')),
            subtitle: switch (_nextGoal()) {
              final goal? => Text(tr('Für {0} am {1}', [goal.name, GermanFormat.date(goal.day)])),
              null => Text(tr('Passend zu deinen Zielen und deinem Wochenplan')),
            },
            trailing: ref.watch(appAccessProvider).hasEndurancePlan ? const DisclosureChevron() : const PlusLock(),
            onTap: () => unawaited(_setup()),
          ),
        ],
      ),
      if (controller.hasForeignPlan)
        FormSection(
          children: [
            ListTile(title: Text(tr('Der gespeicherte Plan gehört einem anderen Benutzer und wird nicht angezeigt.'))),
          ],
        ),
      FormSection(
        children: [
          ListTile(
            title: Text(tr('Einzelne Einheit exportieren')),
            subtitle: Text(
              AppTerms.pick(tr('An die Uhr senden, FIT-Datei oder Zwift-Workout'), tr('Als FIT- oder .zwo-Datei')),
            ),
            trailing: const DisclosureChevron(),
            onTap: () => _push(context, (_) => const AdHocWorkoutScreen()),
          ),
        ],
      ),
    ],
  );

  Widget _plan(BuildContext context, EnduranceController controller, EndurancePlan plan) {
    final today = controller.today;
    final week = plan.weekOf(today) ?? (today < plan.firstDay ? plan.weeks.first : plan.weeks.last);
    final request = plan.request;
    final goal = switch (request.mode) {
      PlanningMode.goal => tr('{0} am {1}', [
        request.eventName ?? request.event?.label ?? tr('Ziel'),
        GermanFormat.date(request.eventDay ?? today),
      ]),
      PlanningMode.period => tr('{0} · {1} Wochen', [request.focus.label, plan.weeks.length]),
    };
    final todaySlots = plan.slotsOn(today);
    final load = controller.load;
    final recovery = controller.recovery;
    final lastChanges = plan.adjustments.reversed.take(3).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        FormSection(
          children: [
            ListTile(title: Text(goal), subtitle: Text(request.planSports.map((sport) => sport.label).join(' · '))),
            ListTile(
              title: Text(tr('Woche {0} von {1}', [week.index + 1, plan.weeks.length])),
              trailing: AppChip(text: week.phase.label, color: _phaseColor(week.phase)),
            ),
            if (load != null)
              LabeledRow(
                label: tr('Fitness · Ermüdung · Form'),
                value: '${load.fitness.round()} · ${load.fatigue.round()} · ${load.form.round()}',
              ),
            if (recovery != null) LabeledRow(label: tr('Erholung heute'), value: recovery.label),
          ],
        ),
        if (!ref.watch(appAccessProvider).hasEndurancePlan)
          FormSection(
            children: [
              PlusNotice(
                feature: PlusFeature.endurancePlan,
                title: tr('Dein Plan passt sich gerade nicht an'),
                detail: tr('Er bleibt sichtbar. Mit Abo richtet er sich wieder nach Training und Erholung.'),
              ),
            ],
          ),
        if (_changedGoal(plan) case final changed?)
          FormSection(
            footer: tr('Dein Plan richtet sich noch nach dem bisherigen Ziel.'),
            children: [
              ListTile(
                leading: Icon(Icons.flag_outlined, color: AppColors.of(context).caution),
                title: Text(tr('Neues Ziel: {0} am {1}', [changed.name, GermanFormat.date(changed.day)])),
                subtitle: Text(tr('Plan dafür erstellen')),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(_setup(changed)),
              ),
            ],
          ),
        if (controller.message case final message?) FormSection(children: [ListTile(title: Text(message))]),
        FormSection(
          header: tr('Heute'),
          children: [
            if (todaySlots.isEmpty) ListTile(title: Text(tr('Keine Einheit geplant'))),
            for (final slot in todaySlots) _SlotTile(slot: slot),
          ],
        ),
        FormSection(
          header: tr('Diese Woche'),
          children: [
            for (final slot in plan.slotsInWeek(week.index)) _SlotTile(slot: slot, showDay: true),
            ListTile(
              title: Text(tr('Gesamtplan')),
              subtitle: Text(tr('{0} Wochen, {1} Einheiten', [plan.weeks.length, plan.slots.length])),
              trailing: const DisclosureChevron(),
              onTap: () => _push(context, (_) => const EnduranceOverviewScreen()),
            ),
          ],
        ),
        if (ref.watch(editionProvider).hasGarminAccess)
          FormSection(
            header: tr('Garmin'),
            footer: tr(
              'Überträgt die Einheiten dieser und der nächsten {0} Kalenderwochen samt '
              'Schritten und Zielen (Pace, Watt, Puls) in den Garmin-Connect-Kalender und ersetzt sie, sobald sich der Plan ändert. Inoffizielle Schnittstelle – '
              'Garmin kann sie jederzeit ändern.',
              [WorkoutExporterService.syncWeeks - 1],
            ),
            children: [
              SwitchListTile.adaptive(
                title: Text(tr('Automatisch in den Garmin-Kalender')),
                value: plan.autoSyncGarmin,
                onChanged: controller.isBusy ? null : (value) => unawaited(controller.setAutoSync(value)),
              ),
              if (plan.autoSyncGarmin)
                ListTile(
                  title: Text(tr('Jetzt abgleichen')),
                  textColor: Theme.of(context).colorScheme.primary,
                  onTap: controller.isBusy ? null : () => unawaited(controller.refresh()),
                ),
            ],
          ),
        FormSection(
          header: tr('Anpassungen'),
          children: [
            if (lastChanges.isEmpty) ListTile(title: Text(tr('Noch keine – der Plan läuft wie erstellt.'))),
            for (final entry in lastChanges)
              ListTile(title: Text('${_weekdayDate(entry.day)} · ${entry.cause.label}'), subtitle: Text(entry.reason)),
            if (plan.adjustments.length > 3)
              ListTile(
                title: Text(tr('Alle Anpassungen')),
                trailing: const DisclosureChevron(),
                onTap: () => _push(context, (_) => const EnduranceAdjustmentsScreen()),
              ),
          ],
        ),
        FormSection(
          children: [
            ListTile(
              title: Text(tr('Schwellenwerte')),
              subtitle: Text(_thresholdText(request.thresholds)),
              trailing: const DisclosureChevron(),
              onTap: () => _push(context, (_) => ThresholdsScreen(initial: request.thresholds)),
            ),
            ListTile(
              title: Text(tr('Einzelne Einheit exportieren')),
              trailing: const DisclosureChevron(),
              onTap: () => _push(context, (_) => const AdHocWorkoutScreen()),
            ),
            ListTile(
              title: Text(tr('Neuen Plan erstellen')),
              trailing: const DisclosureChevron(),
              onTap: () => unawaited(_setup()),
            ),
            ListTile(
              title: Text(tr('Plan löschen')),
              textColor: Theme.of(context).colorScheme.error,
              onTap: () => unawaited(_confirmDelete(context, controller)),
            ),
          ],
        ),
      ],
    );
  }

  List<KnownGoal> _knownGoals() {
    final settings = ref.read(coachSettingsProvider);
    return EnduranceGoals.known(settings.profile, settings.season, today: CalendarDay.today());
  }

  KnownGoal? _nextGoal() => _knownGoals().firstOrNull;

  KnownGoal? _changedGoal(EndurancePlan plan) => EnduranceGoals.changedGoal(plan, _knownGoals());

  Future<void> _confirmDelete(BuildContext context, EnduranceController controller) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Plan löschen?')),
        content: Text(tr('Kommende Einheiten im Garmin-Kalender werden ebenfalls entfernt.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Löschen'))),
        ],
      ),
    );
    if (confirmed == true) await controller.delete();
  }
}

String _thresholdText(AthleteThresholds thresholds) {
  final parts = [
    if (thresholds.runThresholdPace case final pace?) tr('Lauf {0} /km', [clockText(pace)]),
    if (thresholds.ftpWatts case final ftp?) 'FTP $ftp W',
    if (thresholds.swimCss case final css?) 'CSS ${clockText(css)} /100 m',
    if (thresholds.runThresholdHeartRate case final hr?) tr('Schwellenpuls {0}', [hr]),
  ];
  return parts.isEmpty ? tr('Keine – Ziele nur als Zonen') : parts.join(' · ');
}
