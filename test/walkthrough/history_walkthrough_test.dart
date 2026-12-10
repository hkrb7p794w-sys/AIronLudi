// Durchlauf Verlauf: Aktivität öffnen, Filter, Freunde ohne Konto; alle Auswertungen öffnen und bis zum Ende scrollen.
import 'package:aironludi/features/activities/activity_detail_screen.dart';
import 'package:aironludi/features/training/training_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'walkthrough.dart';

void main() {
  walk('Verlauf: Aktivität, Filter, Freunde; alle Auswertungen bis zum Ende', (tester, device) async {
    await startDemo(tester, device: device);
    await tab(tester, 'Verlauf');

    step('Aktivität öffnen');
    await tapText(tester, 'Langer Lauf');
    expect(find.byType(ActivityDetailScreen), findsOneWidget);
    await scrollToEnd(tester);
    await back(tester);

    step('Meine mit Filter');
    // Nur noch „Meine“ (Standard) und „Freunde“; „Alle“ gibt es nicht mehr.
    expect(find.text('Alle'), findsNothing);
    // Nach dem Öffnen der Aktivität steht die Liste weiter unten: Zeitraum wieder in die Sicht holen.
    await tapText(tester, '4 Wochen');
    expect(find.textContaining('KW '), findsWidgets);
    await tester.tap(find.text('Freunde'));
    await settle(tester);
    expect(find.text('Mit Freunden wird daraus ein Feed'), findsOneWidget);

    step('Auswertungen');
    await tester.tap(find.byTooltip('Auswertungen'));
    await settle(tester);
    expect(find.byType(TrainingScreen), findsOneWidget);
    for (final page in [
      'Gesundheit',
      'Erholung',
      'Herzfrequenz',
      'Trends',
      'Schlaf-Coach',
      'Fitness & Form',
      'Wochenbericht',
    ]) {
      step('Auswertung $page');
      await tapText(tester, page);
      await scrollToEnd(tester);
      await back(tester);
    }
  });
}
