// Fehlerprotokoll des Geräts: Schwärzen, Kürzen, Zusammenfassen, Grenzen, JSON.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 12, 9, 21, 14, 3);

  group('Schwärzen', () {
    test('SQL-Anweisung samt Parametern, mit und ohne Position', () {
      for (final head in ['Causing statement:', 'Causing statement (at position 14):']) {
        final text = 'SqliteException(1): no such table\n  $head SELECT * FROM meals, parameters: Haferbrei, 420';
        final redacted = ErrorRedaction.redact(text);
        expect(redacted, 'SqliteException(1): no such table\n  Causing statement: •••', reason: head);
      }
    });

    test('Tokens, Schlüssel, Passwörter, E-Mail, Abfrageparameter, Worker-Adresse', () {
      String redact(String text) => ErrorRedaction.redact(text);
      expect(redact('Authorization: Bearer abc.def-123'), 'Authorization: Bearer •••');
      expect(redact('token eyJhbGciOiJub25lIn0.eyJleHAiOjF9.c2ln abgelaufen'), 'token ••• abgelaufen');
      expect(
        redact('{"access_token": "a1", "refresh_token":"r1", "name": "Lauf"}'),
        '{"access_token": "•••", "refresh_token": "•••", "name": "Lauf"}',
      );
      expect(
        redact('GET https://api.prod.whoop.com/developer/v2/cycle?start=2026-12-01&limit=25 fehlgeschlagen'),
        'GET https://api.prod.whoop.com/developer/v2/cycle?••• fehlgeschlagen',
      );
      expect(redact('password=geheim&user=sam'), 'password=•••&user=sam');
      expect(
        redact('Server https://coach-ai.sam-mustermann.workers.dev/v1/health antwortet nicht'),
        'Server https://•••.workers.dev/v1/health antwortet nicht',
      );
      expect(redact('Konto sam@example.com gesperrt'), 'Konto •••@••• gesperrt');
      expect(redact('Schlüssel AbCdEfGhIjKlMnOpQrStUvWxYz0123456789 ungültig'), 'Schlüssel ••• ungültig');
      // Gewöhnliche Meldungen bleiben lesbar.
      expect(redact('Keine Verbindung zum Server.'), 'Keine Verbindung zum Server.');
      expect(
        redact('RangeError (index): Invalid value: Not in inclusive range 0..3: 4'),
        'RangeError (index): Invalid value: Not in inclusive range 0..3: 4',
      );
    });
  });

  group('Eintrag', () {
    test('aus einem Fehler: Art, Meldung ohne „Exception: “, Ort, Stack gekürzt', () {
      final stack = StackTrace.fromString(
        [for (var i = 0; i < 30; i++) '#$i  frame$i (package:aironludi/x.dart:$i)'].join('\n'),
      );
      final entry = ErrorLogEntry.capture(
        Exception('Keine Verbindung zum Server.'),
        stack,
        now: now,
        context: 'Zurückkehren: Freunde',
        version: '1.0.0 (42)',
      );
      expect(entry.type, 'Exception');
      expect(entry.message, 'Keine Verbindung zum Server.');
      expect(entry.context, 'Zurückkehren: Freunde');
      expect(entry.stack, hasLength(ErrorLogEntry.maxFrames));
      expect(entry.stack.first, '#0  frame0 (package:aironludi/x.dart:0)');
      expect(entry.text.split('\n').first, '2026-12-09 21:14:03 · Zurückkehren: Freunde · Version 1.0.0 (42)');
      expect(entry.text.split('\n')[1], 'Exception: Keine Verbindung zum Server.');
    });

    test('lange Meldungen gekürzt, eigene Fehlerklassen mit Namen', () {
      final entry = ErrorLogEntry.capture(StateError('Wort ' * 200), null, now: now);
      expect(entry.type, 'StateError');
      expect(entry.message.length, ErrorLogEntry.maxMessage);
      expect(entry.message, endsWith('…'));
      expect(entry.stack, isEmpty);
    });

    test('JSON hin und zurück', () {
      final entry = ErrorLogEntry(
        time: now,
        type: 'StateError',
        message: 'kaputt',
        context: 'Widget',
        stack: const ['#0 a', '#1 b'],
        version: '1.0.0',
        count: 3,
      );
      final back = ErrorLogEntry.fromJson(entry.toJson())!;
      expect(back.time, now);
      expect(back.text, entry.text);
      expect(back.count, 3);
      expect(ErrorLogEntry.fromJson({'type': 'x'}), isNull);
      expect(ErrorLogEntry.fromJson('kaputt'), isNull);
    });
  });

  group('Protokoll', () {
    ErrorLogEntry entry(String message, {int minute = 0}) => ErrorLogEntry(
      time: now.add(Duration(minutes: minute)),
      type: 'StateError',
      message: message,
    );

    test('derselbe Fehler direkt hintereinander zählt hoch, andere bekommen eine eigene Zeile', () {
      var log = <ErrorLogEntry>[];
      log = ErrorLog.append(log, entry('a'));
      log = ErrorLog.append(log, entry('a', minute: 1));
      log = ErrorLog.append(log, entry('b', minute: 2));
      log = ErrorLog.append(log, entry('a', minute: 3));
      expect([for (final item in log) (item.message, item.count)], [('a', 2), ('b', 1), ('a', 1)]);
      expect(log.first.time, now.add(const Duration(minutes: 1)));
    });

    test('höchstens 200 Einträge und 256 KB, die ältesten fallen weg', () {
      var log = <ErrorLogEntry>[];
      for (var i = 0; i < 250; i++) {
        log = ErrorLog.append(log, entry('Fehler $i', minute: i));
      }
      expect(log, hasLength(ErrorLog.maxEntries));
      expect(log.first.message, 'Fehler 50');
      expect(log.last.message, 'Fehler 249');

      var big = <ErrorLogEntry>[];
      for (var i = 0; i < 150; i++) {
        big = ErrorLog.append(
          big,
          ErrorLogEntry(
            time: now,
            type: 'StateError',
            message: 'Fehler $i ${'x' * 350}',
            stack: [for (var frame = 0; frame < 12; frame++) '#$frame ${'y' * 190}'],
          ),
        );
      }
      expect(big.length, lessThan(150));
      expect(big.last.message, startsWith('Fehler 149 '));
    });

    test('Text: neueste zuerst, mit Kopfzeile', () {
      final text = ErrorLog.text([entry('alt'), entry('neu', minute: 1)], header: 'AIronLudi 1.0.0');
      expect(text.split('\n\n'), [
        'AIronLudi 1.0.0',
        '2026-12-09 21:15:03\nStateError: neu',
        '2026-12-09 21:14:03\nStateError: alt',
      ]);
    });
  });
}
