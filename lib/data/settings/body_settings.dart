part of 'coach_settings.dart';

/// Gewohnheiten, Supplemente und Körpermaße.
mixin _BodySettings {
  void _changed(String key, Object? json);
  CalendarDay get _today;

  void _loadBody(SettingsStore store) {
    _morningChecks = store.read(
      SettingsKeys.morningChecks,
      (json) => MorningCheckLog.fromJson(json, today: _today),
      const MorningCheckLog(),
    );
    _habits = store.read(SettingsKeys.habits, HabitLog.fromJson, const HabitLog());
    _supplements = store.read(SettingsKeys.supplements, SupplementLog.fromJson, const SupplementLog());
    _bodyMeasures = store.read(SettingsKeys.bodyMeasures, BodyMeasureLog.fromJson, const BodyMeasureLog());
  }

  late MorningCheckLog _morningChecks;

  MorningCheckLog get morningChecks => _morningChecks;
  set morningChecks(MorningCheckLog v) {
    _morningChecks = v;
    _changed(SettingsKeys.morningChecks, v.toJson());
  }

  late HabitLog _habits;

  /// Gewohnheiten und Antworten je Tag.
  HabitLog get habits => _habits;
  set habits(HabitLog v) {
    _habits = v;
    _changed(SettingsKeys.habits, v.toJson());
  }

  late SupplementLog _supplements;

  /// Supplemente und Häkchen je Tag.
  SupplementLog get supplements => _supplements;
  set supplements(SupplementLog v) {
    _supplements = v;
    _changed(SettingsKeys.supplements, v.toJson());
  }

  late BodyMeasureLog _bodyMeasures;

  /// Körpermaße je Tag.
  BodyMeasureLog get bodyMeasures => _bodyMeasures;
  set bodyMeasures(BodyMeasureLog v) {
    _bodyMeasures = v;
    _changed(SettingsKeys.bodyMeasures, v.toJson());
  }
}
