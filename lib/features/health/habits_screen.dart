import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/coach_settings.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Gewohnheiten je Tag festhalten und ihren Zusammenhang mit der Nacht danach ansehen.
class HabitsScreen extends ConsumerStatefulWidget {
  const HabitsScreen({super.key});

  @override
  ConsumerState<HabitsScreen> createState() => _HabitsScreenState();
}

class _HabitsScreenState extends ConsumerState<HabitsScreen> {
  /// So weit zurück lassen sich Tage nachtragen.
  static const _maxBack = 13;

  final _today = CalendarDay.today();
  late CalendarDay _day = _today.adding(-1);
  List<DailyMetrics>? _metrics;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final metrics = await ref
          .read(metricsRepositoryProvider)
          .range(from: _today.adding(-HabitEffects.windowDays), to: _today);
      if (mounted) {
        setState(() {
          _metrics = metrics;
          _failed = false;
        });
      }
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  String get _dayLabel => switch (_day.daysUntil(_today)) {
    0 => tr('Heute'),
    1 => tr('Gestern'),
    _ => GermanFormat.date(_day),
  };

  void _choose() =>
      unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HabitChoiceScreen())));

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final log = settings.habits;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Gewohnheiten'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (log.habits.isEmpty)
            FormSection(
              footer: tr('Deine Antworten bleiben auf diesem Gerät und in deiner Sicherung.'),
              children: [
                ListTile(
                  title: Text(tr('Was tut deiner Erholung gut?')),
                  subtitle: Text(
                    tr(
                      'Wähle ein paar Gewohnheiten und beantworte sie täglich. Nach etwa zwei Wochen siehst du, wie '
                      'deine Nächte danach aussehen.',
                    ),
                  ),
                ),
                ListTile(
                  key: const ValueKey('gewohnheiten:waehlen'),
                  leading: const Icon(Icons.add),
                  title: Text(tr('Gewohnheiten auswählen')),
                  onTap: _choose,
                ),
              ],
            )
          else ...[
            _DaySection(
              label: _dayLabel,
              log: log,
              day: _day,
              onPrevious: _day.daysUntil(_today) < _maxBack ? () => setState(() => _day = _day.adding(-1)) : null,
              onNext: _day < _today ? () => setState(() => _day = _day.adding(1)) : null,
              onChanged: (changed) => settings.habits = changed,
            ),
            if (_failed)
              FormSection(
                header: tr('Nach diesen Tagen'),
                children: [
                  ListTile(
                    title: Text(tr('Deine Werte konnten nicht geladen werden')),
                    subtitle: Text(tr('Erneut versuchen')),
                    onTap: _load,
                  ),
                ],
              )
            else if (_metrics case final metrics?)
              for (final effect in HabitEffects.of(log, metrics, today: _today)) _EffectSection(effect: effect),
            FormSection(
              footer: tr(
                'Verglichen werden die Nächte nach Tagen mit und ohne die Gewohnheit im letzten halben Jahr. Das '
                'zeigt einen Zusammenhang, keinen Beweis: Oft spielt noch etwas anderes mit.',
              ),
              children: [
                ListTile(
                  key: const ValueKey('gewohnheiten:waehlen'),
                  leading: const Icon(Icons.checklist),
                  title: Text(tr('Gewohnheiten auswählen')),
                  trailing: const DisclosureChevron(),
                  onTap: _choose,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DaySection extends StatelessWidget {
  const _DaySection({
    required this.label,
    required this.log,
    required this.day,
    required this.onPrevious,
    required this.onNext,
    required this.onChanged,
  });

  final String label;
  final HabitLog log;
  final CalendarDay day;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final ValueChanged<HabitLog> onChanged;

  @override
  Widget build(BuildContext context) => FormSection(
    children: [
      Row(
        children: [
          IconButton(tooltip: tr('Tag davor'), icon: const Icon(Icons.chevron_left), onPressed: onPrevious),
          Expanded(
            child: Text(label, textAlign: TextAlign.center, style: AppText.headline(context)),
          ),
          IconButton(tooltip: tr('Tag danach'), icon: const Icon(Icons.chevron_right), onPressed: onNext),
        ],
      ),
      for (final habit in log.habits)
        Padding(
          key: ValueKey('gewohnheit:${habit.id}'),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          // Bei großer Schrift rutschen die Knöpfe unter den Namen.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(habit.name),
              Semantics(
                label: habit.name,
                child: SegmentedButton<bool>(
                  emptySelectionAllowed: true,
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, label: SegmentLabel(tr('Nein'))),
                    ButtonSegment(value: true, label: SegmentLabel(tr('Ja'))),
                  ],
                  selected: {?log.answer(habit.id, day)},
                  onSelectionChanged: (chosen) => onChanged(log.answering(habit.id, day, chosen.firstOrNull)),
                ),
              ),
            ],
          ),
        ),
      if (log.open(day).length > 1)
        ListTile(
          key: const ValueKey('gewohnheiten:rest'),
          title: Text(log.open(day).length == log.habits.length ? tr('Alle mit Nein') : tr('Rest mit Nein')),
          textColor: Theme.of(context).colorScheme.primary,
          onTap: () => onChanged(log.restNo(day)),
        ),
    ],
  );
}

