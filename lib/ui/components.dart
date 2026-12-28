import 'dart:async';
import 'dart:math' as math;

import 'package:coach_core/coach_core.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'liquid.dart';
import 'symbols.dart';
import 'tokens.dart';

/// Symbol in einer farbigen, abgerundeten Fläche (wie in den Einstellungen von iOS).
class SportIcon extends StatelessWidget {
  const SportIcon({super.key, required this.symbol, required this.color, this.size = 32});

  final String symbol;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: LiquidGradients.of(color).take(2).toList(),
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.3), blurRadius: size * 0.35, offset: Offset(0, size * 0.1)),
        ],
      ),
      child: Icon(AppSymbols.of(symbol), color: Colors.white, size: size * 0.55),
    ),
  );
}

/// Große, gut tippbare Auswahlkarte.
class SelectionCard extends StatelessWidget {
  const SelectionCard({
    super.key,
    required this.title,
    this.detail,
    required this.symbol,
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  final String title;
  final String? detail;
  final String symbol;
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      selected: isSelected,
      button: true,
      child: LiquidPressable(
        child: AnimatedContainer(
          duration: LiquidMotion.of(context, LiquidMotion.medium),
          curve: LiquidMotion.settle,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(LiquidRadii.card - 4),
            border: Border.all(color: isSelected ? scheme.primary : Colors.transparent, width: 2),
            boxShadow: isSelected
                ? [BoxShadow(color: scheme.primary.withValues(alpha: 0.25), blurRadius: 18, spreadRadius: -4)]
                : const [],
          ),
          child: LiquidSurface(
            radius: LiquidRadii.card - 6,
            shadow: false,
            tint: isSelected ? scheme.primary : null,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(LiquidRadii.card - 6),
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTap();
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        if (!hasLargeText(context)) ...[
                          SportIcon(symbol: symbol, color: color, size: 40),
                          const SizedBox(width: 14),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: text.titleMedium),
                              if (detail case final detail?)
                                Text(detail, style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        AnimatedSwitcher(
                          duration: LiquidMotion.of(context, LiquidMotion.quick),
                          transitionBuilder: (child, animation) => ScaleTransition(scale: animation, child: child),
                          child: Icon(
                            isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                            key: ValueKey(isSelected),
                            color: isSelected ? scheme.primary : scheme.outline,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mehrfachauswahl als Chips, die umbrechen.
class FlowChips<T> extends StatelessWidget {
  const FlowChips({
    super.key,
    required this.items,
    required this.label,
    required this.isSelected,
    required this.onToggle,
  });

  final List<T> items;
  final String Function(T item) label;
  final bool Function(T item) isSelected;
  final void Function(T item) onToggle;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final item in items)
        FilterChip(
          label: Text(label(item)),
          selected: isSelected(item),
          showCheckmark: false,
          onSelected: (_) => onToggle(item),
        ),
    ],
  );
}

/// Kleine farbige Marke („Heute“, „Praxisregel“).
class AppChip extends StatelessWidget {
  const AppChip({super.key, required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(LiquidRadii.pill),
      border: Border.all(color: color.withValues(alpha: 0.22), width: 0.5),
    ),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall
          ?.copyWith(color: AppColors.textOn(context, color), fontWeight: FontWeight.w600),
    ),
  );
}

/// Zeile mit Symbol am Anfang, die kein [ListTile] ist (z. B. [ErrorNotice]): die Trennlinie im [FormSection] beginnt
/// hinter dem Symbol.
abstract interface class LeadingFormRow {}

InputDecoration appFieldDecoration(
  BuildContext context, {
  String? hintText,
  String? labelText,
  Widget? prefixIcon,
  Widget? suffixIcon,
  int? hintMaxLines,
  bool alignLabelWithHint = false,
  double radius = LiquidRadii.inner,
}) {
  final scheme = Theme.of(context).colorScheme;
  OutlineInputBorder border([BorderSide side = BorderSide.none]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: side);
  return InputDecoration(
    hintText: hintText,
    labelText: labelText,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    hintMaxLines: hintMaxLines,
    alignLabelWithHint: alignLabelWithHint,
    isDense: true,
    filled: true,
    fillColor: scheme.surfaceContainerHighest,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    border: border(),
    enabledBorder: border(),
    disabledBorder: border(),
    focusedBorder: border(BorderSide(color: scheme.primary, width: 2)),
  );
}

class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    required this.hint,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.enabled = true,
    this.autocorrect = true,
    this.keyboardType,
    this.hintMaxLines,
    this.prefixIcon = const Icon(Icons.search),
    this.suffix,
    this.clearTooltip,
  });

  final String hint;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool enabled;
  final bool autocorrect;
  final TextInputType? keyboardType;
  final int? hintMaxLines;
  final Widget prefixIcon;

  final Widget? suffix;
  final String? clearTooltip;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  TextEditingController? _own;

  TextEditingController get _controller => widget.controller ?? (_own ??= TextEditingController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged?.call('');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) => TextField(
      controller: _controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      autocorrect: widget.autocorrect,
      keyboardType: widget.keyboardType,
      textInputAction: TextInputAction.search,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      decoration: appFieldDecoration(
        context,
        hintText: widget.hint,
        hintMaxLines: widget.hintMaxLines,
        radius: LiquidRadii.pill,
        prefixIcon: widget.prefixIcon,
        suffixIcon:
            widget.suffix ??
            (_controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: widget.clearTooltip ?? tr('Suche leeren'),
                    icon: const Icon(Icons.cancel),
                    onPressed: _clear,
                  )),
      ),
    ),
  );
}

