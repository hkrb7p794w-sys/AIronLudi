import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/body_map.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

export '../../ui/body_map.dart' show BodyMap, BodySide;

/// Heatmap mit Liste: welche Muskeln wie viele effektive Sätze bekommen haben.
class MuscleHeatmapSection extends StatelessWidget {
  const MuscleHeatmapSection({super.key, required this.title, required this.values, this.full = 6, this.footer});

  final String title;
  final Map<Muscle, double> values;

  /// Ab so vielen Sätzen volle Farbe.
  final double full;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final shown = values.entries.where((entry) => entry.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    return FormSection(
      header: title,
      footer:
          footer ??
          tr(
            'Effektive Arbeitssätze: Hauptmuskel 1, mitarbeitende Muskeln 0,5; Sätze mit RIR 4+ und Drop-Sätze halb, '
            'Aufwärmen nicht. Eine Schätzung, keine Messung.',
          ),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: BodyMap(values: values, full: full),
        ),
        for (final entry in shown)
          LabeledRow(label: entry.key.label, value: tr('{0} Sätze', [GermanFormat.decimal(entry.value)])),
      ],
    );
  }
}

enum _OverviewMode {
  week('7 Tage'),
  month('Ø 4 Wochen'),
  recovery('Erholung');

  const _OverviewMode(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Langzeitübersicht: Wochensätze je Muskel, Mittel über 4 Wochen, wenig Trainiertes und Regeneration – umschaltbar
/// auf Ausdauerminuten (Kardio) und Minuten Dehnen/Mobility je Muskel.
class MuscleOverviewSection extends ConsumerStatefulWidget {
  const MuscleOverviewSection({super.key, required this.sessions, this.now, this.activities});

  final List<GymSession> sessions;
  final DateTime? now;

  /// Ausdauereinheiten; null = aus dem Speicher laden.
  final List<GarminActivity>? activities;

  @override
  ConsumerState<MuscleOverviewSection> createState() => _MuscleOverviewSectionState();
}

class _MuscleOverviewSectionState extends ConsumerState<MuscleOverviewSection> {
  _OverviewMode _mode = _OverviewMode.week;
  BodyLoadKind _kind = BodyLoadKind.strength;
  List<GarminActivity> _loaded = const [];

  @override
  void initState() {
    super.initState();
    if (widget.activities == null) unawaited(_load());
  }

  Future<void> _load() async {
    final activities = await ref.read(activityRepositoryProvider).all();
    if (mounted) setState(() => _loaded = activities);
  }

  List<GarminActivity> get _activities => widget.activities ?? _loaded;

  double _value(MuscleStatus status) => _mode == _OverviewMode.month ? status.averageWeeklySets : status.weeklySets;

  static Color recoveryColor(MuscleRecovery recovery, BuildContext context) => switch (recovery) {
    MuscleRecovery.recovering => AppColors.of(context).caution,
    MuscleRecovery.ready => AppColors.of(context).good,
    MuscleRecovery.neglected => Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
  };

  /// „zuletzt vor 3 Tagen“ (wie `.relative(presentation: .named)`).
  static String relative(DateTime date, DateTime now) {
    final days = CalendarDay.fromDate(date.toLocal()).daysUntil(CalendarDay.fromDate(now.toLocal()));
    return switch (days) {
      <= 0 => tr('heute'),
      1 => tr('gestern'),
      2 => tr('vorgestern'),
      < 14 => tr('vor {0} Tagen', [days]),
      < 60 => tr('vor {0} Wochen', [days ~/ 7]),
      _ => tr('vor {0} Monaten', [days ~/ 30]),
    };
  }

  /// Zeitraum der Minuten: 7 Tage bis heute oder 28 Tage (dann geteilt durch 4).
  (CalendarDay, CalendarDay, double) _range(DateTime now) {
    final today = CalendarDay.fromDate(now);
    return _mode == _OverviewMode.month ? (today.adding(-27), today, 4.0) : (today.adding(-6), today, 1.0);
  }

  Map<Muscle, double> _divided(Map<Muscle, double> values, double weeks) => {
    for (final entry in values.entries) entry.key: entry.value / weeks,
  };

  void _select(BodyLoadKind kind) => setState(() {
    _kind = kind;
    // Erholung gibt es nur für das Krafttraining.
    if (kind != BodyLoadKind.strength && _mode == _OverviewMode.recovery) _mode = _OverviewMode.week;
  });

  @override
  Widget build(BuildContext context) {
    final now = widget.now ?? DateTime.now();
    final custom = ref.watch(coachSettingsProvider).gym.customExercises;
    final mobilityLog = ref.watch(coachSettingsProvider).mobility.log;
    final statuses = MuscleLoad.status(sessions: widget.sessions, now: now, custom: custom);
    final (from, to, weeks) = _range(now);
    final period = _mode == _OverviewMode.month ? tr('pro Woche (Ø 4 Wochen)') : tr('in den letzten 7 Tagen');

    final (values, full, rows, footer) = switch (_kind) {
      BodyLoadKind.strength => (
        {for (final status in statuses) status.muscle: _value(status)},
        MuscleLoad.weeklyFull,
        _strengthRows(context, statuses, now),
        tr(
          'Effektive Sätze je Muskel (Hauptmuskel 1, mitarbeitend 0,5). Volle Farbe ab {0} '
          'Sätzen pro Woche, orange unter {1}. „Vermutlich noch in der Erholung“ heißt: '
          'in den letzten {2} Stunden nennenswert belastet – eine Schätzung, keine '
          'Messung von Ermüdung.',
          [MuscleLoad.weeklyFull.toInt(), MuscleLoad.weeklyEnough.toInt(), MuscleLoad.recoveryHours.toInt()],
        ),
      ),
      BodyLoadKind.cardio => (
        _divided(CardioLoad.minutes(_activities, from: from, to: to), weeks),
        CardioLoad.weeklyFull,
        [
          for (final (sport, minutes) in CardioLoad.bySport(_activities, from: from, to: to))
            LabeledRow(label: MobilityPlanner.sportLabel(sport), value: tr('{0} min', [(minutes / weeks).round()])),
        ],
        tr(
          'Minuten Laufen, Radfahren und Schwimmen je Muskel: Hauptmuskeln voll, mitarbeitende halb (Laufen: Beine und '
          'Gesäß; Rad: vor allem Oberschenkel vorn und Gesäß; Schwimmen: Latissimus und Schultern). Volle Farbe ab '
          '{0} Minuten pro Woche. Eine Zuordnung zur Orientierung, keine Messung.',
          [CardioLoad.weeklyFull.toInt()],
        ),
      ),
      BodyLoadKind.stretch => (
        _divided(StretchLoad.minutes(mobilityLog, from: from, to: to), weeks),
        StretchLoad.weeklyFull,
        [
          for (final entry in StretchLoad.areaMinutes(
            mobilityLog,
            from: from,
            to: to,
          ).entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
            LabeledRow(label: entry.key.label, value: tr('{0} min', [GermanFormat.decimal(entry.value / weeks)])),
        ],
        tr(
          'Minuten aus abgeschlossenen Mobility-Einheiten, verteilt auf ihre Schwerpunkte. Volle Farbe ab '
          '{0} Minuten pro Woche und Muskel.',
          [StretchLoad.weeklyFull.toInt()],
        ),
      ),
    };
    final empty = switch (_kind) {
      BodyLoadKind.strength => null,
      BodyLoadKind.cardio => tr('Keine Lauf-, Rad- oder Schwimmeinheiten {0}.', [period]),
      BodyLoadKind.stretch => tr('Keine Mobility-Einheiten {0}. Starten kannst du sie unter Gesundheit › Mobility.', [
        period,
      ]),
    };
    final modes = [
      for (final mode in _OverviewMode.values)
        if (_kind == BodyLoadKind.strength || mode != _OverviewMode.recovery) mode,
    ];
    return FormSection(
      header: tr('Muskeln'),
      footer: footer,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SegmentedButton<_OverviewMode>(
            showSelectedIcon: false,
            segments: [for (final mode in modes) ButtonSegment(value: mode, label: SegmentLabel(mode.label))],
            selected: {_mode},
            onSelectionChanged: (selection) => setState(() => _mode = selection.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            children: [
              BodyMap(
                values: values,
                full: full,
                unit: _kind.unit,
                colors: _kind == BodyLoadKind.strength && _mode == _OverviewMode.recovery
                    ? {for (final status in statuses) status.muscle: recoveryColor(status.recovery, context)}
                    : const {},
              ),
              const SizedBox(height: 8),
              SegmentedButton<BodyLoadKind>(
                showSelectedIcon: false,
                segments: [
                  for (final kind in BodyLoadKind.values) ButtonSegment(value: kind, label: SegmentLabel(kind.label)),
                ],
                selected: {_kind},
                onSelectionChanged: (selection) => _select(selection.first),
              ),
            ],
          ),
        ),
        if (rows.isEmpty && empty != null)
          ListTile(
            title: Text(empty, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ...rows,
      ],
    );
  }

  String _statusText(MuscleStatus status, DateTime now) {
    final neglected = status.recovery == MuscleRecovery.neglected;
    return switch (status.lastLoaded) {
      null when status.hasSets => tr('nur mitbelastet'),
      null => '${status.recovery.label} · ${tr('noch nie')}',
      final last when neglected && status.weeklySets > 0 => tr('zuletzt {0}, seither nur mitbelastet', [
        relative(last, now),
      ]),
      final last => '${status.recovery.label} · ${tr('zuletzt {0}', [relative(last, now)])}',
    };
  }

  List<Widget> _strengthRows(BuildContext context, List<MuscleStatus> statuses, DateTime now) {
    (int, double) order(MuscleStatus status) => (
      switch (status.recovery) {
        MuscleRecovery.recovering => 0,
        MuscleRecovery.neglected => 1,
        MuscleRecovery.ready => 2,
      },
      -_value(status),
    );
    final sorted = [...statuses]
      ..sort((a, b) {
        final (left, right) = (order(a), order(b));
        return left.$1 != right.$1 ? left.$1.compareTo(right.$1) : left.$2.compareTo(right.$2);
      });
    return [
      for (final status in sorted)
        ListTile(
          dense: true,
          leading: ExcludeSemantics(
            child: CircleAvatar(radius: 4, backgroundColor: recoveryColor(status.recovery, context)),
          ),
          minLeadingWidth: 8,
          title: Text(status.muscle.label),
          subtitle: hasLargeText(context)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text(_statusText(status, now)), _setCount(context, status)],
                )
              : Text(_statusText(status, now)),
          trailing: hasLargeText(context) ? null : _setCount(context, status),
        ),
    ];
  }

  Widget _setCount(BuildContext context, MuscleStatus status) => Text(
    tr('{0} Sätze', [GermanFormat.decimal(_value(status))]),
    style: TextStyle(
      color: status.isLow && _mode != _OverviewMode.recovery
          ? AppColors.of(context).caution
          : Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}
