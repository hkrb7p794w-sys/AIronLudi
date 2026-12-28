import 'package:aironludi/ui/balance_card.dart';
import 'package:aironludi/ui/kpi_ring.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:aironludi/ui/tokens.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _sleep = Kpi(title: 'Schlaf', value: '82', caption: '7,4 h', fraction: 0.82, status: KpiStatus.good);
const _recovery = Kpi(title: 'Erholung', value: '50 %', caption: 'mittel', fraction: 0.5, status: KpiStatus.moderate);
const _strain = Kpi(
  title: 'Belastung',
  value: '25',
  caption: '+50 geplant',
  fraction: 0.25,
  secondaryFraction: 0.75,
  status: KpiStatus.critical,
  valueStatus: KpiStatus.unknown,
);

Future<void> _show(WidgetTester tester, BalanceCard card, {double width = 360, double scale = 1}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [LiquidTheme.light]),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: card),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _bar(Color color, {bool? growsLeft, double? height}) => find.byWidgetPredicate(
  (widget) =>
      widget is BalanceBar &&
      widget.color == color &&
      (growsLeft == null || widget.growsLeft == growsLeft) &&
      (height == null || widget.height == height),
);

Rect _fill(WidgetTester tester, Finder bar, String name) =>
    tester.getRect(find.descendant(of: bar, matching: find.byKey(ValueKey(name))));

void main() {
  testWidgets('Anteile: Erholung füllt von der Mitte nach links, Belastung nach rechts, Geplantes dahinter', (
    tester,
  ) async {
    await _show(tester, const BalanceCard(sleep: _sleep, recovery: _recovery, strain: _strain));
    final left = _bar(kpiColor(KpiStatus.moderate));
    final right = _bar(kpiColor(KpiStatus.critical));
    final sleep = _bar(kpiColor(KpiStatus.good), height: 6);
    expect(tester.getSize(sleep).width, 72);
    expect(
      tester.getRect(find.text('Schlaf')).left - tester.getRect(find.byType(Icon)).right,
      closeTo(LiquidSpacing.m, 0.1),
    );
    expect(tester.getRect(find.text('82')).right, closeTo(tester.getRect(find.byType(BalanceCard)).right - 8, 0.5));
    final leftBar = tester.getRect(left), rightBar = tester.getRect(right);
    expect(leftBar.top, rightBar.top);
    expect(leftBar.width, closeTo(rightBar.width, 0.1));
    expect(rightBar.left - leftBar.right, closeTo(2 * LiquidSpacing.xs + 2, 0.1));
    expect(leftBar.height, 20);

    expect(_fill(tester, left, 'done').width, closeTo(leftBar.width * 0.5, 0.5));
    expect(_fill(tester, left, 'done').right, closeTo(leftBar.right, 0.1));
    expect(_fill(tester, right, 'done').width, closeTo(rightBar.width * 0.25, 0.5));
    expect(_fill(tester, right, 'done').left, closeTo(rightBar.left, 0.1));
    expect(_fill(tester, right, 'planned').width, closeTo(rightBar.width * 0.75, 0.5));
    expect(_fill(tester, right, 'planned').left, closeTo(rightBar.left, 0.1));
    expect(_fill(tester, sleep, 'done').width, closeTo(tester.getSize(sleep).width * 0.82, 0.5));
    expect(tester.getRect(sleep).top, greaterThan(leftBar.bottom));
    expect(find.byType(ProgressRing), findsNothing);
  });

  testWidgets('Geplantes: hell gefüllt, in Dunkel als Umriss', (tester) async {
    for (final (theme, outlined) in [(LiquidTheme.light, false), (LiquidTheme.dark, true)]) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(outlined),
          theme: ThemeData(brightness: theme.brightness, extensions: [theme]),
          home: const Scaffold(
            body: BalanceCard(sleep: _sleep, recovery: _recovery, strain: _strain),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final planned = tester.widget<DecoratedBox>(
        find.descendant(of: find.byKey(const ValueKey('planned')), matching: find.byType(DecoratedBox)),
      );
      expect((planned.decoration as BoxDecoration).border != null, outlined);
    }
  });

  testWidgets('Werte in den Textrollen, neutraler Wert in normaler Textfarbe', (tester) async {
    await _show(tester, const BalanceCard(sleep: _sleep, recovery: _recovery, strain: _strain));
    final context = tester.element(find.byType(BalanceCard));
    Color? color(String text) => tester.widget<Text>(find.text(text)).style?.color;
    expect(color('82'), AppColors.of(context).goodText);
    expect(color('50 %'), AppColors.of(context).cautionText);
    expect(color('25'), Theme.of(context).colorScheme.onSurface);
  });

  testWidgets('jede Fläche ist beschriftet, mindestens 44 hoch und öffnet ihren Bereich', (tester) async {
    final semantics = tester.ensureSemantics();
    final tapped = <String>[];
    await _show(
      tester,
      BalanceCard(
        sleep: _sleep,
        recovery: _recovery,
        strain: _strain,
        onSleep: () => tapped.add('Schlaf'),
        onRecovery: () => tapped.add('Erholung'),
        onStrain: () => tapped.add('Belastung'),
      ),
    );
    for (final kpi in [_sleep, _recovery, _strain]) {
      final area = find.bySemanticsLabel('${kpi.title}: ${kpi.value}, ${kpi.caption}');
      expect(area, findsOneWidget);
      expect(tester.getSemantics(area), isSemantics(isButton: true, hasTapAction: true));
      expect(tester.getSize(area).height, greaterThanOrEqualTo(44));
      await tester.tap(area);
    }
    expect(tapped, ['Schlaf', 'Erholung', 'Belastung']);
    semantics.dispose();
  });

  testWidgets('ohne Daten: „–“ und leere Balken', (tester) async {
    Kpi empty(String title) =>
        Kpi(title: title, value: '–', caption: 'keine Daten', fraction: 0, status: KpiStatus.unknown);
    await _show(tester, BalanceCard(sleep: empty('Schlaf'), recovery: empty('Erholung'), strain: empty('Belastung')));
    expect(find.text('–'), findsNWidgets(3));
    final fills = find.byKey(const ValueKey('done'));
    expect(fills, findsNWidgets(3));
    for (final element in fills.evaluate()) {
      expect(element.size!.width, 0);
    }
    expect(find.byKey(const ValueKey('planned')), findsNothing);
  });

  for (final (width, scale) in [(288.0, 2.0), (344.0, 2.0), (288.0, 3.1), (344.0, 3.1)]) {
    testWidgets('Schrift $scale auf $width pt: nichts abgeschnitten, Balken auf einer Höhe', (tester) async {
      const strain = Kpi(
        title: 'Belastung',
        value: '12,4',
        caption: 'Pulsverlauf der Uhr, +3,4 geplant',
        fraction: 0.6,
        status: KpiStatus.good,
      );
      await _show(
        tester,
        const BalanceCard(sleep: _sleep, recovery: _recovery, strain: strain),
        width: width,
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byType(BalanceCard));
      for (final element in find.byType(RichText).evaluate()) {
        final box = element.renderObject! as RenderBox;
        final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
        expect(rect.left, greaterThanOrEqualTo(card.left - 0.1));
        expect(rect.right, lessThanOrEqualTo(card.right + 0.1));
      }
      expect(
        tester.getRect(_bar(kpiColor(KpiStatus.moderate))).top,
        tester.getRect(_bar(kpiColor(KpiStatus.good), height: 20)).top,
      );
    });
  }
}
