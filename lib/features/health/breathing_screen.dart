import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Geführte Atemübung: Rhythmus und Dauer wählen, dann dem Kreis folgen. Jeder Wechsel vibriert kurz, damit es auch
/// mit geschlossenen Augen geht.
class BreathingScreen extends ConsumerStatefulWidget {
  const BreathingScreen({super.key});

  @override
  ConsumerState<BreathingScreen> createState() => _BreathingScreenState();
}

class _BreathingScreenState extends ConsumerState<BreathingScreen> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final Future<void> Function(bool on) _awake = ref.read(screenAwakeProvider);
  final _elapsed = ValueNotifier(Duration.zero);
  BreathingExercise _exercise = BreathingExercise.calm;
  int _minutes = 3;
  bool _done = false;
  bool _running = false;
  bool _appShown = true;
  bool _pageShown = true;
  Duration _before = Duration.zero;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _appShown = false;
        _followVisibility();
      },
      onShow: () {
        _appShown = true;
        _followVisibility();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pageShown = TickerMode.valuesOf(context).enabled;
    _followVisibility();
  }

  void _followVisibility() {
    if (!_running) return;
    final visible = _appShown && _pageShown;
    if (visible == _ticker.isActive) return;
    if (visible) {
      unawaited(_ticker.start());
    } else {
      _before = _elapsed.value;
      _ticker.stop();
    }
    unawaited(_awake(visible));
  }

  Duration get _total => _exercise.duration(_minutes);

  @override
  void dispose() {
    if (_ticker.isActive) unawaited(_awake(false));
    _lifecycle.dispose();
    _ticker.dispose();
    _elapsed.dispose();
    super.dispose();
  }

  void _start() {
    _elapsed.value = Duration.zero;
    unawaited(_awake(true));
    unawaited(HapticFeedback.mediumImpact());
    _before = Duration.zero;
    unawaited(_ticker.start());
    setState(() {
      _done = false;
      _running = true;
    });
  }

  void _stop({bool done = false}) {
    _ticker.stop();
    unawaited(_awake(false));
    setState(() {
      _done = done;
      _running = false;
    });
  }

  void _tick(Duration sinceStart) {
    final elapsed = _before + sinceStart;
    if (elapsed >= _total) {
      unawaited(HapticFeedback.heavyImpact());
      _stop(done: true);
      _logHabit();
      return;
    }
    if (_exercise.at(elapsed).phase != _exercise.at(_elapsed.value).phase) unawaited(HapticFeedback.mediumImpact());
    _elapsed.value = elapsed;
  }

  /// Wer „Atemübung oder Meditation“ als Gewohnheit führt, muss sie morgen nicht noch einmal beantworten.
  void _logHabit() {
    const id = 'relaxation';
    final settings = ref.read(coachSettingsProvider);
    if (!settings.habits.habits.any((habit) => habit.id == id)) return;
    settings.habits = settings.habits.answering(id, CalendarDay.today(), true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Atemübung'))),
    body: SafeArea(
      child: _running
          ? CenteredScroll(
              child: Column(
                spacing: 32,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ValueListenableBuilder(
                    valueListenable: _elapsed,
                    builder: (context, elapsed, _) =>
                        _BreathGuide(position: _exercise.at(elapsed), left: _total - elapsed),
                  ),
                  FilledButton.tonal(
                    key: const ValueKey('atem:beenden'),
                    style: tonalButtonStyle(context),
                    onPressed: _stop,
                    child: Text(tr('Beenden')),
                  ),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                if (_done)
                  FormSection(
                    children: [
                      ListTile(
                        leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
                        title: Text(tr('Geschafft')),
                        subtitle: Text(tr('Nimm die Ruhe mit in den Rest des Tages.')),
                      ),
                    ],
                  ),
                FormSection(
                  header: tr('Rhythmus'),
                  children: [
                    for (final exercise in BreathingExercise.values)
                      ListTile(
                        key: ValueKey('atem:${exercise.name}'),
                        selected: exercise == _exercise,
                        title: Text(exercise.title),
                        subtitle: Text(exercise.detail),
                        trailing: exercise == _exercise ? const Icon(Icons.check) : null,
                        onTap: () => setState(() => _exercise = exercise),
                      ),
                  ],
                ),
                FormSection(
                  header: tr('Dauer'),
                  footer: tr(
                    'Atme durch die Nase und nur so tief, wie es angenehm ist. Wird dir schwindelig, hör auf und atme '
                    'normal weiter. Nicht beim Autofahren oder im Wasser.',
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: [
                          for (final minutes in const [1, 3, 5, 10])
                            ButtonSegment(value: minutes, label: SegmentLabel(tr('{0} min', [minutes]))),
                        ],
                        selected: {_minutes},
                        onSelectionChanged: (value) => setState(() => _minutes = value.first),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    key: const ValueKey('atem:starten'),
                    onPressed: _start,
                    child: Text(tr('Starten')),
                  ),
                ),
              ],
            ),
    ),
  );
}

class _BreathGuide extends StatelessWidget {
  const _BreathGuide({required this.position, required this.left});

  final BreathPosition position;
  final Duration left;

  static const _size = 260.0;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final fill = MediaQuery.disableAnimationsOf(context) ? 1.0 : position.fill;
    return Column(
      spacing: 24,
      children: [
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: _size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color.withValues(alpha: 0.3), width: 2),
                  ),
                  child: const SizedBox.expand(),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.25)),
                  child: SizedBox.square(dimension: _size * (0.4 + 0.6 * fill)),
                ),
                Text('${position.remaining}', style: LiquidText.kpi(context, size: 48)),
              ],
            ),
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Text(position.phase.label, style: AppText.title(context), textAlign: TextAlign.center),
        ),
        Text(
          tr('noch {0}', [GermanFormat.minutesSeconds((left.inMilliseconds / 1000).ceil())]),
          style: AppText.callout(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// Karte im Gesundheitsbereich.
class BreathingSummary extends StatelessWidget {
  const BreathingSummary({super.key});

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      const Icon(Icons.air, color: AppPalette.indigo, size: 28),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(tr('Atemübung'), style: AppText.headline(context)),
            Text(
              tr('Zur Ruhe kommen, geführt in 1 bis 10 Minuten'),
              style: AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      const DisclosureChevron(),
    ],
  );
}
