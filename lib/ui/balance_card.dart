import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import 'components.dart';
import 'kpi_ring.dart';
import 'liquid.dart';
import 'symbols.dart';

const _barHeight = 20.0;
const _postHeight = 34.0;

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
      const Divider(height: LiquidSpacing.l, thickness: 0.5, indent: LiquidSpacing.s, endIndent: LiquidSpacing.s),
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
    final bar = Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: (_postHeight - _barHeight) / 2),
        child: BalanceBar(
          fraction: kpi.fraction,
          secondary: kpi.secondaryFraction,
          color: kpiColor(kpi.status),
          growsLeft: growsLeft,
        ),
      ),
    );
    const gap = SizedBox(width: LiquidSpacing.xs);
    final pivot = _HalfPivot(growsLeft: growsLeft);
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
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: growsLeft ? [bar, gap, pivot] : [pivot, gap, bar],
            ),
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

class _HalfPivot extends StatelessWidget {
  const _HalfPivot({required this.growsLeft});

  final bool growsLeft;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 1,
            height: _postHeight,
            child: ColoredBox(color: colors.onSurface),
          ),
          Align(
            widthFactor: 1 / 7,
            alignment: growsLeft ? Alignment.centerRight : Alignment.centerLeft,
            child: CustomPaint(
              size: const Size(7, 9),
              painter: _HalfTrianglePainter(color: colors.onSurfaceVariant, growsLeft: growsLeft),
            ),
          ),
        ],
      ),
    );
  }
}

class _HalfTrianglePainter extends CustomPainter {
  _HalfTrianglePainter({required this.color, required this.growsLeft});

  final Color color;
  final bool growsLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final inner = growsLeft ? size.width : 0.0;
    final outer = growsLeft ? 0.0 : size.width;
    final path = Path()
      ..moveTo(inner, 0)
      ..lineTo(outer, size.height)
      ..lineTo(inner, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_HalfTrianglePainter old) => old.color != color || old.growsLeft != growsLeft;
}

class _SleepRow extends StatelessWidget {
  const _SleepRow({required this.kpi});

  final Kpi kpi;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(LiquidSpacing.s),
    child: Row(
      spacing: LiquidSpacing.m,
      children: [
        Icon(AppSymbols.of('bed.double.fill'), size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
        Expanded(
          flex: 3,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: LiquidSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  WholeWordsText(kpi.title, style: _titleStyle(context)),
                  SizedBox(
                    width: 72,
                    child: BalanceBar(fraction: kpi.fraction, color: kpiColor(kpi.status), height: 6),
                  ),
                ],
              ),
              WholeWordsText(kpi.caption, style: _captionStyle(context)),
            ],
          ),
        ),
        Expanded(
          flex: 2,
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(kpi.value, style: _valueStyle(context, kpi, 20)),
            ),
          ),
        ),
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
    this.height = _barHeight,
  });

  final double fraction;
  final double? secondary;
  final Color color;
  final bool growsLeft;
  final double height;

  static const _ends = BorderRadius.all(Radius.circular(LiquidRadii.pill));

  BoxDecoration _planned(BuildContext context) => Theme.of(context).brightness == Brightness.dark
      ? BoxDecoration(
          color: color.withValues(alpha: 0.12),
          border: Border.all(color: color, width: 2),
          borderRadius: _ends,
        )
      : BoxDecoration(color: color.withValues(alpha: 0.35), borderRadius: _ends);

  Widget _fill(BuildContext context, String name, double share, BoxDecoration decoration) =>
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: share.clamp(0, 1)),
        duration: LiquidMotion.of(context, LiquidMotion.slow),
        curve: LiquidMotion.settle,
        builder: (context, value, _) => FractionallySizedBox(
          key: ValueKey(name),
          widthFactor: value.clamp(0, 1),
          heightFactor: 1,
          child: value > 0 ? DecoratedBox(decoration: decoration) : null,
        ),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(color: LiquidTheme.of(context).track, borderRadius: _ends),
      child: Stack(
        fit: StackFit.expand,
        children: [
          for (final (name, share, decoration) in [
            if (secondary case final planned?) ('planned', planned, _planned(context)),
            ('done', fraction, BoxDecoration(color: color, borderRadius: _ends)),
          ])
            Align(
              alignment: growsLeft ? Alignment.centerRight : Alignment.centerLeft,
              child: _fill(context, name, share, decoration),
            ),
        ],
      ),
    ),
  );
}
