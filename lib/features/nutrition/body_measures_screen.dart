import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../../ui/zoomable_chart.dart';

String _length(double centimeters) => Units.text('${GermanFormat.decimal(centimeters)} cm');

/// Ohne Bewertung: Ob mehr oder weniger gut ist, hängt vom Ziel ab.
String _change(double centimeters) =>
    '${centimeters > 0 ? '+' : (centimeters < 0 ? '−' : '±')}${_length(centimeters.abs())}';

/// Körpermaße mit dem Maßband: letzter Wert und Veränderung je Stelle.
class BodyMeasuresScreen extends ConsumerWidget {
  const BodyMeasuresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(coachSettingsProvider).bodyMeasures;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Körpermaße'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr(
              'Alle zwei bis vier Wochen genügt: morgens, unter gleichen Bedingungen, Maßband anliegend, ohne '
              'einzuschneiden. Die Werte bleiben auf diesem Gerät und in deiner Sicherung.',
            ),
            children: [
              if (log.isEmpty)
                ListTile(
                  title: Text(tr('Sieh, was die Waage nicht zeigt')),
                  subtitle: Text(tr('Tippe auf eine Stelle und trage deinen ersten Wert ein.')),
                ),
              for (final measure in BodyMeasure.values)
                ListTile(
                  key: ValueKey('mass:${measure.rawValue}'),
                  title: Text(measure.label),
                  subtitle: switch ((log.latest(measure), log.change(measure))) {
                    (final latest?, final change?) => Text(
                      tr('{0} · {1} seit Beginn', [GermanFormat.date(latest.day), _change(change)]),
                    ),
                    (final latest?, null) => Text(GermanFormat.date(latest.day)),
                    _ => null,
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      if (log.latest(measure) case final latest?)
                        Text(_length(latest.centimeters), style: AppText.headline(context)),
                      const DisclosureChevron(),
                    ],
                  ),
                  onTap: () => unawaited(
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => BodyMeasureScreen(measure: measure))),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ein Maß: eintragen, Verlauf, einzelne Werte löschen.
class BodyMeasureScreen extends ConsumerStatefulWidget {
  const BodyMeasureScreen({super.key, required this.measure});

  final BodyMeasure measure;

  @override
  ConsumerState<BodyMeasureScreen> createState() => _BodyMeasureScreenState();
}

class _BodyMeasureScreenState extends ConsumerState<BodyMeasureScreen> {
  final _input = TextEditingController();
  final _focus = FocusNode();
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  double? get _parsed {
    final entered = parseNumber(_input.text);
    final value = entered == null ? null : Units.toCentimeters(entered);
    return value != null && BodyMeasureLog.isValid(value) ? value : null;
  }

  void _save() {
    final value = _parsed;
    if (value == null) return;
    final settings = ref.read(coachSettingsProvider);
    settings.bodyMeasures = settings.bodyMeasures.saving(widget.measure, CalendarDay.fromDate(_date), value);
    _input.clear();
    _focus.unfocus();
  }

  void _remove(BodyMeasureEntry entry) {
    final settings = ref.read(coachSettingsProvider);
    settings.bodyMeasures = settings.bodyMeasures.saving(widget.measure, entry.day, null);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(tr('Wert gelöscht')),
          action: SnackBarAction(
            label: tr('Rückgängig'),
            onPressed: () =>
                settings.bodyMeasures = settings.bodyMeasures.saving(widget.measure, entry.day, entry.centimeters),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(coachSettingsProvider).bodyMeasures.entries(widget.measure);
    final invalid = _input.text.trim().isNotEmpty && _parsed == null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.measure.label)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: widget.measure.hint,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const ValueKey('mass:eingabe'),
                  controller: _input,
                  focusNode: _focus,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: tr('Umfang'),
                    suffixText: Units.heightUnit,
                    errorText: invalid
                        ? tr('Bitte {0} bis {1}', [
                            _length(BodyMeasureLog.minCentimeters),
                            _length(BodyMeasureLog.maxCentimeters),
                          ])
                        : null,
                  ),
                  onSubmitted: (_) => _save(),
                ),
              ),
              ListTile(
                title: Text(tr('Tag')),
                trailing: Text(GermanFormat.date(CalendarDay.fromDate(_date))),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(2000),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null && mounted) setState(() => _date = picked);
                },
              ),
              ListTile(
                key: const ValueKey('mass:eintragen'),
                leading: const Icon(Icons.add_circle),
                title: Text(tr('Eintragen')),
                enabled: _parsed != null,
                onTap: _save,
              ),
            ],
          ),
          if (entries.length > 1)
            FormSection(
              header: tr('Verlauf'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: ZoomableTrendChart(
                    points: [
                      for (final entry in entries)
                        (date: entry.day.referenceDate, value: Units.fromCentimeters(entry.centimeters)),
                    ],
                    unit: Units.heightUnit,
                  ),
                ),
              ],
            ),
          if (entries.isNotEmpty)
            FormSection(
              header: tr('Eingetragene Werte'),
              children: [
                for (final entry in entries.reversed)
                  ListTile(
                    title: Text(_length(entry.centimeters)),
                    subtitle: Text(GermanFormat.date(entry.day)),
                    trailing: IconButton(
                      tooltip: tr('Wert vom {0} löschen', [GermanFormat.date(entry.day)]),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _remove(entry),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
