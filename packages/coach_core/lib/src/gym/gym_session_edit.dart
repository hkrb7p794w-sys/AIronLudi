/// Gespeicherte Krafteinheit nachträglich berichtigen (Funktionswunsch vom 22.12.2026): Prüfung und Übernahme.
library;

import '../l10n/l10n.dart';
import 'gym_session.dart';

abstract final class GymSessionEdit {
  static const maxReps = 1000;
  static const maxWeight = 1000.0;
  static const maxMinutes = 600;

  /// Neuer Satz: wie der letzte der Übung, sonst 10 Wiederholungen ohne Gewicht.
  static LoggedSet nextSet(LoggedExercise exercise) {
    final last = exercise.sets.lastOrNull;
    return LoggedSet(reps: last?.reps ?? 10, weightKg: last?.weightKg ?? 0, kind: last?.kind ?? SetKind.working);
  }

  /// Was am Entwurf nicht stimmt, sonst `null`.
  static String? problem(GymSession draft, {required DateTime now}) {
    final sets = [for (final exercise in draft.exercises) ...exercise.sets];
    if (sets.isEmpty) {
      return tr('Mindestens ein Satz muss bleiben. Zum Löschen wische die Einheit im Verlauf nach links.');
    }
    if (sets.any((set) => set.reps < 1 || set.reps > maxReps)) {
      return tr('Jeder Satz braucht mindestens 1 Wiederholung.');
    }
    if (sets.any((set) => set.weightKg.abs() > maxWeight)) return tr('Ein Gewicht ist zu hoch.');
    if (draft.start.isAfter(now)) return tr('Der Beginn liegt in der Zukunft.');
    if (draft.end case final end?) {
      final minutes = end.difference(draft.start).inMinutes;
      if (minutes < 1) return tr('Die Dauer muss mindestens 1 Minute betragen.');
      if (minutes > maxMinutes) return tr('Die Dauer darf höchstens {0} Stunden betragen.', [maxMinutes ~/ 60]);
    }
    return null;
  }

  /// Entwurf zum Speichern: Übungen ohne Sätze fallen weg, der letzte Satz liegt in der Einheit.
  static GymSession cleaned(GymSession draft) {
    final result = draft.copy();
    result.exercises = [
      for (final exercise in result.exercises)
        if (exercise.sets.isNotEmpty) exercise,
    ];
    result.lastSetAt = draft.lastSetAt == null ? null : draft.end;
    return result;
  }

  /// Beginn verschieben; die Dauer bleibt.
  static void moveStart(GymSession draft, DateTime start) {
    final duration = draft.end?.difference(draft.start);
    draft
      ..start = start
      ..end = duration == null ? null : start.add(duration);
  }
}
