import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/alarm/wake_alarm_service.dart';
import '../../services/providers.dart';
import '../../services/routing/location_source.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';

/// Wecker zur Aufstehzeit stellen: Weckzeit aus dem Schlaf-Coach oder „jetzt ins Bett“ plus Schlafbedarf (Port von
/// `WakeAlarmSection`).
class WakeAlarmSection extends ConsumerStatefulWidget {
  const WakeAlarmSection({super.key, required this.wake, required this.tonightMinutes});

  /// Weckzeit laut Schlaf-Coach.
  final WakeTime wake;

  /// Schlafbedarf heute Nacht in Minuten (für „jetzt ins Bett“).
  final int tonightMinutes;

  @override
  ConsumerState<WakeAlarmSection> createState() => _WakeAlarmSectionState();
}

class _WakeAlarmSectionState extends ConsumerState<WakeAlarmSection> {
  WakeRepeat _repeats = WakeRepeat.once;
  bool _busy = false;
  late final AppLifecycleListener _lifecycle;
  String? _confirmation;

  /// Letzter Versuch (Uhrzeit, Wiederholung), damit „Erneut versuchen“ denselben Wecker stellt.
  (WakeTime, WakeRepeat?)? _lastAttempt;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!_busy) unawaited(_refresh());
      },
    );
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await ref.read(wakeAlarmServiceProvider).refreshState();
    _syncSleepCoach();
  }

  WakeTime get _sleepNow {
    final now = DateTime.now();
    return WakePlan.wakeIfSleepingNow(nowMinutes: now.hour * 60 + now.minute, sleepMinutes: widget.tonightMinutes);
  }

  /// Der gestellte Wecker bestimmt die empfohlene Schlafenszeit.
  void _syncSleepCoach() {
    if (!mounted) return;
    final stored = ref.read(wakeAlarmServiceProvider).stored;
    final alarm = stored == null
        ? null
        : SleepAlarm(
            minutes: stored.time.minutes,
            onlyDay: stored.repeats == WakeRepeat.once
                ? CalendarDay.fromDate(WakePlan.nextDate(stored.time, now: DateTime.now()))
                : null,
            weekdaysOnly: stored.repeats == WakeRepeat.weekdays,
          );
    final settings = ref.read(coachSettingsProvider);
    if (settings.sleep.alarm != alarm) settings.sleep = settings.sleep..alarm = alarm;
  }

  Future<void> _set(WakeTime time, {WakeRepeat? repeats}) async {
    _lastAttempt = (time, repeats);
    setState(() {
      _busy = true;
      _confirmation = null;
    });
    final ok = await ref.read(wakeAlarmServiceProvider).schedule(time, repeats: repeats ?? _repeats);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _confirmation = tr('Wecker für {0} Uhr gestellt.', [time.text]);
    });
    _syncSleepCoach();
  }

  @override
  Widget build(BuildContext context) {
    final alarms = ref.watch(wakeAlarmServiceProvider);
    final stored = alarms.stored;
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    final sleepNow = _sleepNow;
    final now = DateTime.now();
    return FormSection(
      header: tr('Wecker'),
      footer: alarms.state == WakeAlarmState.denied
          ? tr('Wecker sind für AIronLudi nicht erlaubt (Einstellungen des Geräts › AIronLudi).')
          : tr(
              'Ein echter Systemwecker (klingelt auch lautlos und im Fokus). Beim ersten Mal fragt das Gerät nach '
              'Erlaubnis; ein neuer Wecker ersetzt den alten.',
            ),
      children: [
        if (stored != null) ...[
          LabeledRow(
            label: tr('Wecker gestellt'),
            value: stored.repeats == WakeRepeat.once
                ? tr('{0} {1} Uhr', [
                    WakePlan.dayLabel(WakePlan.nextDate(stored.time, now: now), now: now),
                    stored.time.text,
                  ])
                : tr('{0} Uhr · {1}', [stored.time.text, stored.repeats.label]),
          ),
          ListTile(
            leading: Icon(Icons.alarm_off, color: AppColors.of(context).alert),
            title: Text(tr('Wecker löschen'), style: TextStyle(color: AppColors.of(context).alert)),
            onTap: () async {
              await alarms.cancel();
              if (!mounted) return;
              setState(() => _confirmation = null);
              _syncSleepCoach();
            },
          ),
        ],
        if (alarms.isSupported) ...[
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<WakeRepeat>(
                segments: [
                  for (final repeat in WakeRepeat.values)
                    ButtonSegment(value: repeat, label: SegmentLabel(repeat.label)),
                ],
                selected: {_repeats},
                showSelectedIcon: false,
                onSelectionChanged: (selection) => setState(() => _repeats = selection.first),
              ),
            ),
          ),
          ListTile(
            enabled: !_busy,
            leading: const Icon(Icons.alarm),
            title: Text(tr('Wecker für {0} Uhr stellen', [widget.wake.text])),
            onTap: () => _set(widget.wake),
          ),
          ListTile(
            enabled: !_busy,
            leading: const Icon(Icons.bed),
            title: Text(
              tr('Jetzt ins Bett: Wecker {0} Uhr ({1} h)', [
                sleepNow.text,
                GermanFormat.decimal(widget.tonightMinutes / 60),
              ]),
            ),
            onTap: () => _set(sleepNow, repeats: WakeRepeat.once),
          ),
        ] else
          ListTile(
            title: Text(
              tr(
                'Einen Wecker kann die App auf diesem Gerät nicht stellen. Stelle ihn in der Uhr-App auf '
                '{0} Uhr – oder nutze die Schlafenszeit-Erinnerung.',
                [widget.wake.text],
              ),
              style: TextStyle(color: secondary),
            ),
          ),
        if (_confirmation case final confirmation?)
          ListTile(
            leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
            title: Text(confirmation, style: TextStyle(color: AppColors.of(context).good)),
          ),
        if ((alarms.lastError, _lastAttempt) case (final error?, (final time, final repeats)?))
          ErrorNotice(
            title: tr('Wecker nicht gestellt'),
            message: error,
            busy: _busy,
            onRetry: () => unawaited(_set(time, repeats: repeats)),
          )
        else if (alarms.lastError case final error?)
          ListTile(
            title: Text(error, style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert)),
          ),
        if (alarms.state == WakeAlarmState.denied)
          ListTile(
            key: const ValueKey('wecker:einstellungen'),
            leading: const Icon(Icons.settings_outlined),
            title: Text(tr('App-Einstellungen öffnen')),
            onTap: () => unawaited(DeviceLocationSource.openSettings()),
          ),
      ],
    );
  }
}
