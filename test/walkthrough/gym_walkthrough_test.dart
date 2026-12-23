// Durchlauf Gym (Verbesserungen Punkt 11): Einheit starten, Satz eintragen und abhaken, Pause überspringen, Übung
// ersetzen, Neustart mitten in der Einheit, beenden; danach erscheint die Einheit unter „Heute“ und im Verlauf.
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/gym/active_workout_screen.dart';
import 'package:aironludi/features/gym/exercise_picker.dart';
import 'package:aironludi/features/gym/gym_controller.dart';
import 'package:aironludi/features/gym/gym_providers.dart';
import 'package:aironludi/features/gym/gym_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'walkthrough.dart';

void main() {
  walk('Gym: starten, Satz, Pause, ersetzen, Neustart, beenden, Heute und Verlauf', (tester, device) async {
    final container = await startDemo(tester, device: device);
    final gym = container.read(gymControllerProvider);

    step('Training › Gym');
    await tab(tester, 'Training');
    await tapText(tester, 'Gym');
    expect(find.byType(GymScreen), findsOneWidget);

    // Die Demo hat keine Trainingspläne: freies Training, Übung über die Suche hinzufügen.
    step('Freies Training mit Bankdrücken');
    await tapText(tester, 'Freies Training');
    expect(find.byType(ActiveWorkoutScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Mehr'));
    await settle(tester);
    await tapText(tester, 'Übungen hinzufügen');
    await tester.enterText(find.widgetWithText(TextField, 'Übung suchen'), 'Bankdrücken');
    await settle(tester);
    await tapText(tester, 'Bankdrücken');
    await tapText(tester, '1 Übung hinzufügen');
    final session = gym.active!;
    expect(session.exercises.map((exercise) => exercise.exerciseID), ['bankdruecken']);
    final first = session.exercises.first;

    step('Satz abhaken');
    await tapText(tester, 'Satz erledigt');
    expect(gym.active!.doneSetCount, 1);
    expect(gym.restEndsAt, isNotNull);

    step('Pause überspringen');
    await tapText(tester, 'Weiter');
    expect(gym.restEndsAt, isNull);

    step('Übung ersetzen');
    await tester.tap(find.byTooltip('Optionen für ${first.name}').first);
    await settle(tester);
    await tapText(tester, 'Ersetzen …');
    expect(find.text('${first.name} ersetzen'), findsOneWidget);
    final option = find.byType(ExerciseLabel).first;
    final chosen = tester.widget<ExerciseLabel>(option).exercise;
    await tester.tap(option);
    await settle(tester);
    expect(gym.active!.exercises.map((exercise) => exercise.exerciseID), contains(chosen.id));

    step('Neustart mitten in der Einheit');
    // Wie nach dem Beenden der App: neuer Speicher auf derselben Datenbank, neuer Controller.
    final restored = (await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      return GymController(store: await SettingsStore.open(container.read(databaseProvider)));
    }))!;
    expect(restored.active?.id, session.id);
    expect(restored.active!.doneSetCount, 1);
    expect(restored.active!.exercises.map((exercise) => exercise.exerciseID), contains(chosen.id));
    restored.dispose();

    step('Beenden');
    await tapText(tester, 'Beenden');
    await tapText(tester, 'Nur abgehakte speichern');
    await settle(tester, milliseconds: 500);
    expect(gym.active, isNull);
    await tapText(tester, 'Fertig');

    step('Heute: erledigt');
    await tab(tester, 'Heute');
    await reveal(tester, find.text(session.title));
    expect(find.text(session.title), findsWidgets);

    step('Verlauf');
    await tab(tester, 'Verlauf');
    expect(find.text(session.title), findsWidgets);
  });
}
