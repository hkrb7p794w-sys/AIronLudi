// Fehlerprotokoll auf dem Gerät: aufnehmen, in der Datei des Benutzers sichern, wieder lesen, leeren.
import 'dart:io';

import 'package:aironludi/services/diagnostics/error_log_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory folder;
  final now = DateTime(2026, 12, 9, 21, 14, 3);

  setUp(() async => folder = await Directory.systemTemp.createTemp('fehlerprotokoll'));
  tearDown(() async => folder.delete(recursive: true));

  File file() => File(p.join(folder.path, 'fehlerprotokoll.json'));

  test('aufnehmen, sichern, nach dem Neustart wieder lesen; Schwärzung greift', () async {
    final log = ErrorLogService(file: file(), version: '1.0.0 (42)', clock: () => now);
    await log.load();
    log.record(StateError('Antwort mit Bearer abc123 kaputt'), StackTrace.current, context: 'Zurückkehren: Freunde');
    log.record(StateError('Antwort mit Bearer abc123 kaputt'), null, context: 'Zurückkehren: Freunde');
    await log.settled;
    expect(log.entries, hasLength(1));
    expect(log.entries.single.count, 2);
    expect(log.entries.single.message, 'Bad state: Antwort mit Bearer ••• kaputt');

    final reopened = ErrorLogService(file: file(), clock: () => now);
    // Vor dem Lesen aufgenommen: bleibt hinter den gespeicherten Einträgen.
    reopened.record(const FormatException('neu'), null);
    await reopened.load();
    // Der Eintrag von eben wird noch geschrieben; ohne Warten liefe das Schreiben in das Aufräumen des Ordners.
    await reopened.settled;
    expect([for (final entry in reopened.entries) entry.type], ['StateError', 'FormatException']);
    expect(reopened.text(platform: 'ios 18.2'), startsWith('AIronLudi-Fehlerprotokoll · ios 18.2\n\n'));
    expect(file().readAsStringSync(), isNot(contains('abc123')));
  });

  test('leeren löscht auch die Datei; kaputte Datei und fehlender Ordner werfen nicht', () async {
    final log = ErrorLogService(file: file(), clock: () => now)..record(StateError('x'), null);
    await log.settled;
    await log.clear();
    expect(log.entries, isEmpty);
    final empty = ErrorLogService(file: file());
    await empty.load();
    expect(empty.entries, isEmpty);

    file().writeAsStringSync('{kaputt');
    final broken = ErrorLogService(file: file());
    await broken.load();
    expect(broken.entries, isEmpty);

    final nowhere = ErrorLogService(file: File(p.join(folder.path, 'gibt', 'es', 'nicht', 'log.json')))
      ..record(StateError('y'), null);
    await nowhere.settled;
    expect(nowhere.entries, hasLength(1));
  });
}
