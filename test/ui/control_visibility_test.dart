import 'dart:async';

import 'package:aironludi/app/theme.dart';
import 'package:aironludi/features/activities/activity_parts.dart';
import 'package:aironludi/features/onboarding/schedule_editor.dart';
import 'package:aironludi/features/today/now_views.dart';
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/kpi_ring.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/sport_style.dart';
import 'package:aironludi/ui/tokens.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _themes = {
  'hell': AppTheme.light(),
  'dunkel': AppTheme.dark(),
  'Athletisch': AppTheme.dark(AppDesign.athletic),
  'Ausdauer': AppTheme.dark(AppDesign.endurance),
};

Color _card(ThemeData theme) {
  final liquid = theme.extension<LiquidTheme>()!;
  return Color.alphaBlend(liquid.glassFill, liquid.base);
}

Future<void> _show(WidgetTester tester, ThemeData theme, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: theme,
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectReadableTexts(WidgetTester tester, ThemeData theme, String reason) {
  final card = _card(theme);
  for (final element in find.byType(RichText).evaluate()) {
    final text = element.widget as RichText;
    final label = text.text.toPlainText();
    final color = text.text.style!.color!;
    var ground = card;
    element.visitAncestorElements((ancestor) {
      final fill = switch (ancestor.widget) {
        DecoratedBox(decoration: BoxDecoration(:final color?)) when color.a < 0.5 => color,
        _ => null,
      };
      if (fill != null) ground = Color.alphaBlend(fill, card);
      return fill == null;
    });
    final shown = Color.alphaBlend(color, ground);
    final contrast = AppColors.contrast(shown, ground);
    expect(contrast, greaterThanOrEqualTo(4.5), reason: '$reason: $label');
  }
}

void main() {
  for (final MapEntry(key: name, value: theme) in _themes.entries) {
    testWidgets('Textrollen auf Karte und Abzeichen ab 4,5 : 1: $name', (tester) async {
      await _show(tester, theme, const SizedBox());
      final colors = AppColors.of(tester.element(find.byType(Scaffold)));
      final card = _card(theme);
      for (final (fill, text) in [
        (colors.good, colors.goodText),
        (colors.caution, colors.cautionText),
        (colors.alert, colors.alertText),
      ]) {
        final badge = Color.alphaBlend(fill.withValues(alpha: AppColors.badgeTint), card);
        expect(AppColors.contrast(text, card), greaterThanOrEqualTo(4.5));
        expect(AppColors.contrast(text, badge), greaterThanOrEqualTo(4.5));
      }
    });

    testWidgets('Abzeichen in jeder Farbe lesbar: $name', (tester) async {
      await _show(tester, theme, const SizedBox());
      final colors = AppColors.of(tester.element(find.byType(Scaffold)));
      final all = [
        colors.good,
        colors.caution,
        colors.alert,
        theme.colorScheme.primary,
        AppPalette.pink,
        AppPalette.teal,
        for (final sport in TrainingSport.values) sport.color,
      ];
      await _show(
        tester,
        theme,
        ListView(
          children: [
            Wrap(
              children: [
                for (final (index, color) in all.indexed) ...[
                  CoachChip(text: 'Coach $index', color: color),
                  AppChip(text: 'App $index', color: color),
                ],
                for (final status in SessionStatus.values) SessionStatusBadge(status: status),
                for (final kind in SessionKind.values)
                  FeedBadges(sources: ActivitySource.values, intensity: kind, parallel: true),
              ],
            ),
          ],
        ),
      );
      _expectReadableTexts(tester, theme, name);
    });

    testWidgets('Einheiten im Wochenplan lesbar: $name', (tester) async {
      await _show(
        tester,
        theme,
        ListView(
          children: [
            ScheduleEditor(
              schedule: WeekSchedule().withSlots([
                for (final sport in TrainingSport.values) SessionSlot(sport, SessionIntensity.easy),
              ], Weekday.monday),
              sports: TrainingSport.values,
              onChanged: (_) {},
            ),
          ],
        ),
      );
      final chips = find.byWidgetPredicate((widget) => widget is PopupMenuButton && widget.icon == null);
      expect(chips, findsNWidgets(TrainingSport.values.length));
      for (final sport in TrainingSport.values) {
        final label = SessionSlot(sport, SessionIntensity.easy).chipLabel;
        final color = tester.widget<Text>(find.text(label)).style!.color!;
        final card = _card(theme);
        final ground = Color.alphaBlend(sport.color.withValues(alpha: AppColors.badgeTint), card);
        expect(AppColors.contrast(color, ground), greaterThanOrEqualTo(4.5), reason: label);
      }
    });

    testWidgets('Gewähltes Segment hebt sich ab, Text bleibt lesbar: $name', (tester) async {
      await _show(tester, theme, const SizedBox());
      final style = theme.segmentedButtonTheme.style!;
      final card = _card(theme);
      final track = Color.alphaBlend(style.backgroundColor!.resolve({})!, card);
      final selected = Color.alphaBlend(style.backgroundColor!.resolve({WidgetState.selected})!, card);
      final side = style.side!.resolve({})!;
      final edge = Color.alphaBlend(side.color, card);
      expect(side.style, BorderStyle.solid);
      final text = style.foregroundColor!.resolve({})!;
      expect(AppColors.contrast(selected, track), greaterThan(1.3));
      expect(AppColors.contrast(edge, card), greaterThan(1.5));
      expect(AppColors.contrast(text, track), greaterThanOrEqualTo(4.5));
      expect(AppColors.contrast(text, selected), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('Der Rand ändert die Höhe der Segmente nicht', (tester) async {
    Widget segments(ButtonStyle? style) => Center(
      child: SegmentedButton<int>(
        style: style,
        segments: const [
          ButtonSegment(value: 1, label: Text('Eins')),
          ButtonSegment(value: 2, label: Text('Zwei')),
        ],
        selected: const {1},
        onSelectionChanged: (_) {},
      ),
    );
    await _show(tester, AppTheme.light(), segments(null));
    final withEdge = tester.getSize(find.byType(SegmentedButton<int>));
    await _show(tester, AppTheme.light(), segments(SegmentedButton.styleFrom(side: BorderSide.none)));
    expect(withEdge, tester.getSize(find.byType(SegmentedButton<int>)));
    expect(withEdge.height, 44);
  });

  testWidgets('Nicht gewählte Chips: Fläche auf Karten, auf der Seite wie im Theme', (tester) async {
    for (final MapEntry(key: name, value: theme) in _themes.entries) {
      ChoiceChip chip(String label) => ChoiceChip(label: Text(label), selected: false, onSelected: (_) {});
      await _show(
        tester,
        theme,
        Column(
          children: [
            chip('Seite'),
            FormSection(children: [chip('Karte')]),
          ],
        ),
      );
      Color fill(String label) => ChipTheme.of(tester.element(find.text(label))).backgroundColor!;
      final card = _card(theme);
      expect(fill('Seite'), theme.chipTheme.backgroundColor, reason: name);
      final open = Color.alphaBlend(fill('Karte'), card);
      final chosen = Color.alphaBlend(theme.chipTheme.selectedColor!, card);
      expect(AppColors.contrast(open, card), greaterThan(1.15), reason: name);
      expect(AppColors.contrast(theme.colorScheme.onSurface, chosen), greaterThanOrEqualTo(4.5), reason: name);
    }
  });

  testWidgets('Nicht gewählte Chips haben auch auf Sheets und Dialogen eine Fläche', (tester) async {
    for (final MapEntry(key: name, value: theme) in _themes.entries) {
      final chip = ChoiceChip(label: const Text('Offen'), selected: false, onSelected: (_) {});
      for (final (ground, open) in [
        (
          theme.bottomSheetTheme.backgroundColor!,
          (BuildContext context) => showModalBottomSheet<void>(context: context, builder: (_) => chip),
        ),
        (
          theme.dialogTheme.backgroundColor!,
          (BuildContext context) => showDialog<void>(
            context: context,
            builder: (_) => AlertDialog(content: chip),
          ),
        ),
      ]) {
        await _show(tester, theme, const Text('Seite'));
        unawaited(open(tester.element(find.text('Seite'))));
        await tester.pumpAndSettle();
        final fill = ChipTheme.of(tester.element(find.text('Offen'))).backgroundColor!;
        final opaque = ground.withValues(alpha: 1);
        expect(AppColors.contrast(Color.alphaBlend(fill, opaque), opaque), greaterThan(1.15), reason: name);
      }
    }
  });

  testWidgets('Fortschrittsbalken füllt die Breite auch in einer Spalte mit start und bei 0', (tester) async {
    for (final value in [0.0, 0.3, 1.0]) {
      await _show(
        tester,
        AppTheme.light(),
        Center(
          child: SizedBox(
            width: 200,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [LiquidProgressBar(value: value)],
            ),
          ),
        ),
      );
      final boxes = find.descendant(of: find.byType(LiquidProgressBar), matching: find.byType(DecoratedBox));
      expect(tester.getSize(boxes.first).width, 200, reason: '$value');
      expect(tester.getSize(boxes.last).width, closeTo(200 * value, 0.1), reason: '$value');
    }
  });

  testWidgets('Wert im Ring lesbar, hell und dunkel', (tester) async {
    for (final MapEntry(key: name, value: theme) in _themes.entries) {
      for (final status in KpiStatus.values.where((status) => status != KpiStatus.unknown)) {
        final kpi = Kpi(title: 'Schlaf', value: '68', caption: '6,2 h', fraction: 0.68, status: status);
        await _show(tester, theme, KpiRing(kpi: kpi));
        final color = tester.widget<Text>(find.text('68')).style!.color!;
        expect(AppColors.contrast(color, _card(theme)), greaterThanOrEqualTo(4.5), reason: '$name $status');
      }
    }
  });
}
