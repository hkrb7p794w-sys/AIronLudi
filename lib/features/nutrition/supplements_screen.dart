import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/day_change.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../settings/notification_settings_screen.dart';

/// Eigene Supplemente je Tag abhaken. Die App empfiehlt keine Präparate und keine Mengen.
class SupplementsScreen extends ConsumerStatefulWidget {
  const SupplementsScreen({super.key});

  @override
  ConsumerState<SupplementsScreen> createState() => _SupplementsScreenState();
}

class _SupplementsScreenState extends ConsumerState<SupplementsScreen> {
  /// So weit zurück lassen sich Tage nachtragen.
  static const _maxBack = 13;

  CalendarDay? _pastDay;

  String _dayLabel(CalendarDay day, CalendarDay today) => switch (day.daysUntil(today)) {
    0 => tr('Heute'),
    1 => tr('Gestern'),
    _ => GermanFormat.date(day),
  };

  Future<void> _edit([Supplement? item]) async {
    final result = await showDialog<_SupplementEdit>(
      context: context,
      builder: (_) => _SupplementDialog(item: item),
    );
    if (result == null || !mounted) return;
    final settings = ref.read(coachSettingsProvider);
    settings.supplements = switch (result) {
      (remove: true, name: _, dose: _) => settings.supplements.removing(item!.id),
      (remove: false, :final name, :final dose) => settings.supplements.saving(
        item == null ? Supplement(id: newUuid(), name: name, dose: dose) : item.withDose(dose),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final log = settings.supplements;
    final today = ref.watch(currentDayProvider);
    final day = _pastDay ?? today;
    void show(CalendarDay shown) => setState(() => _pastDay = shown < today ? shown : null);
    final suggestions = [
      for (final item in Supplement.suggestions)
        if (!log.items.any((other) => other.id == item.id)) item,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Supplemente'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (log.items.isEmpty)
            FormSection(
              children: [
                ListTile(
                  title: Text(tr('Nichts mehr vergessen')),
                  subtitle: Text(tr('Trag ein, was du regelmäßig nimmst, und hake es auf „Heute“ mit einem Tipp ab.')),
                ),
              ],
            )
          else
            FormSection(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: tr('Tag davor'),
                      icon: const Icon(Icons.chevron_left),
                      onPressed: day.daysUntil(today) < _maxBack ? () => show(day.adding(-1)) : null,
                    ),
                    Expanded(
                      child: Text(_dayLabel(day, today), textAlign: TextAlign.center, style: AppText.headline(context)),
                    ),
                    IconButton(
                      tooltip: tr('Tag danach'),
                      icon: const Icon(Icons.chevron_right),
                      onPressed: day < today ? () => show(day.adding(1)) : null,
                    ),
                  ],
                ),
                for (final item in log.items)
                  Row(
                    key: ValueKey('supplement:${item.id}'),
                    children: [
                      Expanded(
                        child: _SupplementTile(
                          name: item.name,
                          detail: [
                            if (item.dose.isNotEmpty) item.dose,
                            tr('{0} von 7 Tagen', [log.count(item.id, until: day)]),
                          ].join(' · '),
                          taken: log.isTaken(item.id, day),
                          onChanged: (taken) =>
                              settings.supplements = settings.supplements.marking(item.id, day, taken: taken),
                        ),
                      ),
                      IconButton(
                        tooltip: tr('{0} bearbeiten', [item.name]),
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => unawaited(_edit(item)),
                      ),
                    ],
                  ),
              ],
            ),
          FormSection(
            header: tr('Hinzufügen'),
            footer: tr(
              'Die App empfiehlt keine Präparate und keine Mengen. Frag im Zweifel ärztlich nach, vor allem mit '
              'Medikamenten, in der Schwangerschaft oder bei Vorerkrankungen.',
            ),
            children: [
              if (suggestions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final item in suggestions)
                        ActionChip(
                          label: Text(item.name),
                          onPressed: () => settings.supplements = settings.supplements.saving(item),
                        ),
                    ],
                  ),
                ),
              ListTile(
                key: const ValueKey('supplemente:eigenes'),
                leading: const Icon(Icons.add),
                title: Text(tr('Eigenes hinzufügen')),
                onTap: () => unawaited(_edit()),
              ),
            ],
          ),
          if (log.items.isNotEmpty)
            FormSection(
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text(tr('Erinnerung')),
                  subtitle: Text(
                    settings.reminders.supplements
                        ? tr('Täglich um {0}', [
                            GermanFormat.clock(
                              settings.reminders.supplementsHour,
                              settings.reminders.supplementsMinute,
                              padded: true,
                            ),
                          ])
                        : tr('Aus'),
                  ),
                  trailing: const DisclosureChevron(),
                  onTap: () => unawaited(
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const NotificationSettingsScreen())),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

typedef _SupplementEdit = ({bool remove, String name, String dose});

class _SupplementDialog extends StatefulWidget {
  const _SupplementDialog({this.item});

  final Supplement? item;

  @override
  State<_SupplementDialog> createState() => _SupplementDialogState();
}

class _SupplementDialogState extends State<_SupplementDialog> {
  final _name = TextEditingController();
  late final _dose = TextEditingController(text: widget.item?.dose);

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _dose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final valid = item != null || _name.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(item?.name ?? tr('Eigenes Supplement')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (item == null)
              TextField(
                key: const ValueKey('supplement:name'),
                controller: _name,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Name')),
              ),
            TextField(
              key: const ValueKey('supplement:menge'),
              controller: _dose,
              autofocus: item != null,
              maxLength: 30,
              decoration: InputDecoration(labelText: tr('Menge (optional)'), hintText: tr('z. B. 1 Kapsel')),
            ),
          ],
        ),
      ),
      actions: [
        if (item != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.of(context).alertText),
            onPressed: () => Navigator.of(context).pop((remove: true, name: '', dose: '')),
            child: Text(tr('Entfernen')),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
        TextButton(
          onPressed: valid
              ? () => Navigator.of(context).pop((remove: false, name: _name.text.trim(), dose: _dose.text.trim()))
              : null,
          child: Text(tr('Sichern')),
        ),
      ],
    );
  }
}

/// Offene Supplemente auf „Heute“: ein Tipp hakt ab; ist alles genommen, verschwindet der Bereich.
class SupplementsTodaySection extends ConsumerWidget {
  const SupplementsTodaySection({super.key, required this.today});

  final CalendarDay today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final open = settings.supplements.open(today);
    if (open.isEmpty) return const SizedBox.shrink();
    return FormSection(
      header: tr('Supplemente'),
      children: [
        for (final item in open)
          _SupplementTile(
            key: ValueKey('heute:supplement:${item.id}'),
            name: item.name,
            detail: item.dose,
            taken: false,
            onChanged: (taken) => settings.supplements = settings.supplements.marking(item.id, today, taken: taken),
          ),
      ],
    );
  }
}

class _SupplementTile extends StatelessWidget implements LeadingFormRow {
  const _SupplementTile({
    super.key,
    required this.name,
    required this.detail,
    required this.taken,
    required this.onChanged,
  });

  final String name;
  final String detail;
  final bool taken;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      value: taken ? tr('abgehakt') : tr('nicht abgehakt'),
      child: ListTile(
        leading: Icon(
          taken ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 28,
          color: taken ? AppColors.of(context).good : AppColors.muted(context),
        ),
        title: Text(name),
        subtitle: detail.isEmpty ? null : Text(detail),
        onTap: () => onChanged(!taken),
      ),
    ),
  );
}
