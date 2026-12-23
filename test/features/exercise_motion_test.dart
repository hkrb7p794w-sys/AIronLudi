// 3D-Animation der Kraftübungen: Ablauf, Drehen, Anhalten, „Bewegung reduzieren“, Vorschaubilder, eigene Übungen.
import 'package:aironludi/features/gym/exercise_motion_view.dart';
import 'package:aironludi/features/gym/exercise_picker.dart';
import 'package:aironludi/ui/exercise_figure.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget host(Widget child, {bool still = false, Brightness brightness = Brightness.light}) => MaterialApp(
    theme: ThemeData(brightness: brightness),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: child!,
    ),
    home: Scaffold(body: ListView(children: [child])),
  );

  ExerciseMotionView view(String id, {int cycles = 2}) {
    final info = ExerciseLibrary.byID[id]!;
    return ExerciseMotionView(exerciseID: id, name: info.name, group: info.group, info: info, cycles: cycles);
  }

  testWidgets('läuft, lässt sich anhalten und fortsetzen und bleibt nach den Wiederholungen stehen', (tester) async {
    await tester.pumpWidget(host(view('kniebeuge')));
    expect(find.bySemanticsLabel('3D-Animation: Kniebeuge'), findsOneWidget);
    expect(find.byTooltip('Animation anhalten'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Animation anhalten'));
    await tester.pump();
    // Nur noch die Tippwelle des Knopfs läuft aus.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(find.byTooltip('Animation abspielen'));
    await tester.pump();
    expect(find.byTooltip('Animation anhalten'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Animation abspielen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('seitlich wischen dreht, senkrecht scrollt die Seite', (tester) async {
    await tester.pumpWidget(host(Column(children: [view('klimmzug'), const SizedBox(height: 900)]), still: true));
    await tester.pumpAndSettle();
    final figure = find.byType(ExerciseFigure);
    final top = tester.getTopLeft(figure).dy;
    await tester.drag(figure, const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(figure).dy, top);
    await tester.tap(find.byTooltip('Ansicht drehen'));
    await tester.pumpAndSettle();
    await tester.drag(figure, const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(figure).dy, lessThan(top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('„Bewegung reduzieren“: Standbild, startet nur auf Knopfdruck', (tester) async {
    await tester.pumpWidget(host(view('bankdruecken'), still: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.tap(find.byTooltip('Animation abspielen'));
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('Übungswechsel tauscht die Figur und spielt neu ab', (tester) async {
    await tester.pumpWidget(host(view('kniebeuge')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(host(view('bankdruecken'), brightness: Brightness.dark));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byTooltip('Animation anhalten'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('eigene Übung zeigt eine ähnliche Bewegung', (tester) async {
    final info = ExerciseInfo.custom(
      name: 'Spezialgerät',
      group: MuscleGroup.chest,
      equipment: Equipment.machine,
      tracking: ExerciseTracking.weightReps,
    );
    await tester.pumpWidget(
      host(ExerciseMotionView(exerciseID: info.id, name: info.name, group: info.group, info: info, custom: [info])),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ExerciseFigure), findsOneWidget);
    expect(find.text('Ähnliche Bewegung: ${ExerciseLibrary.byID['brustpresse']!.name}'), findsOneWidget);
  });

  testWidgets('Listen zeigen ein Vorschaubild je Übung', (tester) async {
    final exercises = ExerciseLibrary.all.take(4).toList();
    await tester.pumpWidget(host(Column(children: [for (final item in exercises) ExerciseLabel(exercise: item)])));
    for (var i = 0; i < 20 && tester.widgetList(find.byType(RawImage)).length < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(RawImage), findsNWidgets(4));
  });
}
