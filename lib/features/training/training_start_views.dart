import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/wide_layout.dart';

bool _isCramped(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) > 1.4 && MediaQuery.sizeOf(context).width < WideLayout.tabletSide;

class StartSection extends StatelessWidget {
  const StartSection({super.key, required this.children});

  final List<StartSurface> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 14, LiquidSpacing.page, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 18, right: 18, bottom: 8),
          child: Text(tr('STARTEN'), style: LiquidText.sectionHeader(context)),
        ),
        IntrinsicHeight(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [for (final child in children) Expanded(child: child)],
          ),
        ),
      ],
    ),
  );
}

class StartSurface extends StatelessWidget {
  const StartSurface({
    super.key,
    required this.title,
    required this.symbol,
    required this.color,
    required this.description,
    required this.onTap,
    this.status,
  });

  final String title;
  final String symbol;
  final Color color;
  final String description;
  final VoidCallback onTap;
  final String? status;

  static const double minHeight = 64;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final stacked = _isCramped(context);
    final icon = SportIcon(symbol: symbol, color: color, size: 40);
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: LiquidSpacing.s,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (status case final status?)
              Text(status, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurface)),
          ],
        ),
        Text(description, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
      ],
    );
    return Semantics(
      button: true,
      label: [title, ?status, description].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: LiquidCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.l, vertical: LiquidSpacing.m),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: LiquidSpacing.s,
                    children: [icon, texts],
                  )
                : Row(
                    spacing: LiquidSpacing.m,
                    children: [
                      icon,
                      Expanded(child: texts),
                      const DisclosureChevron(),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

ListTile areaTile(
  BuildContext context, {
  required String title,
  required String symbol,
  required Color color,
  required String caption,
  required VoidCallback onTap,
  String? value,
}) => ListTile(
  leading: _isCramped(context) ? null : SportIcon(symbol: symbol, color: color),
  title: Text(title),
  subtitle: value == null
      ? Text(caption)
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
            Text(caption),
          ],
        ),
  trailing: _isCramped(context) ? null : const DisclosureChevron(),
  onTap: onTap,
);
