import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/symbols.dart';
import '../../ui/tokens.dart';
import 'settings_sections.dart';

/// Ich › Wettkämpfe: weitere Wettkämpfe neben dem Hauptwettkampf (Wunsch vom 21.12.2026). Sie zählen im
/// Ausdauerplan, im KI-Chat, in den Auswertungen der KI und im Export für Claude.
class RacesScreen extends ConsumerWidget {
  const RacesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final today = CalendarDay.today();
    final races = Races.sorted(settings.profile.races);
    final upcoming = [
      for (final race in races)
        if (race.day >= today) race,
    ];
    final past = [
      for (final race in races.reversed)
        if (race.day < today) race,
    ];
    void edit(RaceEntry? race) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => RaceEditScreen(race: race)));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Wettkämpfe'),
        actions: [
          IconButton(tooltip: 'Wettkampf hinzufügen', icon: const Icon(Icons.add), onPressed: () => edit(null)),
        ],
      ),
      body: ListView(
        children: [
          // Hauptrennen zuerst (Rückmeldung vom 21.12.2026: Almere und Marathon fehlten in der Liste).
          if (EnduranceGoals.fixed(settings.profile, settings.season) case final fixed when fixed.isNotEmpty)
            FormSection(
              header: 'Hauptrennen',
              footer: settings.profile.mode == ProfileMode.season
                  ? 'Aus dem Saisonplan – ändern unter Ich › Training und Fitness › Saison & Rennen (antippen). Hier '
                        'nicht noch einmal eintragen.'
                  : 'Dein Hauptwettkampf bleibt, wie er ist – ändern unter Ich › Profil. Hier nicht noch einmal eintragen.',
              children: [
                for (final goal in fixed)
                  ListTile(
                    leading: Icon(AppSymbols.of('flag.checkered')),
                    title: Text(goal.name),
                    subtitle: Text([GermanFormat.date(goal.day), ?goal.event?.label, goal.source].join(' · ')),
                    trailing: goal.day < today
                        ? null
                        : Text('${today.daysUntil(goal.day)} Tage', style: AppText.footnote(context)),
                    onTap: settings.profile.mode == ProfileMode.season
                        ? () =>
                              Navigator.of(context)
                                  .push(MaterialPageRoute<void>(builder: (_) => const SeasonSettingsScreen()))
                        : null,
                  ),
              ],
            ),
          if (races.isEmpty)
            FormSection(
              footer:
                  'Trag Läufe, Radrennen oder Triathlons ein, die du dir vorgenommen hast – Plan, KI und Export für '
                  'Claude berücksichtigen sie.',
              children: [
                ListTile(
                  leading: const Icon(Icons.flag_outlined),
                  title: const Text('Noch keine weiteren Wettkämpfe'),
                  trailing: TextButton(onPressed: () => edit(null), child: const Text('Hinzufügen')),
                ),
              ],
            )
          else ...[
            if (upcoming.isNotEmpty)
              FormSection(
                header: 'Kommende',
                footer:
                    'A = Saisonhöhepunkt mit Taper, B = wichtig mit kurzer Entlastung, C = aus dem Training heraus. Der '
                    'Ausdauerplan bietet sie als Ziel an; KI und Export für Claude berücksichtigen alle.',
                children: [for (final race in upcoming) _RaceTile(race: race, onTap: () => edit(race))],
              ),
            if (past.isNotEmpty)
              FormSection(
                header: 'Vergangene',
                children: [for (final race in past) _RaceTile(race: race, onTap: () => edit(race))],
              ),
          ],
        ],
      ),
    );
  }
}

class _RaceTile extends StatelessWidget {
  const _RaceTile({required this.race, required this.onTap});

  final RaceEntry race;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: CircleAvatar(
      radius: 16,
      child: Text(race.priority.short, style: AppText.footnote(context).copyWith(fontWeight: FontWeight.w700)),
    ),
    title: Text(race.name),
    subtitle: Text(
      [
        GermanFormat.date(race.day),
        race.event.label,
        if (race.targetMinutes case final minutes?) 'Ziel ${RaceEntry.targetText(minutes)}',
      ].join(' · '),
    ),
    trailing: const DisclosureChevron(),
    onTap: onTap,
  );
}

/// Einen Wettkampf anlegen oder bearbeiten.
class RaceEditScreen extends ConsumerStatefulWidget {
  const RaceEditScreen({super.key, this.race});

  final RaceEntry? race;

  @override
  ConsumerState<RaceEditScreen> createState() => _RaceEditScreenState();
}

