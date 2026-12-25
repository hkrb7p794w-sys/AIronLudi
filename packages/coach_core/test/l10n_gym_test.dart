import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => L10n.language = AppLanguage.english);
  tearDown(() => L10n.language = AppLanguage.german);

  test('Jede Übung hat einen englischen Namen und eine englische Anleitung', () {
    for (final item in ExerciseLibrary.all) {
      expect(englishCatalog, contains(item.name), reason: item.id);
      for (final step in item.instructions) {
        expect(englishCatalog, contains(step), reason: item.id);
      }
    }
  });

  test('Englische Namen sind eindeutig, soweit es die deutschen sind', () {
    final german = {for (final item in ExerciseLibrary.all) item.name};
    expect({for (final item in ExerciseLibrary.all) item.label}, hasLength(german.length));
  });

  test('Die Suche findet englische Namen, Muskeln und Geräte und weiter die deutschen', () {
    expect(ExerciseLibrary.search('Romanian deadlift').first.id, 'rumaenisches_kreuzheben');
    expect(ExerciseLibrary.search('Kniebeuge').map((item) => item.id), contains('kniebeuge'));
    expect(ExerciseLibrary.search('chest').map((item) => item.group), contains(MuscleGroup.chest));
    expect(ExerciseLibrary.search('row dumbbells').map((item) => item.id), contains('rudern_kurzhantel'));
  });

  test('Gespeichert wird der deutsche Name', () {
    final item = RoutineItem.fromExercise(ExerciseLibrary.byID['bankdruecken']!, sets: 3);
    expect(item.name, 'Bankdrücken');
    expect(ExerciseLibrary.byID['bankdruecken']!.label, 'Bench press');
    expect(MuscleGroup.chest.rawValue, 'Brust');
    expect(MuscleGroup.chest.label, 'Chest');
  });
}
