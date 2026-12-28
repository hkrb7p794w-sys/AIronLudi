import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

extension MorningFeelingIcon on MorningFeeling {
  IconData get icon => switch (this) {
    MorningFeeling.exhausted => Icons.sentiment_very_dissatisfied,
    MorningFeeling.tired => Icons.sentiment_dissatisfied,
    MorningFeeling.okay => Icons.sentiment_neutral,
    MorningFeeling.good => Icons.sentiment_satisfied,
    MorningFeeling.fresh => Icons.sentiment_very_satisfied,
  };
}

class MorningCheckSection extends ConsumerWidget {
  const MorningCheckSection({super.key, required this.today});

  final CalendarDay today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.read(coachSettingsProvider);
    return FormSection(
      children: [
        MorningCheckForm(
          key: ValueKey(today),
          today: today,
          onHide: () => settings.morningChecks = settings.morningChecks.hiding(today),
          onSaved: () => _revealTop(context),
        ),
      ],
    );
  }
}

void _revealTop(BuildContext context) {
  final section = context.findRenderObject();
  final position = Scrollable.maybeOf(context)?.position;
  if (section == null || position == null) return;
  final top = RenderAbstractViewport.of(section).getOffsetToReveal(section, 0).offset;
  final visibleTop = math.max(position.minScrollExtent, top - MediaQuery.paddingOf(context).top);
  if (position.pixels <= visibleTop) return;
  unawaited(
    position.animateTo(
      visibleTop,
      duration: LiquidMotion.of(context, LiquidMotion.medium),
      curve: LiquidMotion.easeOut,
    ),
  );
}

class MorningCheckRow extends StatelessWidget implements LeadingFormRow {
  const MorningCheckRow({super.key, required this.metrics, this.showsSleep = false});

  final DailyMetrics metrics;
  final bool showsSleep;

  @override
  Widget build(BuildContext context) {
    final check = metrics.morningCheck;
    if (check == null) return const SizedBox.shrink();
    return StackingTile(
      key: const ValueKey('heute:morgen-check'),
      leading: Icon(check.feeling.icon),
      title: showsSleep ? Text(tr('Deine Angabe')) : WholeWordsText(tr('Gefühl: {0}', [check.feeling.label])),
      subtitle: showsSleep ? WholeWordsText(check.summary(includesSleep: metrics.sleepIsReported)) : null,
      trailing: Text(
        tr('Ändern'),
        style: AppText.callout(context).copyWith(color: Theme.of(context).colorScheme.primary),
      ),
      onTap: () => _editMorningCheck(context, check.day, asksSleep: metrics.sleepIsReported),
    );
  }
}

class MorningCheckLaterRow extends StatelessWidget implements LeadingFormRow {
  const MorningCheckLaterRow({super.key, required this.today});

  final CalendarDay today;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.add_circle_outline),
    title: Text(tr('Angabe nachtragen')),
    textColor: Theme.of(context).colorScheme.primary,
    onTap: () => _editMorningCheck(context, today),
  );
}

void _editMorningCheck(BuildContext context, CalendarDay day, {bool asksSleep = true}) => unawaited(
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) => SingleChildScrollView(
      child: SafeArea(
        top: false,
        child: MorningCheckForm(today: day, asksSleep: asksSleep, onSaved: () => Navigator.of(sheet).pop()),
      ),
    ),
  ),
);

class MorningCheckForm extends ConsumerStatefulWidget {
  const MorningCheckForm({super.key, required this.today, this.asksSleep = true, this.onHide, this.onSaved});

  final CalendarDay today;
  final bool asksSleep;
  final VoidCallback? onHide;
  final VoidCallback? onSaved;

  @override
  ConsumerState<MorningCheckForm> createState() => _MorningCheckFormState();
}

class _MorningCheckFormState extends ConsumerState<MorningCheckForm> {
  late int _minutes;
  late MorningFeeling _feeling;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(coachSettingsProvider);
    _minutes = settings.morningChecks.suggestedSleepMinutes(
      today: widget.today,
      targetHours: settings.sleep.targetHours,
    );
    _feeling = settings.morningChecks.on(widget.today)?.feeling ?? MorningFeeling.okay;
  }

  void _save() {
    final settings = ref.read(coachSettingsProvider);
    settings.morningChecks = settings.morningChecks.saving(
      MorningCheck(day: widget.today, sleepMinutes: _minutes, feeling: _feeling),
    );
    widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(LiquidSpacing.l),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: LiquidSpacing.m,
      children: [
        Semantics(
          header: true,
          child: WholeWordsText(tr('Wie geht es dir heute?'), style: Theme.of(context).textTheme.titleMedium),
        ),
        Text(
          widget.asksSleep
              ? tr(
                  'Für heute fehlen Messwerte. Mit deiner Angabe zeigt die App trotzdem Schlaf, Erholung und '
                  'Tagesampel.',
                )
              : tr('Deine Schlafdauer ist inzwischen gemessen. Dein Gefühl zählt weiter für die Tagesampel.'),
          style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
        ),
        if (widget.asksSleep)
          _SleepStepper(minutes: _minutes, onChanged: (minutes) => setState(() => _minutes = minutes)),
        Wrap(
          spacing: LiquidSpacing.s,
          runSpacing: LiquidSpacing.xs,
          children: [
            for (final feeling in MorningFeeling.values)
              ChoiceChip(
                key: ValueKey(feeling),
                avatar: Icon(feeling == _feeling ? Icons.check_circle : feeling.icon),
                label: Text(feeling.label),
                selected: feeling == _feeling,
                onSelected: (_) => setState(() => _feeling = feeling),
              ),
          ],
        ),
        OverflowBar(
          spacing: LiquidSpacing.s,
          alignment: widget.onHide == null ? MainAxisAlignment.end : MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.center,
          overflowDirection: VerticalDirection.up,
          children: [
            if (widget.onHide case final hide?) TextButton(onPressed: hide, child: Text(tr('Heute ausblenden'))),
            FilledButton(onPressed: _save, child: Text(tr('Speichern'))),
          ],
        ),
      ],
    ),
  );
}

class _SleepStepper extends StatelessWidget {
  const _SleepStepper({required this.minutes, required this.onChanged});

  final int minutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final title = tr('Schlafdauer');
    final value = MorningReport.durationText(minutes * 60);
    final style = Theme.of(context).textTheme.titleMedium;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ExcludeSemantics(child: WholeWordsText(title)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: tr('{0} verringern', [title]),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: minutes > 0 ? () => onChanged(minutes - MorningCheck.stepMinutes) : null,
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: textWidth(context, MorningReport.durationText(645 * 60), style)),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Text(value, semanticsLabel: '$title: $value', textAlign: TextAlign.center, style: style),
                ),
              ),
            ),
            IconButton(
              tooltip: tr('{0} erhöhen', [title]),
              icon: const Icon(Icons.add_circle_outline),
              onPressed: minutes < MorningCheck.maximumMinutes
                  ? () => onChanged(minutes + MorningCheck.stepMinutes)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