class _RaceEditScreenState extends ConsumerState<RaceEditScreen> {
  late final _name = TextEditingController(text: widget.race?.name ?? '');
  late final _target = TextEditingController(
    text: widget.race?.targetMinutes == null ? '' : RaceEntry.targetText(widget.race!.targetMinutes!),
  );
  late final _note = TextEditingController(text: widget.race?.note ?? '');
  late CalendarDay _day = widget.race?.day ?? CalendarDay.today().adding(56);
  late EnduranceEvent _event = widget.race?.event ?? EnduranceEvent.run10k;

  /// Art selbst gewählt: dann nicht mehr aus dem Namen ableiten.
  late bool _eventChosen = widget.race != null;
  late RacePriority _priority = widget.race?.priority ?? RacePriority.b;

  @override
  void initState() {
    super.initState();
    _name.addListener(
      () => setState(() {
        // Art aus dem Namen vorschlagen („Challenge Almere“ → Triathlon Mitteldistanz), bis sie selbst gewählt ist.
        if (!_eventChosen) _event = Races.eventFrom(_name.text) ?? _event;
      }),
    );
    _target.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _targetMinutes =>
      Races.minutesFrom(_target.text.contains(RegExp('[a-z]')) ? _target.text : '${_target.text} h');

  bool get _targetValid {
    if (_target.text.trim().isEmpty) return true;
    final minutes = _targetMinutes;
    return minutes != null && minutes > 0 && minutes <= RaceEntry.maxTargetMinutes;
  }

  /// Schon hinterlegtes Rennen mit gleichem Namen oder Tag (Saisonplan, Hauptwettkampf).
  KnownGoal? get _duplicate {
    final settings = ref.read(coachSettingsProvider);
    return EnduranceGoals.duplicateOf(_name.text, _day, settings.profile, settings.season);
  }

  bool get _valid => _name.text.trim().isNotEmpty && _targetValid;

  void _save() {
    final settings = ref.read(coachSettingsProvider);
    final race = RaceEntry(
      id: widget.race?.id ?? Races.newId(DateTime.now()),
      name: _name.text.trim(),
      day: _day,
      event: _event,
      priority: _priority,
      targetMinutes: _target.text.trim().isEmpty ? null : _targetMinutes,
      note: _note.text.trim(),
    );
    settings.profile = settings.profile.copy()..races = Races.merge(settings.profile.races, [race]);
    Navigator.of(context).pop();
  }

  void _delete() {
    final settings = ref.read(coachSettingsProvider);
    settings.profile = settings.profile.copy()
      ..races = [
        for (final race in settings.profile.races)
          if (race.id != widget.race?.id) race,
      ];
    Navigator.of(context).pop();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_day.year, _day.month, _day.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (picked != null) setState(() => _day = CalendarDay.fromDate(picked));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.race == null ? 'Neuer Wettkampf' : 'Wettkampf'),
        actions: [TextButton(onPressed: _valid ? _save : null, child: const Text('Sichern'))],
      ),
      body: ListView(
        children: [
          FormSection(
            footer: _duplicate == null
                ? 'Triathlon, Rad- und Schwimmwettkämpfe unter „Art“.'
                : '„${_duplicate!.name}“ am ${GermanFormat.date(_duplicate!.day)} ist schon hinterlegt '
                      '(${_duplicate!.source}) – zählt bereits für Plan und KI, hier also nicht nötig.',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Name', hintText: 'z. B. Challenge Roth'),
                ),
              ),
              ListTile(title: const Text('Datum'), trailing: Text(GermanFormat.date(_day)), onTap: _pickDay),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: DropdownButtonFormField<EnduranceEvent>(
                  initialValue: _event,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Art'),
                  items: [
                    for (final event in EnduranceEvent.values)
                      DropdownMenuItem(
                        value: event,
                        child: Text(event.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (event) => setState(() {
                    _event = event ?? _event;
                    _eventChosen = true;
                  }),
                ),
              ),
            ],
          ),
          FormSection(
            header: 'Priorität',
            footer: _priority.label,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<RacePriority>(
                  segments: [
                    for (final priority in RacePriority.values)
                      ButtonSegment(value: priority, label: Text(priority.short), tooltip: priority.label),
                  ],
                  selected: {_priority},
                  onSelectionChanged: (selection) => setState(() => _priority = selection.single),
                ),
              ),
            ],
          ),
          FormSection(
            header: 'Ziel (optional)',
            footer: _targetValid
                ? 'Zielzeit als h:mm, z. B. 1:45 oder 11:30.'
                : 'Bitte als h:mm angeben, höchstens 20 h.',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  controller: _target,
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(labelText: 'Zielzeit', hintText: 'h:mm'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  controller: _note,
                  decoration: const InputDecoration(labelText: 'Notiz', hintText: 'z. B. Strecke hügelig'),
                ),
              ),
            ],
          ),
          if (widget.race != null)
            FormSection(
              children: [
                ListTile(
                  title: Text('Wettkampf löschen', style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: _delete,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
