import 'package:aironludi/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('langer Knopftext lässt dem Meldungstext bei 320 pt und Schrift 2,0 Platz', (tester) async {
    tester.view.physicalSize = const Size(960, 2040);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: const Scaffold()));
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .showSnackBar(
          SnackBar(
            content: const Text('Produkt nicht geladen.'),
            action: SnackBarAction(label: 'Nochmal', onPressed: () {}),
          ),
        );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text('Produkt nicht geladen.')).width, greaterThanOrEqualTo(150));
  });
}