Future<T?> showTextDialog<T>(
  BuildContext context, {
  required String title,
  String initial = '',
  required Widget Function(BuildContext dialog, TextEditingController controller) content,
  required List<Widget> Function(BuildContext dialog, TextEditingController controller) actions,
}) => showDialog<T>(
  context: context,
  builder: (_) => _TextDialog(
    initial: initial,
    builder: (dialog, controller) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: content(dialog, controller),
      actions: actions(dialog, controller),
    ),
  ),
);

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.initial, required this.builder});

  final String initial;
  final Widget Function(BuildContext dialog, TextEditingController controller) builder;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}

double searchRowHeight(BuildContext context) => math.max(56, MediaQuery.textScalerOf(context).scale(17) * 1.25 + 32);

class SearchRow extends StatelessWidget implements PreferredSizeWidget {
  const SearchRow({super.key, required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Center(child: child),
  );
}

ButtonStyle filledIconButtonStyle(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return IconButton.styleFrom(
    backgroundColor: Theme.of(context).filledButtonTheme.style?.backgroundColor?.resolve({}) ?? scheme.primary,
    foregroundColor: scheme.onPrimary,
    disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.38),
  );
}

/// Gruppierter Abschnitt wie `Section` in einem `Form`: Überschrift, Inhalt auf einer Glasfläche ([LiquidSurface]) mit
/// Trennlinien zwischen den Zeilen (eingerückt bis zum Text, wie bei iOS), Fußnote.
class FormSection extends StatelessWidget {
  const FormSection({super.key, this.header, this.footer, required this.children});

  final String? header;
  final String? footer;
  final List<Widget> children;

  /// Einzug der Trennlinie: bis zum Text, bei Zeilen mit Symbol hinter das Symbol.
  static double _indent(Widget child) {
    final hasLeading = switch (child) {
      ListTile(:final leading) => leading != null,
      SwitchListTile(:final secondary) => secondary != null,
      CheckboxListTile(:final secondary) => secondary != null,
      RadioListTile(:final secondary) => secondary != null,
      LeadingFormRow() => true,
      _ => false,
    };
    return hasLeading ? 58 : 16;
  }

  /// Trennlinie zwischen zwei Zeilen, für Bausteine mit mehreren Zeilen (bis zum Text bzw. hinter das Symbol).
  static Widget rowDivider({bool leading = false}) => Divider(indent: leading ? 58 : 16, height: 0.5, thickness: 0.5);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
      height: 1.35,
    );
    final rows = [
      for (final (index, child) in children.indexed) ...[
        if (index > 0) Divider(indent: _indent(child), height: 0.5, thickness: 0.5),
        child,
      ],
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(LiquidSpacing.page, 14, LiquidSpacing.page, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header case final header?)
            Padding(
              padding: const EdgeInsets.only(left: 18, right: 18, bottom: 8),
              child: hasLargeText(context)
                  ? WholeWordsText(header.toUpperCase(), style: LiquidText.sectionHeader(context))
                  : Text(header.toUpperCase(), style: LiquidText.sectionHeader(context)),
            ),
          if (children.isNotEmpty)
            LiquidSurface(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
            ),
          if (footer case final footer?)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
              child: Text(footer, style: muted),
            ),
        ],
      ),
    );
  }
}

