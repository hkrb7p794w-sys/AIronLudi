import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/sport_style.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';

/// Auslassen, Verschieben und Rückgängig für die Einheiten eines Tages – nur für diese Woche
/// (Port von `PlanDayActions`).
class PlanDayActions extends ConsumerWidget {
  const PlanDayActions({super.key, required this.day, this.suggested});

  final CalendarDay day;

  /// Vom Tagesampel vorgeschlagener Zieltag (zuerst angeboten).
  final Weekday? suggested;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final reminders = ref.read(reminderServiceProvider);
    final weekday = Weekday.of(day);
    final schedule = settings.schedule(day);
    final note = settings.planAdjustments.note(weekday, inWeekOf: day);
    var options = PlanMoveAdvisor.options(weekday, schedule: schedule, profile: settings.profile, today: day);
    if (suggested case final target? when options.contains(target)) {
      options = [target, ...options.where((other) => other != target)];
    }
    final hasUnits = schedule.slots(weekday).isNotEmpty;
    final entries = <PopupMenuEntry<_DayAction>>[
      if (hasUnits && options.isNotEmpty) PopupMenuItem(value: _DayAction.move, child: Text(tr('Verschieben'))),
      if (hasUnits) PopupMenuItem(value: _DayAction.skip, child: Text(tr('Diese Woche auslassen'))),
      if (note != null) PopupMenuItem(value: _DayAction.undo, child: Text(tr('Rückgängig'))),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Builder(
          builder: (buttonContext) => PopupMenuButton<_DayAction>(
            tooltip: tr('Einheit ändern'),
            icon: const Icon(Icons.more_horiz),
            style: IconButton.styleFrom(minimumSize: const Size.square(44)),
            itemBuilder: (_) => entries,
            onSelected: (action) async {
              switch (action) {
                case _DayAction.move:
                  if (await _pickTarget(buttonContext, options) case final target?) reminders.move(day, to: target);
                case _DayAction.skip:
                  reminders.skip(day);
                case _DayAction.undo:
                  settings.planAdjustments = settings.planAdjustments..undo(weekday, inWeekOf: day);
              }
            },
          ),
        ),
      ),
    );
  }

  Future<Weekday?> _pickTarget(BuildContext context, List<Weekday> options) {
    final button = context.findRenderObject()! as RenderBox;
    final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final area = button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
    return showMenu<Weekday>(
      context: context,
      position: RelativeRect.fromRect(area, Offset.zero & overlay.size),
      items: [
        for (final target in options)
          PopupMenuItem(
            value: target,
            child: Text(target == suggested ? tr('{0} (empfohlen)', [target.long]) : target.long),
          ),
      ],
    );
  }
}

enum _DayAction { move, skip, undo }

/// Aus einer Mitteilung geöffnet: Einheit des Tages verschieben oder auslassen (Port von `AdjustDaySheet`).
class AdjustDaySheet extends ConsumerWidget {
  const AdjustDaySheet({super.key, required this.day});

  final CalendarDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final reminders = ref.read(reminderServiceProvider);
    final weekday = Weekday.of(day);
    final schedule = settings.schedule(day);
    final slots = schedule.slots(weekday);
    final options = PlanMoveAdvisor.options(
      weekday,
      schedule: schedule,
      profile: settings.profile,
      today: CalendarDay.today(),
      limit: 6,
    );
    String describe(List<SessionSlot> slots) =>
        slots.isEmpty ? tr('frei') : slots.map((slot) => slot.chipLabel).join(', ');
    final note = settings.planAdjustments.note(weekday, inWeekOf: day);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Einheit anpassen')),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Schließen')))],
      ),
      body: ListView(
        children: [
          if (slots.isEmpty)
            FormSection(
              children: [
                ListTile(
                  title: Text(
                    note == null ? tr('Für {0} ist nichts geplant.', [weekday.long]) : '${weekday.long}: $note.',
                  ),
                ),
              ],
            )
          else ...[
            FormSection(
              header: weekday.long,
              children: [
                for (final slot in slots) ListTile(leading: Icon(AppSymbols.of(slot.symbol)), title: Text(slot.title)),
              ],
            ),
            FormSection(
              header: tr('Verschieben auf'),
              footer: options.isEmpty
                  ? tr('Diese Woche ist kein späterer Tag mehr frei.')
                  : tr('Die besten Tage stehen oben: möglichst kein harter Tag direkt neben einem anderen.'),
              children: [
                for (final target in options)
                  ListTile(
                    title: Text(target.long),
                    trailing: Text(describe(schedule.slots(target))),
                    onTap: () {
                      reminders.move(day, to: target);
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
            FormSection(
              footer: tr('Der Wochenplan selbst bleibt unverändert; nächste Woche gilt er wieder.'),
              children: [
                ListTile(
                  title: Text(tr('Diese Woche auslassen'), style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: () {
                    reminders.skip(day);
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