class _EffectSection extends StatelessWidget {
  const _EffectSection({required this.effect});

  final HabitEffect effect;

  static String _value(HabitMeasure measure, double value) =>
      [GermanFormat.decimal(value.roundToDouble()), if (measure.unit.isNotEmpty) measure.unit].join(' ');

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = tr('{0} Tage mit, {1} ohne', [effect.yesDays, effect.noDays]);
    if (effect.differences.isEmpty) {
      final missing = [
        if (effect.missingYes > 0) tr('{0} mit', [effect.missingYes]),
        if (effect.missingNo > 0) tr('{0} ohne', [effect.missingNo]),
      ].join(tr(' und '));
      return FormSection(
        header: effect.habit.name,
        children: [
          ListTile(
            title: Text(tr('Noch zu wenige Tage')),
            subtitle: Text(
              missing.isEmpty
                  ? tr('{0}. Es fehlen Werte deiner Nächte.', [days])
                  : tr('{0}. Es fehlen noch {1}.', [days, missing]),
            ),
          ),
        ],
      );
    }
    return FormSection(
      header: effect.habit.name,
      footer: days,
      children: [
        for (final item in effect.differences)
          ListTile(
            title: Text(item.measure.label),
            subtitle: Text(
              tr('mit {0}, ohne {1}', [_value(item.measure, item.withHabit), _value(item.measure, item.without)]),
            ),
            trailing: item.isClear
                ? Text(
                    '${item.withHabit > item.without ? '+' : '−'}'
                    '${_value(item.measure, (item.withHabit - item.without).abs())}',
                    style: AppText.headline(context).copyWith(
                      color: (item.withHabit > item.without) == item.measure.higherIsBetter
                          ? colors.good
                          : colors.alert,
                    ),
                  )
                : Text(tr('kein klarer\nUnterschied'), textAlign: TextAlign.end, style: AppText.caption(context)),
          ),
      ],
    );
  }
}

/// Gewohnheiten aus Vorschlägen und eigenen wählen.
class HabitChoiceScreen extends ConsumerWidget {
  const HabitChoiceScreen({super.key});

  Future<void> _addOwn(BuildContext context, CoachSettings settings) async {
    final name = await showDialog<String>(context: context, builder: (_) => const _OwnHabitDialog());
    if (name == null || name.isEmpty) return;
    settings.habits = settings.habits.choosing(Habit(id: newUuid(), name: name), chosen: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final log = settings.habits;
    final chosen = {for (final habit in log.habits) habit.id};
    final own = [
      for (final habit in log.habits)
        if (!Habit.suggestions.any((item) => item.id == habit.id)) habit,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Gewohnheiten auswählen'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr('Drei bis fünf genügen, dann bleibt das Beantworten kurz.'),
            children: [
              for (final habit in Habit.suggestions)
                SwitchListTile.adaptive(
                  title: Text(habit.name),
                  value: chosen.contains(habit.id),
                  onChanged: (on) => settings.habits = settings.habits.choosing(habit, chosen: on),
                ),
            ],
          ),
          FormSection(
            header: tr('Eigene'),
            children: [
              for (final habit in own)
                ListTile(
                  title: Text(habit.name),
                  trailing: IconButton(
                    tooltip: tr('{0} entfernen', [habit.name]),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      final yes = await showDialog<bool>(
                        context: context,
                        builder: (dialog) => AlertDialog(
                          title: Text(tr('„{0}“ entfernen?', [habit.name])),
                          content: Text(tr('Deine Antworten dazu sind danach nicht mehr zu sehen.')),
                          actions: [
                            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
                            TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(tr('Entfernen'))),
                          ],
                        ),
                      );
                      if (yes ?? false) settings.habits = settings.habits.choosing(habit, chosen: false);
                    },
                  ),
                ),
              ListTile(
                key: const ValueKey('gewohnheiten:eigene'),
                leading: const Icon(Icons.add),
                title: Text(tr('Eigene hinzufügen')),
                onTap: () => unawaited(_addOwn(context, settings)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OwnHabitDialog extends StatefulWidget {
  const _OwnHabitDialog();

  @override
  State<_OwnHabitDialog> createState() => _OwnHabitDialogState();
}

class _OwnHabitDialogState extends State<_OwnHabitDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Eigene Gewohnheit')),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: tr('Name'), hintText: tr('z. B. Sauna')),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
      TextButton(onPressed: _done, child: Text(tr('Hinzufügen'))),
    ],
  );
}

/// Zeile auf „Heute“, solange die Gewohnheiten von gestern noch offen sind.
class HabitsTodaySection extends ConsumerWidget {
  const HabitsTodaySection({super.key, required this.today});

  final CalendarDay today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(coachSettingsProvider).habits.open(today.adding(-1)).length;
    if (open == 0) return const SizedBox.shrink();
    return FormSection(
      children: [
        ListTile(
          key: const ValueKey('heute:gewohnheiten'),
          leading: const Icon(Icons.checklist),
          title: Text(tr('Gewohnheiten von gestern')),
          subtitle: Text(open == 1 ? tr('1 Frage offen') : tr('{0} Fragen offen', [open])),
          trailing: const DisclosureChevron(),
          onTap: () =>
              unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HabitsScreen()))),
        ),
      ],
    );
  }
}