/// Grauer Pfeil am Zeilenende (`NavigationLink`).
class DisclosureChevron extends StatelessWidget {
  const DisclosureChevron({super.key});

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.chevron_forward,
    size: 17,
    color: Theme.of(context).brightness == Brightness.dark ? const Color(0x4DEBEBF5) : const Color(0x4D3C3C43),
  );
}

/// Ab hier passen zwei Spalten mit deutschen Wörtern nicht mehr nebeneinander (iOS: Bedienungshilfen-Größen).
bool hasLargeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 15;

/// Zeile mit Titel und Wert (wie `LabeledContent`).
class LabeledRow extends StatelessWidget {
  const LabeledRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    // Große Schrift: untereinander. Nebeneinander bricht das Wort, und mehrzeilige Werte ragen aus der Zeile.
    if (hasLargeText(context)) {
      return ListTile(
        title: Text(label),
        subtitle: Text(value, style: Theme.of(context).textTheme.bodyLarge?.merge(style)),
      );
    }
    return ListTile(
      title: Text(label),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.55),
        child: Text(value, textAlign: TextAlign.end, style: style),
      ),
    );
  }
}

/// Zeile mit einem breiten Knopf, Menü oder Status rechts. Bei großer Schrift rückt er unter den Text, sonst bliebe für den Titel nur
/// eine Spalte mit einzelnen Buchstaben.
class StackingTile extends StatelessWidget {
  const StackingTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    required this.trailing,
    this.onTap,
    this.stacked,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget trailing;
  final VoidCallback? onTap;
  final bool? stacked;

  @override
  Widget build(BuildContext context) => stacked ?? hasLargeText(context)
      ? ListTile(
          leading: leading,
          title: title,
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [?subtitle, trailing]),
          onTap: onTap,
        )
      : ListTile(leading: leading, title: title, subtitle: subtitle, trailing: trailing, onTap: onTap);
}

/// Auswahl wie ein iOS-`Picker` im Menüstil: Titel links, gewählter Wert rechts, Erklärung in voller Breite darunter.
/// Antippen öffnet das Menü an der Zeile. Statt `DropdownButton` als `trailing`, das Titel und Erklärung auf eine
/// schmale Spalte zusammendrückt.
class MenuPickerTile<T extends Object> extends StatelessWidget {
  const MenuPickerTile({
    super.key,
    required this.title,
    required this.value,
    required this.values,
    required this.label,
    required this.onChanged,
    this.detail,
  });

  final String title;
  final T value;
  final List<T> values;
  final String Function(T value) label;
  final ValueChanged<T> onChanged;

  /// Erklärung zum gewählten Wert.
  final String? detail;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final topRight = box.localToGlobal(box.size.topRight(Offset.zero), ancestor: overlay);
    final picked = await showMenu<T>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(topRight.dx, topRight.dy, 0, box.size.height),
        Offset.zero & overlay.size,
      ),
      initialValue: value,
      items: [
        for (final item in values)
          CheckedPopupMenuItem<T>(value: item, checked: item == value, child: Text(label(item))),
      ],
    );
    if (picked != null && picked != value) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context);
      final rowStyle = theme.textTheme.bodyLarge;
      final rowWidth = constraints.maxWidth - 2 * _tilePadding;
      final text = label(value);
      final valueRoom = rowWidth - 2 * _gap - _iconSize - widestWordWidth(context, title, rowStyle);
      final valueWord = widestWordWidth(context, text, rowStyle);
      return hasLargeText(context) || valueWord + 1 > valueRoom
          ? _stacked(context, text)
          : _sideBySide(context, text, math.max(valueWord + 1, math.min(valueRoom, rowWidth * 0.55)));
    },
  );

  static const _tilePadding = 16.0;
  static const _gap = 8.0;
  static const _iconSize = 18.0;

  Widget _arrow(BuildContext context) =>
      Icon(Icons.unfold_more, size: _iconSize, color: Theme.of(context).colorScheme.primary);

  Widget _stacked(BuildContext context, String text) {
    final theme = Theme.of(context);
    return ListTile(
      title: WholeWordsText(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            spacing: _gap,
            children: [
              Flexible(
                child: Text(text, style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.primary)),
              ),
              _arrow(context),
            ],
          ),
          if (detail case final detail?) Text(detail),
        ],
      ),
      onTap: () => unawaited(_open(context)),
    );
  }

  Widget _sideBySide(BuildContext context, String text, double valueWidth) => ListTile(
    title: Row(
      spacing: _gap,
      children: [
        Expanded(child: Text(title)),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: valueWidth),
          child: Text(
            text,
            textAlign: TextAlign.end,
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
        ),
        _arrow(context),
      ],
    ),
    subtitle: switch (detail) {
      final detail? => Text(detail),
      null => null,
    },
    onTap: () => unawaited(_open(context)),
  );
}

