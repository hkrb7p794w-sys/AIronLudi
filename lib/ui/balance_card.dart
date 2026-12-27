import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'components.dart';
import 'kpi_ring.dart';
import 'liquid.dart';
import 'symbols.dart';

class BalanceCard extends StatelessWidget {
  const BalanceCard({
    super.key,
    required this.sleep,
    required this.recovery,
    required this.strain,
    this.onSleep,
    this.onRecovery,
    this.onStrain,
  });

  final Kpi sleep;
  final Kpi recovery;
  final Kpi strain;
  final VoidCallback? onSleep;
  final VoidCallback? onRecovery;
  final VoidCallback? onStrain;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _TapArea(
              kpi: recovery,
              onTap: onRecovery,
              child: _BalanceSide(kpi: recovery, growsLeft: true),
            ),
          ),
          Expanded(
            child: _TapArea(
              kpi: strain,
              onTap: onStrain,
              child: _BalanceSide(kpi: strain, growsLeft: false),
            ),
          ),
        ],
      ),
      const Divider(height: LiquidSpacing.l, thickness: 0.5),
      _TapArea(
        kpi: sleep,
        onTap: onSleep,
        child: _SleepRow(kpi: sleep),
      ),
    ],
  );
}

class _TapArea extends StatelessWidget {
  const _TapArea({required this.kpi, required this.onTap, required this.child});

  final Kpi kpi;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: '${kpi.title}: ${kpi.value}, ${kpi.caption}',
    onTap: onTap,
    excludeSemantics: true,
    child: LiquidPressable(
      child: InkWell(
        borderRadius: LiquidRadii.innerAll,
        onTap: onTap,
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 44), child: child),
      ),
    ),
  );
}

TextStyle _valueStyle(BuildContext context, Kpi kpi, double size) => LiquidText.kpi(context, size: size).copyWith(
  color: switch (kpi.valueStatus) {
    null => KpiRing.textColor(context, kpi.status),
    KpiStatus.unknown => Theme.of(context).colorScheme.onSurface,
    final status => KpiRing.textColor(context, status),
  },
);

TextStyle _titleStyle(BuildContext context) => LiquidText.label(context).copyWith(fontWeight: FontWeight.w600);

TextStyle? _captionStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
}

class _BalanceSide extends StatelessWidget {
  const _BalanceSide({required this.kpi, required this.growsLeft});

  final Kpi kpi;
  final bool growsLeft;

  @override
  Widget build(BuildContext context) {
    final alignment = growsLeft ? Alignment.centerLeft : Alignment.centerRight;
    const textPadding = EdgeInsets.symmetric(horizontal: LiquidSpacing.s);
    final centerMark = SizedBox(
      width: 1.5,
      height: 22,
      child: ColoredBox(color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
    final bar = Expanded(
      child: BalanceBar(
        fraction: kpi.fraction,
        secondary: kpi.secondaryFraction,
        color: kpiColor(kpi.status),
        growsLeft: growsLeft,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LiquidSpacing.s),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Padding(
            padding: textPadding,
            child: _FittedLine(kpi.title, style: _titleStyle(context), alignment: alignment),
          ),
          Padding(
            padding: textPadding,
            child: _FittedLine(kpi.value, style: _valueStyle(context, kpi, 30), alignment: alignment),
          ),
          Padding(
            padding: growsLeft
                ? const EdgeInsets.only(left: LiquidSpacing.s)
                : const EdgeInsets.only(right: LiquidSpacing.s),
            child: Row(children: growsLeft ? [bar, centerMark] : [centerMark, bar]),
          ),
          Padding(
            padding: textPadding,
            child: DefaultTextStyle.merge(
              textAlign: growsLeft ? TextAlign.start : TextAlign.end,
              child: Align(
                alignment: alignment,
                child: WholeWordsText(kpi.caption, style: _captionStyle(context)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FittedLine extends StatelessWidget {
  const _FittedLine(this.text, {required this.style, required this.alignment});

  final String text;
  final TextStyle style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: alignment,
    children: [
      Text('', style: style),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, maxLines: 1, softWrap: false, style: style),
      ),
    ],
  );
}

class _SleepRow extends StatelessWidget {
  const _SleepRow({required this.kpi});

  final Kpi kpi;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(LiquidSpacing.s),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Row(
          spacing: LiquidSpacing.m,
          children: [
            Icon(AppSymbols.of('bed.double.fill'), size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WholeWordsText(kpi.title, style: _titleStyle(context)),
                  WholeWordsText(kpi.caption, style: _captionStyle(context)),
                ],
              ),
            ),
            Text(kpi.value, style: _valueStyle(context, kpi, 24)),
          ],
        ),
        BalanceBar(fraction: kpi.fraction, color: kpiColor(kpi.status), height: 6, isHalf: false),
      ],
    ),
  );
}

class BalanceBar extends StatelessWidget {
  const BalanceBar({
    super.key,
    required this.fraction,
    required this.color,
    this.secondary,
    this.growsLeft = false,
    this.height = 14,
    this.isHalf = true,
  });

  final double fraction;
  final double? secondary;
  final Color color;
  final bool growsLeft;
  final double height;
  final bool isHalf;

  BorderRadius get _outerEnd {
    const end = Radius.circular(LiquidRadii.pill);
    if (!isHalf) return const BorderRadius.all(end);
    return growsLeft ? const BorderRadius.horizontal(left: end) : const BorderRadius.horizontal(right: end);
  }

  Widget _fill(BuildContext context, String name, double share, Color fill) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: share.clamp(0, 1)),
    duration: LiquidMotion.of(context, LiquidMotion.slow),
    curve: LiquidMotion.settle,
    builder: (context, value, _) => FractionallySizedBox(
      key: ValueKey(name),
      widthFactor: value.clamp(0, 1),
      heightFactor: 1,
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: _outerEnd),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(color: LiquidTheme.of(context).track, borderRadius: _outerEnd),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final (name, share, fill) in [
            if (secondary case final planned?) ('planned', planned, color.withValues(alpha: 0.35)),
            ('done', fraction, color),
          ])
            Align(
              alignment: growsLeft ? Alignment.centerRight : Alignment.centerLeft,
              child: _fill(context, name, share, fill),
            ),
        ],
      ),
    ),
  );
}
