import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/atomic_file.dart';

/// Fehlerprotokoll des Benutzers auf dem Gerät (`fehlerprotokoll.json` im eigenen App-Support-Ordner): nimmt Fehler
/// auf, die sonst spurlos verschwänden, und zeigt sie unter Ich › Technik › Diagnose zum Kopieren und Teilen. Regeln
/// (Schwärzen, Grenzen, Zusammenfassen) in `coach_core` ([ErrorLog]). Ohne Datei (Tests) nur im Speicher.
final class ErrorLogService extends ChangeNotifier {
  ErrorLogService({this._file, this._version, DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final File? _file;
  final DateTime Function() _clock;
  String? _version;

  List<ErrorLogEntry> _entries = const [];
  Future<void> _writing = Future.value();

  /// Chronologisch, ältester zuerst.
  List<ErrorLogEntry> get entries => _entries;

  /// App-Version für neue Einträge (wird nachgereicht, sobald sie bekannt ist).
  set version(String? value) => _version = value;

  /// Gespeicherte Einträge lesen; was schon vorher aufgenommen wurde, bleibt dahinter erhalten. Mehrfacher Aufruf
  /// liest nur einmal.
  Future<void> load() => _loading ??= _load();

  Future<void>? _loading;

  Future<void> _load() async {
    final file = _file;
    if (file == null) return;
    List<ErrorLogEntry> stored = const [];
    try {
      if (await file.exists()) {
        final json = jsonDecode(await file.readAsString());
        if (json is List) stored = [for (final item in json) ?ErrorLogEntry.fromJson(item)];
      }
    } on Object {
      // Kaputte Datei: neu beginnen.
    }
    if (stored.isEmpty) return;
    _entries = ErrorLog.limit([...stored, ..._entries]);
    notifyListeners();
  }

  /// Fehler aufnehmen. Wirft nie (darf aus jedem Fehlerweg aufgerufen werden).
  void record(Object error, StackTrace? stack, {String? context}) {
    try {
      final entry = ErrorLogEntry.capture(error, stack, now: _clock(), context: context, version: _version);
      _entries = ErrorLog.append(_entries, entry);
      _save();
      notifyListeners();
    } on Object {
      // Das Protokoll selbst darf keinen weiteren Fehler auslösen.
    }
  }

  Future<void> clear() async {
    _entries = const [];
    notifyListeners();
    _save();
    await _writing;
  }

  /// Alle Einträge als Text (neueste zuerst) mit Kopfzeile.
  String text({String? platform}) => ErrorLog.text(
    _entries,
    header: [
      '${AppTerms.appName}-Fehlerprotokoll',
      if (_version case final version?) 'Version $version',
      ?platform,
    ].join(' · '),
  );

  /// Schreibt nacheinander (nie zwei Schreibvorgänge gleichzeitig auf dieselbe Datei) und erst nach dem Lesen – sonst
  /// überschriebe ein früher Fehler (z. B. beim Start) das gespeicherte Protokoll.
  void _save() {
    final file = _file;
    if (file == null) return;
    _writing = _writing.then((_) => load()).then((_) async {
      try {
        await file.replaceString(jsonEncode([for (final entry in _entries) entry.toJson()]));
      } on Object {
        // Kein Speicherplatz o. Ä.: Einträge bleiben bis zum Neustart im Speicher.
      }
    });
  }

  /// Für Tests: wartet, bis alles geschrieben ist.
  @visibleForTesting
  Future<void> get settled => _writing;
}
