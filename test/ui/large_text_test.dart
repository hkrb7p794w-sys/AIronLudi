import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> show(WidgetTester tester, double scale) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
      child: const MaterialApp(
        home: Scaffold(
          body: LabeledRow(label: 'Schnitt', value: '1.524 kcal · Ziel 2.381'),
        ),
      ),
    ),
  );

  testWidgets('Beschriftung und Wert: nebeneinander, bei großer Schrift untereinander', (tester) async {
    Offset at(String text) => tester.getTopLeft(find.text(text));
    await show(tester, 1);
    expect(at('1.524 kcal · Ziel 2.381').dx, greaterThan(at('Schnitt').dx));
    await show(tester, 2);
    expect(at('1.524 kcal · Ziel 2.381').dx, at('Schnitt').dx);
    expect(at('1.524 kcal · Ziel 2.381').dy, greaterThan(at('Schnitt').dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Knopf und Menü rechts rücken bei großer Schrift unter den Text', (tester) async {
    for (final (scale, below) in [(1.0, false), (2.0, true)]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: const Size(390, 844), textScaler: TextScaler.linear(scale)),
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  StackingTile(
                    title: const Text('HFmax'),
                    trailing: TextButton(onPressed: () {}, child: const Text('eigenen Wert setzen')),
                  ),
                  MenuPickerTile<int>(
                    title: 'Ziel',
                    value: 1,
                    values: const [1],
                    label: (_) => 'Halbmarathon-Distanz',
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      double bottom(String text) => tester.getBottomLeft(find.text(text)).dy;
      expect(top('eigenen Wert setzen') >= bottom('HFmax'), below);
      expect(top('Halbmarathon-Distanz') >= bottom('Ziel'), below);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Zielkarte lässt bei doppelt großer Schrift das Symbol weg, damit lange Wörter passen', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 844), textScaler: TextScaler.linear(2)),
        child: MaterialApp(
          home: Scaffold(
            body: SelectionCard(
              title: 'Muskelaufbau',
              symbol: 'dumbbell.fill',
              color: AppPalette.blue,
              isSelected: false,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(SportIcon), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
