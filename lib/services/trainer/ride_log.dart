import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Zwischenstand der laufenden Fahrt auf dem Gerät (je Benutzer): Beendet das System die App oder stürzt sie ab, geht
/// die Fahrt beim nächsten Öffnen in den Verlauf ([open]). Ein Fehler beim Schreiben (Speicher voll) stört die Fahrt
/// nicht. Geschrieben wird synchron: wenige Hundert Byte alle paar Sekunden.
final class RideLog {
  RideLog(Future<Directory> Function() folder, {this.name = 'laufende-fahrten'}) {
    ready = _prepare(folder);
  }

  /// Unterordner: Fahrten in AIronQuads und Aufzeichnungen unterwegs liegen getrennt.
  final String name;

  /// Der Ordner steht fest; bis dahin wartet, was zu schreiben ist, im Speicher.
  late final Future<void> ready;
  Directory? _folder;
  _Draft? _current;

  Future<void> _prepare(Future<Directory> Function() folder) async {
    try {
      final base = await folder();
      _folder = Directory(p.join(base.path, name));
      _flush();
    } on Object catch (error) {
      debugPrint('AIronQuads: Zwischenstand: $error');
    }
  }

  /// Neue Fahrt; ein früherer Zwischenstand bleibt liegen, bis er gespeichert ist.
  void begin({required DateTime start, required String header}) {
    _current = _Draft('${start.microsecondsSinceEpoch}.jsonl')..waiting.writeln(header);
    _flush();
  }

  void append(Iterable<RideSample> samples) {
    final draft = _current;
    if (draft == null) return;
    for (final sample in samples) {
      draft.waiting.writeln(RideLogFormat.line(sample));
    }
    _flush();
  }

  /// Runde ab dem Messwert mit dem Index [start]; geht mit den nächsten Messwerten auf den Speicher.
  void lap(int start, {WorkoutStepKind? kind}) => _current?.waiting.writeln(RideLogFormat.lap(start, kind: kind));

  /// Liegen gebliebenen Zwischenstand [file] weiterschreiben.
  void resume(File file) => _current = _Draft(p.basename(file.path));

  /// Kopfzeile eines Zwischenstands.
  String? header(File file) {
    try {
      return file.readAsLinesSync().firstOrNull;
    } on Object {
      return null;
    }
  }

  void _flush() {
    final draft = _current;
    final folder = _folder;
    if (draft == null || folder == null || draft.waiting.isEmpty) return;
    _guard(() {
      folder.createSync(recursive: true);
      _file(folder, draft.name).writeAsStringSync('${draft.waiting}', mode: FileMode.append, flush: true);
      draft.waiting.clear();
    });
  }

  static File _file(Directory folder, String name) => File(p.join(folder.path, name));

  /// Fahrt zu Ende: Der Zwischenstand wird nach dem Speichern gelöscht ([delete]). Liefert die Datei.
  File? release() {
    final draft = _current;
    final folder = _folder;
    _current = null;
    return draft == null || folder == null ? null : _file(folder, draft.name);
  }

  void delete(File? file) => _guard(() {
    if (file != null && file.existsSync()) file.deleteSync();
  });

  /// Liegen gebliebene Fahrten (ohne die laufende); `null` = nicht lesbar.
  Future<List<(File, RideRecording?)>> open() async {
    await ready;
    final folder = _folder;
    if (folder == null || !folder.existsSync()) return const [];
    return [
      for (final file in folder.listSync().whereType<File>())
        if (p.extension(file.path) == '.jsonl' && p.basename(file.path) != _current?.name) (file, _read(file)),
    ];
  }

  static RideRecording? _read(File file) {
    try {
      return RideLogFormat.parse(file.readAsLinesSync());
    } on Object {
      return null;
    }
  }

  void _guard(void Function() action) {
    try {
      action();
    } on Object catch (error) {
      debugPrint('AIronQuads: Zwischenstand: $error');
    }
  }
}

final class _Draft {
  _Draft(this.name);

  final String name;
  final waiting = StringBuffer();
}
