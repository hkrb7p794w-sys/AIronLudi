// Bausteine Laden, Leer und Fehler: Beschriftung, Knopf mit 44 pt, große Schrift ohne Überlauf.
import 'package:aironludi/ui/components.dart';
import 'package:aironludi/ui/state_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(size: const Size(320, 800), textScaler: TextScaler.linear(scale)),
    child: Scaffold(
      body: ListView(
        children: [
          FormSection(children: [child]),
        ],
      ),
    ),
  ),
);

void main() {
  testWidgets('Fehler: was ist passiert, was tun, „Erneut versuchen“ (gesperrt, solange es läuft)', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      _host(ErrorNotice(title: 'Rangliste nicht aktualisiert', message: 'Keine Verbindung.', onRetry: () => retries++)),
    );
    expect(find.text('Rangliste nicht aktualisiert'), findsOneWidget);
    expect(find.text('Keine Verbindung.'), findsOneWidget);
    final retry = find.widgetWithText(ListTile, 'Erneut versuchen');
    expect(tester.getSize(retry).height, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel('Erneut versuchen'), findsOneWidget);
    await tester.tap(retry);
    expect(retries, 1);

    await tester.pumpWidget(
      _host(ErrorNotice(title: 'Rangliste nicht aktualisiert', busy: true, onRetry: () => retries++)),
    );
    await tester.tap(find.widgetWithText(ListTile, 'Erneut versuchen'));
    expect(retries, 1);
  });

  testWidgets('Leer: ein Satz und ein Knopf', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        EmptyNotice(
          text: 'Noch keine Rezepte.',
          action: 'Rezeptideen erstellen',
          icon: Icons.auto_awesome,
          onAction: () => taps++,
        ),
      ),
    );
    expect(find.text('Noch keine Rezepte.'), findsOneWidget);
    final action = find.widgetWithText(ListTile, 'Rezeptideen erstellen');
    expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
    await tester.tap(action);
    expect(taps, 1);
  });

  testWidgets('Laden: Satz für Screenreader', (tester) async {
    await tester.pumpWidget(_host(const LoadingNotice(text: 'Rangliste wird geladen …')));
    expect(find.bySemanticsLabel('Rangliste wird geladen …'), findsOneWidget);
  });

  testWidgets('große Schrift: nichts läuft über', (tester) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            const LoadingNotice(),
            EmptyNotice(text: 'Hier erscheint, was deine Freunde teilen.', action: 'Freunde finden', onAction: () {}),
            ErrorNotice(
              title: 'Trainings deiner Freunde nicht geladen',
              message: 'Der Server antwortet gerade nicht. Prüfe die Verbindung.',
              onRetry: () {},
            ),
          ],
        ),
        scale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  test('Trennlinie im Abschnitt beginnt hinter dem Symbol des Fehlers', () {
    expect(ErrorNotice(title: 'x', onRetry: () {}), isA<LeadingFormRow>());
    expect(const LoadingNotice(), isA<LeadingFormRow>());
  });
}
