import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

Matcher _says(String message) => throwsA(predicate((Object? error) => '$error' == message, message));

void main() {
  const serverText = {'error_code': 503, 'error': 'Service <b>overloaded</b>'};

  test('BRouter: Klartext des Servers erscheint nicht', () {
    expect(
      () => BRouterFormat.parse('target island detected for section 0'),
      _says('Kein Weg gefunden. Verschiebe einen Punkt.'),
    );
  });

  test('Valhalla Route: Serverfehler ohne Rohtext', () {
    expect(() => ValhallaFormat.parseRoute(serverText), _says('Der Router ist gerade gestört.'));
    expect(
      () => ValhallaFormat.parseRoute({'error_code': 442, 'error': 'No path could be found for input'}),
      _says('Kein Weg gefunden. Verschiebe einen Punkt.'),
    );
  });

  test('Valhalla Abbiegehinweise: Serverfehler ohne Rohtext', () {
    expect(
      () => ValhallaDirectionsFormat.parse(serverText, lengthMeters: 1),
      _says('Die Abbiegehinweise sind gerade nicht abrufbar.'),
    );
    expect(
      () => ValhallaDirectionsFormat.parse({'error_code': 444, 'error': 'Map Match failed'}, lengthMeters: 1),
      _says('Keine Abbiegehinweise.'),
    );
  });

  test('Valhalla Wegdaten: Serverfehler ohne Rohtext', () {
    expect(
      () => ValhallaTraceFormat.parse(serverText, lengthMeters: 1),
      _says('Die Wegdaten sind gerade nicht abrufbar.'),
    );
    expect(
      () => ValhallaTraceFormat.parse({'error_code': 444, 'error': 'Map Match failed'}, lengthMeters: 1),
      _says('Wegdaten nicht gefunden.'),
    );
  });

  test('Overpass: Abbruch des Servers ohne Rohtext', () {
    expect(
      () => OverpassFormat.parse({'elements': <Object>[], 'remark': 'runtime error: Query timed out at line 1'}),
      _says('Overpass hat die Abfrage abgebrochen.'),
    );
  });

  test('Health-Diagnose: Rohtext der Plattform erscheint nicht', () {
    const raw = 'PlatformException(FlutterHealth, Error Domain=com.apple.healthkit Code=5)';
    expect(
      const HealthFailed(raw).detail,
      'Die Prüfung hat nicht geklappt. Erlaube den Zugriff in den Einstellungen des Geräts und prüfe noch einmal.',
    );
  });
}
