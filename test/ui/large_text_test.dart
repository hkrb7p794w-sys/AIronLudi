import 'package:aironludi/ui/components.dart';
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
}
