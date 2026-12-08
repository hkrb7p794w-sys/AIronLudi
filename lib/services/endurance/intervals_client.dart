import 'dart:convert';

import 'package:coach_core/coach_core.dart';

import '../http/http_transport.dart';

/// Fehler von intervals.icu mit einer Meldung für die Person.
final class IntervalsError implements Exception {
  const IntervalsError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// intervals.icu über die offizielle API (Basic-Auth mit Benutzer `API_KEY` und dem persönlichen API-Key). Die App
/// legt dort die Rad-Einheiten des Saisonplans als geplante Workouts (`.zwo`) an; ist bei intervals.icu Zwift
/// verbunden, holt Zwift die Workouts der nächsten Tage von dort. Der Key liegt nur im sicheren Speicher.
final class IntervalsClient {
  IntervalsClient({required this._apiKey, HttpTransport? transport}) : _transport = transport ?? DioTransport();

  static final base = Uri.parse('https://intervals.icu/api/v1/');

  final String? Function() _apiKey;
  final HttpTransport _transport;

  bool get isConfigured => (_apiKey() ?? '').isNotEmpty;

  static String _athlete(String athlete) => Uri.encodeComponent(athlete.trim().isEmpty ? '0' : athlete.trim());

  Future<JsonValue> _send(String method, String path, {Object? body}) async {
    final key = _apiKey();
    if (key == null || key.isEmpty) throw const IntervalsError('Kein API-Key von intervals.icu hinterlegt.');
    final response = await _transport.send(
      HttpRequest(
        method: method,
        url: base.resolve(path),
        headers: {
          'Authorization': 'Basic ${base64Encode(utf8.encode('API_KEY:$key'))}',
          'Accept': 'application/json',
          if (body != null) 'Content-Type': 'application/json',
        },
        body: body == null ? null : utf8.encode(jsonEncode(body)),
      ),
    );
    if (response.status == 401 || response.status == 403) {
      throw const IntervalsError('intervals.icu lehnt den API-Key ab – bitte prüfen.');
    }
    if (response.status == 404) throw const IntervalsError('Athleten-ID bei intervals.icu nicht gefunden.');
    if (!response.isSuccess) throw IntervalsError('intervals.icu antwortet mit Status ${response.status}.');
    if (response.body.isEmpty) return const JsonValue(null);
    try {
      return JsonValue(jsonDecode(utf8.decode(response.body)));
    } on FormatException {
      return const JsonValue(null);
    }
  }

  /// Name des Athleten (Verbindung prüfen).
  Future<String?> athleteName({String athlete = '0'}) async =>
      (await _send('GET', 'athlete/${_athlete(athlete)}'))['name']?.stringValue;

  /// Geplantes Rad-Workout am [day] aus einer Zwift-Datei; liefert die ID des Kalendereintrags.
  Future<int?> createRide({
    required String athlete,
    required CalendarDay day,
    required String name,
    required String zwo,
  }) async {
    final json = await _send(
      'POST',
      'athlete/${_athlete(athlete)}/events',
      body: {
        'category': 'WORKOUT',
        'type': 'Ride',
        'start_date_local': '${day.iso}T00:00:00',
        'name': name,
        'filename': '${day.iso}-${name.replaceAll(RegExp('[^A-Za-z0-9]+'), '-')}.zwo',
        'file_contents': zwo,
      },
    );
    return json['id']?.doubleValue?.toInt();
  }

  Future<void> deleteEvent({required String athlete, required int id}) =>
      _send('DELETE', 'athlete/${_athlete(athlete)}/events/$id');
}
