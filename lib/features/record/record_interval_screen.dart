import 'package:coach_core/coach_core.dart';
import 'package:flutter/cupertino.dart' show CupertinoPicker, FixedExtentScrollController;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import '../settings/discipline_settings.dart' show StepperRow;
import 'record_providers.dart';

/// Pace am Rad wählen; `null` = abgebrochen.
Future<int?> pickPace(BuildContext context, int? pace) => showModalBottomSheet<int>(
  context: context,
  showDragHandle: true,
  builder: (_) => _PaceSheet(initial: pace ?? 330),
);

class _PaceSheet extends StatefulWidget {
  const _PaceSheet({required this.initial});

  final int initial;

  @override
  State<_PaceSheet> createState() => _PaceSheetState();
}

class _PaceSheetState extends State<_PaceSheet> {
  static final _choices = TrackPaceChoice.values;
  late int _index = _choices.indexOf(widget.initial).clamp(0, _choices.length - 1);
  late final _wheel = FixedExtentScrollController(initialItem: _index);

  @override
  void dispose() {
    _wheel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 0, LiquidSpacing.page, LiquidSpacing.m),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: LiquidSpacing.m,
        children: [
          Text(tr('Zielpace'), style: AppText.headline(context), textAlign: TextAlign.center),
          SizedBox(
            height: 180,
            child: CupertinoPicker(
              scrollController: _wheel,
              itemExtent: MediaQuery.textScalerOf(context).scale(40),
              onSelectedItemChanged: (index) => _index = index,
              children: [for (final pace in _choices) Center(child: Text(TrackPaceChoice.label(pace)))],
            ),
          ),
          FilledButton(
            key: const ValueKey('aufzeichnen:pace-uebernehmen'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.of(context).pop(_choices[_index]),
            child: Text(tr('Übernehmen')),
          ),
        ],
      ),
    ),
  );
}

/// Intervalle zusammenstellen: Aufwärmen, Wiederholungen mit Erholung, Ausklang.
class RecordIntervalScreen extends ConsumerWidget {
  const RecordIntervalScreen({super.key});

  static String _time(int seconds) => seconds < 120 && seconds != 60 ? '$seconds s' : _minutes(seconds);

  static String _minutes(int seconds) =>
      seconds % 60 == 0 ? tr('{0} min', [seconds ~/ 60]) : tr('{0} min', [GermanFormat.minutesSeconds(seconds)]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final record = ref.watch(recordProvider);
    final intervals = record.settings.intervals;
    void change(TrackIntervals next) => record.updateSettings(record.settings.copyWith(intervals: next));
    final byTime = intervals.workSeconds != null;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Intervalle'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: LiquidSpacing.l),
        children: [
          FormSection(
            footer: tr(
              'Die Stimme sagt jeden Wechsel an und zählt die letzten Sekunden herunter. Mit „Nächster“ '
              'springst du jederzeit zum nächsten Schritt.',
            ),
            children: [
              MenuPickerTile<int>(
                title: tr('Aufwärmen'),
                value: intervals.warmupMinutes,
                values: TrackIntervals.minuteChoices,
                label: (minutes) => minutes == 0 ? tr('Ohne') : tr('{0} min', [minutes]),
                onChanged: (minutes) => change(intervals.copyWith(warmupMinutes: minutes)),
              ),
              StepperRow(
                key: const ValueKey('intervalle:anzahl'),
                title: tr('{0} Wiederholungen', [intervals.count]),
                value: intervals.count,
                min: TrackIntervals.minCount,
                max: TrackIntervals.maxCount,
                onChanged: (count) => change(intervals.copyWith(count: count)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: FlowChips<bool>(
                  items: const [false, true],
                  label: (time) => time ? tr('Nach Zeit') : tr('Nach Strecke'),
                  isSelected: (time) => time == byTime,
                  onToggle: (time) => change(intervals.copyWith(workSeconds: () => time ? 180 : null)),
                ),
              ),
              if (byTime)
                MenuPickerTile<int>(
                  title: tr('Belastung'),
                  value: intervals.workSeconds!,
                  values: TrackIntervals.secondChoices,
                  label: _time,
                  onChanged: (seconds) => change(intervals.copyWith(workSeconds: () => seconds)),
                )
              else
                MenuPickerTile<int>(
                  key: const ValueKey('intervalle:strecke'),
                  title: tr('Belastung'),
                  value: intervals.workMeters,
                  values: TrackIntervals.meterChoices,
                  label: (meters) => meters < 1000 ? '$meters m' : '${GermanFormat.number(meters / 1000)} km',
                  onChanged: (meters) => change(intervals.copyWith(workMeters: meters)),
                ),
              if (record.sport.usesPace)
                ListTile(
                  title: Text(tr('Zielpace')),
                  subtitle: Text(TrackPaceChoice.label(intervals.pace)),
                  trailing: intervals.pace == null
                      ? const DisclosureChevron()
                      : IconButton(
                          tooltip: tr('Ohne Zielpace'),
                          icon: const Icon(Icons.close),
                          onPressed: () => change(intervals.copyWith(pace: () => null)),
                        ),
                  onTap: () async {
                    final picked = await pickPace(context, intervals.pace);
                    if (picked != null) change(intervals.copyWith(pace: () => picked));
                  },
                ),
              MenuPickerTile<int>(
                title: tr('Erholung'),
                value: intervals.restSeconds,
                values: TrackIntervals.restChoices,
                label: _time,
                onChanged: (seconds) => change(intervals.copyWith(restSeconds: seconds)),
              ),
              MenuPickerTile<int>(
                title: tr('Ausklang'),
                value: intervals.cooldownMinutes,
                values: TrackIntervals.minuteChoices,
                label: (minutes) => minutes == 0 ? tr('Ohne') : tr('{0} min', [minutes]),
                onChanged: (minutes) => change(intervals.copyWith(cooldownMinutes: minutes)),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(LiquidSpacing.page),
          child: FilledButton(
            key: const ValueKey('intervalle:uebernehmen'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
            onPressed: () {
              record.setWorkout(intervals.workout(record.sport));
              Navigator.of(context).pop();
            },
            child: Text(tr('{0} übernehmen', [intervals.workout(record.sport).name])),
          ),
        ),
      ),
    );
  }
}
