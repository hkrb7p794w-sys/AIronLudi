part of 'nutrition_screen.dart';

/// Wochenstreifen: Tag antippen zum Ansehen und Nachtragen.
class _DayStrip extends StatefulWidget {
  const _DayStrip({required this.selected, required this.today, required this.logged, required this.onSelect});

  final CalendarDay selected;
  final CalendarDay today;

  /// Tage mit Einträgen (Punkt unter dem Datum).
  final Set<CalendarDay> logged;
  final ValueChanged<CalendarDay> onSelect;

  @override
  State<_DayStrip> createState() => _DayStripState();
}

class _DayStripState extends State<_DayStrip> {
  int _weekOffset = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final today = widget.today;
    final monday = today.adding(-today.weekdayIndex + _weekOffset * 7);
    // Wochenwechsel in eigener Zeile: So bleibt jeder Tag auch auf schmalen iPhones mindestens 44 pt breit (vorher
    // teilten sich die Pfeile die Zeile mit den sieben Tagen, je Tag knapp 40 pt).
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: tr('Vorige Woche'),
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => _weekOffset -= 1),
              ),
              Expanded(
                child: Text(
                  _weekOffset == 0 ? tr('Diese Woche') : FeedWeek(monday: monday, entries: const []).title,
                  textAlign: TextAlign.center,
                  style: AppText.footnote(context).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (_weekOffset != 0 || widget.selected != today)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: () {
                    setState(() => _weekOffset = 0);
                    widget.onSelect(today);
                  },
                  child: Text(tr('Heute')),
                ),
              IconButton(
                tooltip: tr('Nächste Woche'),
                icon: const Icon(Icons.chevron_right),
                onPressed: _weekOffset >= 0 ? null : () => setState(() => _weekOffset += 1),
              ),
            ],
          ),
          Row(
            children: [
              for (var offset = 0; offset < 7; offset++)
                Expanded(
                  child: () {
                    final day = monday.adding(offset);
                    final future = today < day;
                    return Semantics(
                      label:
                          '${dateFormat('EEEE, d. MMMM').format(day.referenceDate)}'
                          '${widget.logged.contains(day) ? tr(', mit Einträgen') : ''}',
                      selected: day == widget.selected,
                      button: true,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: future ? null : () => widget.onSelect(day),
                        child: Container(
                          // Mindesthöhe statt fester Höhe: wächst mit großer Schrift mit.
                          constraints: const BoxConstraints(minHeight: 48),
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: day == widget.selected ? scheme.primary.withValues(alpha: 0.2) : null,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _WeekdayLabel(Weekday.of(day)),
                              Text(
                                '${day.day}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: future ? scheme.onSurfaceVariant.withValues(alpha: 0.5) : null,
                                ),
                              ),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: widget.logged.contains(day) ? scheme.primary : Colors.transparent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }(),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WeekdayLabel extends StatelessWidget {
  const _WeekdayLabel(this.weekday);

  final Weekday weekday;

  @override
  Widget build(BuildContext context) {
    final style = AppText.caption(context);
    final allNames = Weekday.values.map((day) => day.short).join(' ');
    return LayoutBuilder(
      builder: (context, constraints) => Text(
        weekday.short,
        style: style,
        textScaler: WholeWordsText.scalerFor(context, allNames, style, constraints.maxWidth),
      ),
    );
  }
}

/// Auf einen Blick: übrige kcal im Ring, Protein/KH/Fett als „noch … g“.
class _BudgetSection extends StatelessWidget {
  const _BudgetSection({
    required this.targets,
    required this.dayLabel,
    required this.totals,
    required this.intake,
    required this.adjustment,
    required this.onAdjust,
    required this.onOpen,
  });

  final NutritionTargets targets;

  /// Art des Tages; `null` ohne Abo, dann zählt Training nicht mit.
  final String? dayLabel;
  final NutrientValues totals;
  final FoodIntake intake;

  /// Anpassung für den angezeigten Tag (Refeed, Ruhetag, eigene kcal).
  final DayAdjustment? adjustment;
  final ValueChanged<DayAdjustment?> onAdjust;

  /// Öffnet einen Bildschirm und rechnet danach die Tagesziele neu.
  final void Function(Widget Function(BuildContext context) builder) onOpen;

  /// Richtung des Tages in einem Satz: Das Tagesziel liegt immer auf der Seite des Ziels.
  String get _balanceText {
    final balance = targets.balanceKilocalories;
    final need = tr('{0} kcal', [formatKilocalories(targets.adjustedMaintenanceKilocalories)]);
    if (balance.abs() < 25) return tr('Heute wie dein Bedarf');
    return tr('Heute {0} kcal {1} deinem Bedarf ({2})', [
      formatKilocalories(balance.abs()),
      balance > 0 ? tr('über') : tr('unter'),
      need,
    ]);
  }

  String get _adjustmentText => switch (adjustment) {
    null => tr('Normal'),
    DayAdjustment(kind: DayAdjustmentKind.custom, :final kilocalories) => tr('{0}{1} kcal', [
      kilocalories >= 0 ? '+' : '−',
      GermanFormat.grouped(kilocalories.abs()),
    ]),
    final value => value.kind.label,
  };

  /// Ernährungsziel, Anpassung für diesen Tag und Makroziele.
  Future<void> _showGoals(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.flag_outlined),
            title: Text(tr('Ernährungsziel')),
            subtitle: Text(_balanceText),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(targets.goal.shortLabel, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const DisclosureChevron(),
              ],
            ),
            onTap: () {
              Navigator.of(sheet).pop();
              onOpen((_) => const NutritionGoalScreen());
            },
          ),
          ListTile(
            leading: const Icon(Icons.tune),
            title: Text(tr('Tagesziel anpassen')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_adjustmentText, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const DisclosureChevron(),
              ],
            ),
            onTap: () async {
              Navigator.of(sheet).pop();
              final result = await showModalBottomSheet<(DayAdjustment?,)>(
                context: context,
                showDragHandle: true,
                builder: (_) => DayAdjustmentSheet(initial: adjustment),
              );
              if (result != null) onAdjust(result.$1);
            },
          ),
          // Makroziele dauerhaft in Gramm oder Prozent, auch getrennt für Ruhetage.
          ListTile(
            leading: const Icon(Icons.pie_chart_outline),
            title: Text(tr('Makroziele')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  targets.customMacros ? tr('Eigene') : tr('Automatisch'),
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const DisclosureChevron(),
              ],
            ),
            onTap: () {
              Navigator.of(sheet).pop();
              onOpen((_) => const NutritionSettingsScreen());
            },
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final kcal = NutritionBudget.line(Nutrient.kcal, targets: targets.values, totals: totals, intake: intake);
    return FormSection(
      header: dayLabel == null ? tr('Tagesziel') : '$dayLabel · ${tr(targets.source.rawValue)}',
      footer: targets.customMacros
          ? [tr('Eigene Makroziele (Ich › Ernährung).'), ...targets.macroNotes].join(' ')
          : null,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              if (kcal != null) _CalorieRing(line: kcal),
              const SizedBox(width: 20),
              Expanded(
                // Balken über die volle Restbreite, Beschriftung links bündig.
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final nutrient in NutritionBudget.main)
                      if (NutritionBudget.line(nutrient, targets: targets.values, totals: totals, intake: intake)
                          case final line?)
                        _MacroBar(line: line),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Eine Zeile für alle Ziele: So steht das Tagebuch gleich darunter, ohne zu scrollen.
        ListTile(
          leading: const Icon(Icons.flag_outlined),
          title: Text(tr('Ziel {0} kcal', [GermanFormat.grouped(targets.values[Nutrient.kcal] ?? 0)])),
          subtitle: Text(_balanceText),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                adjustment == null ? targets.goal.shortLabel : _adjustmentText,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const DisclosureChevron(),
            ],
          ),
          onTap: () => _showGoals(context),
        ),
        if (dayLabel == null)
          PlusNotice(
            feature: PlusFeature.trainingTargets,
            title: tr('Ziel ans Training anpassen'),
            detail: tr('Training zählt hier noch nicht mit'),
          ),
      ],
    );
  }
}

