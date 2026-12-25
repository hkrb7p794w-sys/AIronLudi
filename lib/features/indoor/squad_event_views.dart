import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';
import 'indoor_route_views.dart';
import 'squad_controller.dart';
import 'squad_lobby_screen.dart';
import 'squad_views.dart';

/// Event planen: Startzeit (Ortszeit) und ob es für alle mit Konto in der Liste steht.
typedef SquadEventPlan = ({DateTime start, bool isPublic});

/// Zeile eines Events in der Liste: Start (bzw. „läuft seit“), wer dabei ist, Strecke oder Workout, von wem.
String squadEventCaption(SquadController squads, Squad event) {
  final now = squads.now();
  final start = squads.startOf(event);
  final joined = event.joined.length;
  return [
    switch (start) {
      final start? when start.isAfter(now) => SquadEvent.startLabel(start, now: now),
      final start? => tr('läuft seit {0}', [RideRecords.clock(now.difference(start).inSeconds)]),
      null => tr('ohne Startzeit'),
    },
    if (event.status == SquadStatus.joined)
      joined <= 1 ? tr('du bist dabei') : tr('du und {0} weitere', [joined - 1])
    else
      tr('{0} dabei', [joined]),
    if (event.hasRoute) routeKilometers(event.length) else tr('Workout'),
    if (!event.isHost && event.host != null) tr('von {0}', [event.host!.displayName]),
  ].join(' · ');
}

/// Offene Events aller mit Konto: beitreten ohne Code, gemeinsamer Start zur festen Zeit, alle live auf Karte und
/// Profil. [onPlanRoute] öffnet die Strecken (dort „Als Event planen“ in der Vorschau).
class IndoorEventSection extends ConsumerStatefulWidget {
  const IndoorEventSection({super.key, required this.onPlanRoute});

  final VoidCallback onPlanRoute;

  @override
  ConsumerState<IndoorEventSection> createState() => _IndoorEventSectionState();
}

class _IndoorEventSectionState extends ConsumerState<IndoorEventSection> {
  var _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await ref.read(squadProvider).refreshList();
    if (mounted) setState(() => _retrying = false);
  }

  /// Auf einer Strecke (in deren Vorschau) oder mit einem Workout im ERG.
  Future<void> _plan() async {
    // true: auf einer Strecke, false: mit einem Workout.
    final onRoute = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, LiquidSpacing.s),
              child: Text(tr('Event planen'), style: AppText.title(context)),
            ),
            ListTile(
              key: const ValueKey('quads:event-art:strecke'),
              leading: const Icon(Icons.map_outlined),
              title: Text(tr('Auf einer Strecke')),
              subtitle: Text(tr('In der Vorschau der Strecke „Als Event planen“')),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              key: const ValueKey('quads:event-art:workout'),
              leading: const Icon(Icons.fitness_center),
              title: Text(tr('Mit einem Workout')),
              subtitle: Text(tr('Alle im ERG, jede Person nach ihrer FTP')),
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
    if (!mounted || onRoute == null) return;
    if (onRoute) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Wähle eine Strecke und tippe in ihrer Vorschau auf „Als Event planen“.'))),
      );
      widget.onPlanRoute();
      return;
    }
    final workout = await showSquadWorkoutPicker(context);
    if (workout == null || !mounted) return;
    final plan = await showSquadEventSheet(context, title: workout.title, clock: ref.read(squadProvider).now);
    if (plan == null || !mounted) return;
    await openSquadLobby(context, ref, workout: shareWorkout(ref, workout), event: plan);
  }

  @override
  Widget build(BuildContext context) {
    final squads = ref.watch(squadProvider);
    ref.watch(accountServiceProvider);
    // Ohne Konto steht der Hinweis zum Anmelden schon unter „Squads“.
    if (!squads.isAvailable) return const SizedBox.shrink();
    final events = squads.events;
    return FormSection(
      header: tr('Events'),
      footer: tr(
        'Offene Events sehen alle mit Konto auf diesem Server. Wer mitfährt, erscheint live auf Karte und Profil; '
        'zur Startzeit fahren alle gemeinsam los.',
      ),
      children: [
        if (events.isEmpty && squads.listError != null)
          ErrorNotice(
            key: const ValueKey('quads:events-fehler'),
            title: tr('Events nicht geladen'),
            message: squads.listError,
            busy: _retrying,
            onRetry: _retry,
          )
        else if (!squads.listLoaded)
          LoadingNotice(key: ValueKey('quads:events-laden'), text: tr('Events werden geladen …'))
        else if (events.isEmpty)
          EmptyNotice(
            key: const ValueKey('quads:events-leer'),
            text: tr('Gerade ist kein Event geplant.'),
            action: tr('Event planen'),
            icon: Icons.event_outlined,
            onAction: _plan,
          )
        else ...[
          for (final event in events)
            ListTile(
              key: ValueKey('quads:event:${event.code}'),
              leading: Icon(event.status == SquadStatus.joined ? Icons.event_available : Icons.event_outlined),
              title: Text(event.title),
              subtitle: Text(squadEventCaption(squads, event)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openSquadLobby(context, ref, code: event.code),
            ),
          ListTile(
            key: const ValueKey('quads:event-planen'),
            leading: const Icon(Icons.edit_calendar_outlined),
            title: Text(tr('Event planen')),
            subtitle: Text(tr('Auf einer Strecke oder mit einem Workout')),
            trailing: const Icon(Icons.chevron_right),
            onTap: squads.busy ? null : _plan,
          ),
        ],
      ],
    );
  }
}

