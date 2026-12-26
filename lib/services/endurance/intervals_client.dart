import 'dart:convert';

import 'package:coach_core/coach_core.dart';

import '../http/http_transport.dart';

/// Fehler von intervals.icu mit einer Meldung für die Person.
final class IntervalsError implements Exception {
  const IntervalsError(this.message, {this.status});

  final String message;
  final int? status;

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
    final (_, json) = await _sendRaw(
      method,
      base.resolve(path),
      contentType: body == null ? null : 'application/json',
      body: body == null ? null : utf8.encode(jsonEncode(body)),
    );
    return json;
  }

  Future<(int, JsonValue)> _sendRaw(String method, Uri url, {String? contentType, List<int>? body}) async {
    final key = _apiKey();
    if (key == null || key.isEmpty) throw IntervalsError(tr('Kein API-Key von intervals.icu hinterlegt.'));
    final response = await _transport.send(
      HttpRequest(
        method: method,
        url: url,
        headers: {
          'Authorization': 'Basic ${base64Encode(utf8.encode('API_KEY:$key'))}',
          'Accept': 'application/json',
          'Content-Type': ?contentType,
        },
        body: body,
      ),
    );
    if (response.status == 401 || response.status == 403) {
      throw IntervalsError(tr('intervals.icu lehnt den API-Key ab – bitte prüfen.'));
    }
    if (response.status == 404) {
      throw IntervalsError(tr('Athleten-ID bei intervals.icu nicht gefunden.'), status: 404);
    }
    if (!response.isSuccess) throw IntervalsError(tr('intervals.icu antwortet mit Status {0}.', [response.status]));
    if (response.body.isEmpty) return (response.status, const JsonValue(null));
    try {
      return (response.status, JsonValue(jsonDecode(utf8.decode(response.body))));
    } on FormatException {
      return (response.status, const JsonValue(null));
    }
  }

  /// Aktivität als Datei hochladen (FIT, `multipart/form-data` mit dem Teil `file`). `true` = neu angelegt, `false` =
  /// war schon vorhanden (intervals.icu erkennt doppelte Dateien an ihrem Inhalt).
  Future<bool> uploadActivity({
    required String athlete,
    required List<int> file,
    required String fileName,
    String? name,
  }) async {
    final boundary = 'aironludi-${DateTime.now().microsecondsSinceEpoch}';
    final safeName = fileName.replaceAll(RegExp(r'["\r\n]'), '');
    final body = [
      ...utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$safeName"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n',
      ),
      ...file,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];
    final url = base
        .resolve('athlete/${_athlete(athlete)}/activities')
        .replace(queryParameters: {'name': ?name, 'device_name': AppTerms.indoor});
    final (status, _) = await _sendRaw('POST', url, contentType: 'multipart/form-data; boundary=$boundary', body: body);
    return status == 201;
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

  /// Gibt es das Workout dort nicht mehr, ist das Ziel erreicht.
  Future<void> deleteEvent({required String athlete, required int id}) async {
    try {
      await _send('DELETE', 'athlete/${_athlete(athlete)}/events/$id');
    } on IntervalsError catch (error) {
      if (error.status != 404) rethrow;
    }
  }
}