/// Zahlenfeld mit deutscher Tastatur (Komma).
class NumberField extends StatelessWidget {
  const NumberField({super.key, required this.label, required this.controller, this.decimal = true});

  final String label;
  final TextEditingController controller;
  final bool decimal;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(labelText: label, border: InputBorder.none),
    ),
  );
}

class MarkedInputNote extends StatelessWidget {
  const MarkedInputNote({super.key});

  @override
  Widget build(BuildContext context) => Text(
    tr('Bitte prüfe die markierte Eingabe.'),
    textAlign: TextAlign.center,
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  );
}

/// Liest eine Zahl mit Komma oder Punkt.
double? parseNumber(String text) => GermanFormat.parse(text);

/// Text-Knopf links in der Navigationsleiste („Abbrechen“, mit `leadingWidth: 100`): wird bei großer Schrift leicht
/// kleiner, statt mitten im Wort umzubrechen („Abbrec|hen“).
class BarTextButton extends StatelessWidget {
  const BarTextButton(this.label, {super.key, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(onPressed: onPressed, child: CompactText(label));
}

/// Eine Zeile an einer Stelle mit fester Größe (Leiste, Ring, Knopfreihe): Wächst mit der Schriftgröße des Systems nur bis
/// [maxScale] und wird bei Platzmangel kleiner statt abgeschnitten. Fließtext nimmt weiter `Text`.
class CompactText extends StatelessWidget {
  const CompactText(this.text, {super.key, this.style, this.maxScale = 1.3});

  final String text;
  final TextStyle? style;
  final double maxScale;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: maxScale,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(text, maxLines: 1, softWrap: false, style: style),
    ),
  );
}

double textWidth(BuildContext context, String text, TextStyle? style, {TextScaler? scaler}) {
  final resolved = DefaultTextStyle.of(context).style.merge(style);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: MediaQuery.boldTextOf(context) ? resolved.merge(const TextStyle(fontWeight: FontWeight.bold)) : resolved,
    ),
    textDirection: Directionality.of(context),
    textScaler: scaler ?? MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

final _wordBreak = RegExp(r' |(?<=\p{L}-)(?=\p{L})', unicode: true);

double widestWordWidth(BuildContext context, String text, TextStyle? style, {TextScaler? scaler}) =>
    text.split(_wordBreak).map((word) => textWidth(context, word, style, scaler: scaler)).reduce(math.max);

class WholeWordsText extends StatelessWidget {
  const WholeWordsText(this.text, {super.key, this.style});

  static const minFontSize = 12.0;

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        Text(text, style: style, textScaler: scalerFor(context, text, style, constraints.maxWidth)),
  );

  static TextScaler scalerForAll(BuildContext context, List<(String, TextStyle?)> texts, double maxWidth) => texts
      .map((text) => scalerFor(context, text.$1, text.$2, maxWidth))
      .reduce((a, b) => a.scale(100) <= b.scale(100) ? a : b);

  static TextScaler scalerFor(BuildContext context, String text, TextStyle? style, double maxWidth) {
    final fontSize = DefaultTextStyle.of(context).style.merge(style).fontSize ?? 14;
    final preferred = MediaQuery.textScalerOf(context);
    final full = preferred.scale(fontSize);
    final floor = math.min(full, minFontSize);
    var size = full;
    while (size > floor &&
        widestWordWidth(context, text, style, scaler: TextScaler.linear(size / fontSize)) > maxWidth) {
      size = math.max(floor, size * 0.95);
    }
    return size == full ? preferred : TextScaler.linear(size / fontSize);
  }
}

/// Beschriftung in einem `SegmentedButton`. iOS vergrößert Umschalter gar nicht; hier wachsen alle Felder gleich wenig mit.
class SegmentLabel extends StatelessWidget {
  const SegmentLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => CompactText(text, maxScale: 1.15);
}

/// Leerer Zustand in der Mitte der Seite; reicht der Platz nicht (große Schrift, kleines Gerät), lässt er sich rollen.
class CenteredScroll extends StatelessWidget {
  const CenteredScroll({super.key, this.padding = const EdgeInsets.all(24), required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: constraints.hasBoundedHeight ? math.max(0, constraints.maxHeight - padding.vertical) : 0,
        ),
        child: Center(child: child),
      ),
    ),
  );
}