/// Startzeit und Sichtbarkeit eines Events wählen; `null` bei Abbruch. [title]: Strecke bzw. Workout; [clock]: Uhr des
/// Squads (dieselbe, mit der die Startzeit an den Worker geht).
Future<SquadEventPlan?> showSquadEventSheet(
  BuildContext context, {
  required String title,
  required DateTime Function() clock,
}) => showModalBottomSheet<SquadEventPlan>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _SquadEventSheet(title: title, clock: clock),
);

class _SquadEventSheet extends StatefulWidget {
  const _SquadEventSheet({required this.title, required this.clock});

  final String title;
  final DateTime Function() clock;

  @override
  State<_SquadEventSheet> createState() => _SquadEventSheetState();
}

class _SquadEventSheetState extends State<_SquadEventSheet> {
  /// Vorschlag: zur nächsten vollen Stunde, mit mindestens einer halben Stunde zum Beitreten.
  late DateTime _start = () {
    final now = widget.clock();
    var start = DateTime(now.year, now.month, now.day, now.hour + 1);
    if (start.difference(now) < const Duration(minutes: 30)) start = start.add(const Duration(hours: 1));
    return start;
  }();
  var _public = true;

  bool get _valid => SquadEvent.isValidStart(_start, now: widget.clock());

  Future<void> _pick() async {
    final now = widget.clock();
    final date = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(SquadEvent.maxLead),
      locale: pickerLocale,
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_start));
    if (!mounted) return;
    setState(
      () =>
          _start = DateTime(date.year, date.month, date.day, time?.hour ?? _start.hour, time?.minute ?? _start.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valid = _valid;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
              child: Text(tr('Event planen'), style: AppText.title(context)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, LiquidSpacing.xs, LiquidSpacing.page, 0),
              child: Text(widget.title, style: AppText.body(context).copyWith(color: AppColors.muted(context))),
            ),
            FormSection(
              footer: _public
                  ? tr('Steht unter „Events“: Alle mit Konto auf diesem Server sehen es und fahren ohne Code mit.')
                  : tr('Nur mit Code, Link oder Einladung aus deiner Freundesliste.'),
              children: [
                ListTile(
                  key: const ValueKey('quads:event-start'),
                  leading: const Icon(Icons.schedule),
                  title: Text(tr('Start')),
                  trailing: Text(SquadEvent.startLabel(_start, now: widget.clock()), style: AppText.body(context)),
                  onTap: _pick,
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('quads:event-offen'),
                  value: _public,
                  onChanged: (value) => setState(() => _public = value),
                  title: Text(tr('Für alle mit Konto')),
                ),
              ],
            ),
            if (!valid)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
                child: Text(
                  tr('Der Start muss mindestens 5 Minuten und höchstens 14 Tage entfernt sein.'),
                  key: const ValueKey('quads:event-start-fehler'),
                  style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(LiquidSpacing.page),
              child: FilledButton.icon(
                key: const ValueKey('quads:event-planen-fertig'),
                onPressed: valid
                    ? () => Navigator.of(context).pop<SquadEventPlan>((start: _start, isPublic: _public))
                    : null,
                icon: const Icon(Icons.event_available),
                label: Text(tr('Event planen')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
