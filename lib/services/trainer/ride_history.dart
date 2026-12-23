import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import 'ride_export.dart';
import 'ride_log.dart';

/// Speichert jede Fahrt genau einmal im Verlauf, sobald sie endet – unabhängig davon, was gerade zu sehen ist
/// (Entscheidung vom 22.12.2026). Die Karte nach der Fahrt zeigt nur diesen Stand.
class RideHistory extends ChangeNotifier {
  RideHistory({required this._export, required this._log});

  final RideExport Function() _export;
  final RideLog _log;

  RideRecording? _recording;
  GarminActivity? _saved;
  File? _draft;
  Object? _error;
  bool _saving = false;
  bool _removed = false;
  bool _disposed = false;

  /// Fahrt, auf die sich der Stand bezieht.
  RideRecording? get recording => _recording;
  GarminActivity? get saved => _saved;
  Object? get error => _error;
  bool get saving => _saving;
  bool get removed => _removed;

  /// Fahrt zu Ende: ab einer Minute speichern, sonst verwerfen.
  Future<void> finished(RideRecording recording) async {
    final draft = _log.release();
    if (!recording.isWorthSaving) {
      _log.delete(draft);
      return;
    }
    _recording = recording;
    _draft = draft;
    _saved = null;
    _removed = false;
    await save();
  }

  /// Speichern bzw. nach einem Fehler oder dem Löschen erneut.
  Future<void> save() async {
    final recording = _recording;
    if (recording == null || _saving) return;
    final draft = _draft;
    _saving = true;
    _error = null;
    _changed();
    GarminActivity? saved;
    Object? failure;
    try {
      saved = await _export().saveToHistory(recording);
      // Erst jetzt ist die Fahrt sicher.
      _log.delete(draft);
    } on Object catch (error) {
      failure = error;
    }
    _saving = false;
    if (!identical(recording, _recording)) return save();
    _saved = saved;
    _error = failure;
    if (saved != null) _removed = false;
    _changed();
  }

  Future<void> remove() async {
    final saved = _saved;
    if (saved == null) return;
    await _export().remove(saved);
    _saved = null;
    _removed = true;
    _changed();
  }

  /// Fahrten, die ein Abbruch der App unterbrochen hat, in den Verlauf holen. Liefert die gespeicherten. [adopt]
  /// übernimmt eine, die stattdessen weiterlaufen soll.
  Future<List<GarminActivity>> recover({bool Function(File file, RideRecording recording)? adopt}) async {
    final recovered = <GarminActivity>[];
    for (final (file, recording) in await _log.open()) {
      if (file.path == _draft?.path && (_saving || _error != null)) continue;
      if (recording != null && adopt != null && adopt(file, recording)) continue;
      if (recording != null && recording.isWorthSaving) recovered.add(await _export().saveToHistory(recording));
      _log.delete(file);
    }
    return recovered;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
