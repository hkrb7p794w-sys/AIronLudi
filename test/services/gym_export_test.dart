import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/gym_repository.dart';
import 'package:aironludi/features/gym/gym_export.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _BrokenWriter implements WorkoutSaving {
  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<void> save(GymSession session) async => throw StateError('HKErrorDomain 5');
}

void main() {
  test('Health-Eintrag scheitert: sagen, was passiert ist, ohne Rohtext', () async {
    final db = CoachDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final session = GymSession(workoutKey: null, title: 'Push', start: DateTime.utc(2026, 12, 21, 17), exercises: []);
    final message = await GymExport.saveToHealth(session, repository: GymRepository(db), writer: _BrokenWriter());
    expect(message, startsWith('Gespeichert. '));
    expect(message, endsWith(': Nicht eingetragen. Erlaube den Zugriff in den Einstellungen des Geräts.'));
    expect(message, isNot(contains('Bad state')));
  });
}