/// Tagesziel für einen Tag anpassen: normal, Refeed, Ruhetag oder eigene ±kcal. Schutzgrenzen gelten weiter.
class DayAdjustmentSheet extends StatefulWidget {
  const DayAdjustmentSheet({super.key, required this.initial});

  final DayAdjustment? initial;

  @override
  State<DayAdjustmentSheet> createState() => _DayAdjustmentSheetState();
}

class _DayAdjustmentSheetState extends State<DayAdjustmentSheet> {
  late DayAdjustmentKind? _kind = widget.initial?.kind;
  late double _kcal = widget.initial?.kind == DayAdjustmentKind.custom ? widget.initial!.kilocalories : 200;

  static String _detail(DayAdjustmentKind? kind) => switch (kind) {
    null => tr('Ziele nach Training, Plan und deinem Ziel.'),
    DayAdjustmentKind.refeed => tr('Heute ohne Defizit, das Plus als Kohlenhydrate – z. B. vor einem langen Training.'),
    DayAdjustmentKind.rest => tr('Wie ein Tag ohne Training, auch wenn eine Einheit geplant ist.'),
    DayAdjustmentKind.custom => tr(
      'Eigene Änderung um bis zu ±500 kcal. Das Tagesziel bleibt auf der Seite deines Ziels – beim Zunehmen nicht '
      'unter dem Bedarf, beim Abnehmen nicht darüber.',
    ),
  };

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final kind in <DayAdjustmentKind?>[null, ...DayAdjustmentKind.values])
            ListTile(
              leading: Icon(
                _kind == kind ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                color: _kind == kind ? Theme.of(context).colorScheme.primary : null,
              ),
              title: Text(kind?.label ?? tr('Normal')),
              subtitle: Text(_detail(kind)),
              onTap: () => setState(() => _kind = kind),
            ),
          if (_kind == DayAdjustmentKind.custom)
            ListTile(
              title: Text(tr('{0}{1} kcal', [_kcal >= 0 ? '+' : '−', GermanFormat.grouped(_kcal.abs())])),
              subtitle: Slider(
                value: _kcal,
                min: -DayAdjustment.maxKilocalories,
                max: DayAdjustment.maxKilocalories,
                divisions: 20,
                onChanged: (value) => setState(() => _kcal = value),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              tr(
                'Gilt nur für diesen Tag. Höchstens ein Viertel Defizit und die Mindest-Energieverfügbarkeit bleiben '
                'immer bestehen.',
              ),
              style: AppText.caption(context),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop((
                switch (_kind) {
                  null => null,
                  DayAdjustmentKind.custom => DayAdjustment(kind: DayAdjustmentKind.custom, kilocalories: _kcal),
                  final kind => DayAdjustment(kind: kind),
                },
              )),
              child: Text(tr('Übernehmen')),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CalorieRing extends StatelessWidget {
  const _CalorieRing({required this.line});

  final BudgetLine line;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final amount = line.remaining.abs().round();
    return Semantics(
      label: tr('{0} Kilokalorien {1}', [amount, line.remaining >= 0 ? tr('übrig') : tr('über dem Ziel')]),
      excludeSemantics: true,
      child: SizedBox(
        width: 112,
        height: 112,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: line.progress,
                strokeWidth: 12,
                strokeCap: StrokeCap.round,
                backgroundColor: scheme.surfaceContainerHighest,
                color: line.isOver ? AppColors.of(context).alert : scheme.primary,
              ),
            ),
            SizedBox(
              width: 82,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CompactText(
                    GermanFormat.grouped(amount.toDouble()),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  CompactText(
                    line.remaining >= 0 ? tr('kcal übrig') : tr('kcal drüber'),
                    style: AppText.caption(context).copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MacroBar extends StatelessWidget {
  const _MacroBar({required this.line});

  final BudgetLine line;

  @override
  Widget build(BuildContext context) {
    final alert = AppColors.of(context).alert;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Name links, Rest rechts auf einer Grundlinie; bei wenig Breite (kleines Gerät, große Schrift) rutscht der
          // Rest in die nächste Zeile statt überzulaufen.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              CompactText(line.nutrient.label, maxScale: 2, style: AppText.callout(context).copyWith(color: muted)),
              Text(
                NutritionBudget.remainingText(line),
                style: AppText.callout(context)
                    .copyWith(fontWeight: FontWeight.w600, color: line.isOver ? alert : null),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LiquidProgressBar(
            value: line.progress,
            height: 8,
            color: line.isOver ? alert : null,
            semanticsLabel: '${line.nutrient.label}, ${NutritionBudget.remainingText(line)}',
          ),
        ],
      ),
    );
  }
}

class _WaterSection extends StatelessWidget {
  const _WaterSection({required this.water, required this.target, required this.onAdd, required this.onOpen});

  final HydrationTotal water;
  final double target;
  final ValueChanged<double> onAdd;
  final VoidCallback onOpen;

  static String _amount(double milliliters) =>
      Units.isImperial ? '${Units.fromMilliliters(milliliters).round()}' : GermanFormat.number(milliliters / 1000);

  @override
  Widget build(BuildContext context) => FormSection(
    children: [
      StackingTile(
        onTap: onOpen,
        leading: const Icon(Icons.water_drop, color: AppPalette.cyan),
        title: Text(
          tr(Units.isImperial ? 'Wasser {0} / {1}\u00a0fl\u00a0oz' : 'Wasser {0} / {1} l', [
            _amount(water.total),
            _amount(target),
          ]),
        ),
        subtitle: Text(
          water.food >= 50
              ? tr(
                  Units.isImperial
                      ? 'davon {0} fl oz aus Essen · Antippen für mehr'
                      : 'davon {0} l aus Essen · Antippen für mehr',
                  [_amount(water.food)],
                )
              : tr('Antippen für andere Mengen'),
          style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
        ),
        // Kleiner Knopf statt des großen Standardknopfs: sonst bleibt für Menge und Ziel kaum Platz.
        trailing: FilledButton.tonal(
          onPressed: () => onAdd(Hydration.glass),
          style: tonalButtonStyle(
            context,
            FilledButton.styleFrom(
              // Sichtbar kompakt, Tap-Fläche trotzdem 44 pt hoch.
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              textStyle: AppText.callout(context).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          child: Text('+${Units.fluid(Hydration.glass)}'),
        ),
      ),
    ],
  );
}

/// Tagesübersicht als Kacheln: gegessen, Ziel, übrig, Fortschritt, Mahlzeiten und Makros.
class _DaySummarySection extends StatelessWidget {
  const _DaySummarySection({required this.summary, required this.totals, required this.targets});

  final NutritionDaySummary summary;
  final NutrientValues totals;
  final NutrientValues? targets;

  @override
  Widget build(BuildContext context) {
    final remaining = summary.remaining;
    final tiles = [
      (tr('Gegessen'), GermanFormat.grouped(summary.eaten), 'kcal'),
      (tr('Ziel'), summary.goal == null ? '–' : GermanFormat.grouped(summary.goal!), 'kcal'),
      (
        (remaining ?? 0) >= 0 ? tr('Übrig') : tr('Drüber'),
        remaining == null ? '–' : GermanFormat.grouped(remaining.abs()),
        'kcal',
      ),
      (tr('Fortschritt'), summary.percent?.toString() ?? '–', '%'),
      (tr('Mahlzeiten'), '${summary.meals}', tr('erfasst')),
      for (final nutrient in const [Nutrient.protein, Nutrient.carbs, Nutrient.fat])
        (
          nutrient.label,
          '${(totals[nutrient] ?? 0).round()}',
          targets?[nutrient] == null ? 'g' : tr('von {0} g', [targets![nutrient]!.round()]),
        ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return FormSection(
      header: tr('Tagesübersicht'),
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final (title, value, unit) in tiles)
                Container(
                  width: 96,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.caption(context).copyWith(color: scheme.onSurfaceVariant)),
                      Text(value, style: LiquidText.kpi(context, size: 20), maxLines: 1),
                      Text(unit, style: AppText.caption(context).copyWith(color: scheme.onSurfaceVariant), maxLines: 1),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Alle Nährstoffe mit Ziel – aufklappbar, damit oben nur das Wichtige steht.
class _TargetsSection extends StatelessWidget {
  const _TargetsSection({required this.targets, required this.intake});

  static const primary = [
    Nutrient.kcal,
    Nutrient.protein,
    Nutrient.carbs,
    Nutrient.fat,
    Nutrient.fiber,
    Nutrient.water,
  ];

  final NutritionTargets targets;
  final FoodIntake intake;

  static double? _shown(Nutrient nutrient, double? value) =>
      value == null || nutrient != Nutrient.water ? value : Units.fromMilliliters(value);

  static String _unit(Nutrient nutrient) => nutrient == Nutrient.water ? Units.fluidUnit : nutrient.unit;

  static String format(double value) => value >= 10 ? '${value.round()}' : GermanFormat.decimal(value);

  @override
  Widget build(BuildContext context) {
    final order = [...primary, ...Nutrient.values.where((nutrient) => !primary.contains(nutrient))];
    final reference = targets.referenceWeightKilograms < targets.profile.weightKilograms
        ? tr(' (bezogen auf {0} kg).', [GermanFormat.number(targets.referenceWeightKilograms.roundToDouble())])
        : '.';
    return FormSection(
      footer: tr(
        'Grundumsatz {0} kcal, Training {1} kcal, '
        'Protein {2} g/kg{3}'
        '{4}',
        [
          GermanFormat.grouped(targets.basalMetabolicRate),
          GermanFormat.grouped(targets.exerciseKilocalories),
          GermanFormat.decimal(targets.proteinPerKilogram),
          reference,
          targets.energyAvailabilityFloorApplied ? tr(' Energie auf Mindestverfügbarkeit angehoben.') : '',
        ],
      ),
      children: [
        ExpansionTile(
          title: Text(tr('Alle Nährstoffe')),
          children: [
            for (final nutrient in order)
              () {
                // Ohne Wert in allen Positionen: unbekannt statt 0 (kein vorgetäuschter Mangel); mit Lücken: Untergrenze.
                final unknown = intake.isUnknown(nutrient);
                final missing = intake.missingCount(nutrient);
                final actual = unknown ? null : _shown(nutrient, intake.totals[nutrient]);
                final target = _shown(nutrient, targets.values[nutrient]);
                final percent = unknown ? null : NutritionSummary.percent(actual, target);
                final actualText = unknown
                    ? '–'
                    : '${intake.isPartial(nutrient) ? '≥ ' : ''}'
                          '${(target ?? 0) >= 10 ? '${(actual ?? 0).round()}' : format(actual ?? 0)}';
                final gap = unknown
                    ? tr('Keine Angabe in den Einträgen')
                    : intake.isPartial(nutrient)
                    ? tr('{0} von {1} {2} ohne Angabe', [
                        missing,
                        intake.itemCount,
                        intake.itemCount == 1 ? tr('Eintrag') : tr('Einträgen'),
                      ])
                    : null;
                return ListTile(
                  title: Text(nutrient.label),
                  trailing: Text('$actualText / ${target == null ? '–' : format(target)} ${_unit(nutrient)}'),
                  subtitle: percent == null && gap == null
                      ? null
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (percent != null)
                              LiquidProgressBar(
                                value: (percent > 100 ? 100 : percent) / 100,
                                color: nutrient.isReference
                                    ? null
                                    : nutrient.isUpperLimit
                                    ? (percent > 100 ? AppColors.of(context).alert : AppColors.of(context).caution)
                                    : (percent >= 100 ? AppColors.of(context).good : null),
                              ),
                            if (gap != null) Text(gap, style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                );
              }(),
          ],
        ),
      ],
    );
  }
}
