// Verlaufsdiagramme (Wunsch vom 21.12.2026): glatte Achsen ohne krumme Randwerte, Kopfzeile mit Mittel und Maximum.
import 'package:aironludi/ui/series_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: SizedBox(width: 380, child: child)),
  );

  testWidgets('Geschwindigkeit: Rasterwerte statt 33,3 und 32,5', (tester) async {
    // Strecke wie im Bildschirmfoto: 32,5 km, 7,2 bis 33,3 km/h.
    final List<({double x, double y})> points = [
      for (var i = 0; i <= 650; i++) (x: i * 0.05, y: i == 0 ? 7.2 : (i == 40 ? 33.3 : 24 + (i % 7))),
    ];
    await tester.pumpWidget(
      host(SeriesChart(title: 'Geschwindigkeit (km/h)', points: points, color: Colors.blue, xUnit: 'km', unit: 'km/h')),
    );
    expect(find.text('Geschwindigkeit (km/h)'), findsOneWidget);
    expect(find.textContaining('Ø '), findsOneWidget);
    expect(find.text('33,3'), findsNothing);
    expect(find.text('7,2'), findsNothing);
    expect(find.text('32,5 km'), findsNothing);
    expect(find.text('30 km'), findsOneWidget);
    expect(find.text('20'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pace: Zeiten auf der Achse, Bestwert in der Kopfzeile', (tester) async {
    final points = [for (var i = 0; i <= 100; i++) (x: i / 10, y: 300.0 + (i % 10) * 3)];
    await tester.pumpWidget(
      host(
        SeriesChart(
          title: 'Pace (min/km)',
          points: points,
          color: Colors.blue,
          xUnit: 'km',
          reversed: true,
          seconds: true,
        ),
      ),
    );
    expect(find.textContaining('best 5:00'), findsOneWidget);
    expect(find.text('5:00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('weniger als zwei Punkte: nichts', (tester) async {
    await tester.pumpWidget(
      host(SeriesChart(title: 'Leistung (W)', points: const [(x: 0, y: 100)], color: Colors.orange, xUnit: 'km')),
    );
    expect(find.text('Leistung (W)'), findsNothing);
  });
}
