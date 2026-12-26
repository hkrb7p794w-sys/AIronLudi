/// Squads in AIronQuads: gemeinsam mit Freunden auf derselben Strecke oder im selben Workout fahren (Worker
/// `worker/src/squads.ts`; Workouts in [SquadWorkout], jede Person nach ihrer eigenen FTP).
///
/// Auf einer Strecke fahren alle dieselbe: Wer den Squad erstellt, schickt sie kodiert mit ([SquadRoute]) und fährt selbst die
/// wieder entpackte Fassung, damit die Meter bei allen gleich zählen. Während der Fahrt meldet jede App ihren Stand
/// ([SquadRiderState]) und bekommt die der anderen zurück; Abstände rechnet [SquadGap].
library;

import '../calendar/calendar_day.dart';
import '../l10n/l10n.dart';
import '../routes/geo.dart';
import '../social/social.dart';
import '../units/units.dart';
import '../util/german_format.dart';
import '../util/url_query.dart';
import 'indoor_route.dart';
import 'ride_goal.dart';
import 'squad_workout.dart';

/// Code eines Squads: sechs Zeichen ohne 0/O und 1/I (wie im Worker).
abstract final class SquadCode {
  static const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const length = 6;

  /// Großbuchstaben, ohne Leer- und Trennzeichen („abc-234“ → „ABC234“).
  static String normalize(String value) => value.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

  static bool isValid(String code) => code.length == length && code.split('').every(alphabet.contains);

  /// Zum Vorlesen und Abtippen in zwei Gruppen („ABC 234“).
  static String display(String code) => code.length == length ? '${code.substring(0, 3)} ${code.substring(3)}' : code;
}

/// Link zu einem Squad: `coach://squad?worker=…&code=…` (Android `ironludi://`), zum Teilen die Seite `/q/<code>`.
final class SquadLink {
  const SquadLink({required this.workerURL, required this.code});

  static const schemes = {'coach', 'ironludi'};

  final String workerURL;
  final String code;

  static SquadLink? fromUri(Uri url) {
    if (!schemes.contains(url.scheme) || url.host != 'squad') return null;
    final items = queryItems(url);
    var worker = (items['worker'] ?? '').trim();
    while (worker.endsWith('/')) {
      worker = worker.substring(0, worker.length - 1);
    }
    final code = SquadCode.normalize(items['code'] ?? '');
    if (!worker.startsWith('https://') || urlHost(worker) == null || !SquadCode.isValid(code)) return null;
    return SquadLink(workerURL: worker, code: code);
  }

  String? get host => urlHost(workerURL);

  /// Gehört der Link zum eingestellten Worker? Sonst kennt dieser Server weder Konto noch Squad.
  bool matches(String currentURL) => urlHost(currentURL) == host;

  /// Seite des Workers zum Weitergeben (funktioniert in jeder Nachrichten-App).
  static Uri? shareURL({required String workerURL, required String code}) {
    final base = Uri.tryParse(workerURL);
    if (base == null || base.host.isEmpty) return null;
    final path = base.path.endsWith('/') ? '${base.path}q/$code' : '${base.path}/q/$code';
    return base.replace(path: path);
  }
}

/// Strecke im Squad: Punkte als Polyline (Genauigkeit 5, ≈ 1 m), Höhen in Dezimetern als Polyline-Zahlen.
abstract final class SquadRoute {
  /// Höchstens so viele Punkte (≈ 30 KB auch für eine Langdistanz).
  static const maxPoints = 4000;

  static ({String polyline, String elevations}) encode(IndoorRoute route) {
    var points = [for (final point in route.points) point.geo];
    if (points.length > maxPoints) points = Geo.thin(Geo.simplify(points, 1), maxPoints);
    final elevations = route.hasElevation
        ? _encodeInts([for (final point in points) ((point.elevation ?? 0) * 10).round()])
        : '';
    return (polyline: Geo.encodePolyline(points, precision: 5), elevations: elevations);
  }

  /// Entpackt die Strecke; `null`, wenn sie kaputt ist.
  static IndoorRoute? decode({required String polyline, required String elevations, required String title}) {
    final points = Geo.decodePolyline(polyline, precision: 5);
    final heights = elevations.isEmpty ? const <int>[] : _decodeInts(elevations);
    if (points.length < 2 || (heights.isNotEmpty && heights.length != points.length)) return null;
    try {
      return IndoorRoute.fromPoints([
        for (var index = 0; index < points.length; index++)
          heights.isEmpty ? points[index] : points[index].withElevation(heights[index] / 10),
      ], title: title);
    } on Object {
      return null;
    }
  }

  /// Wie die Strecke im Squad ankommt (zum Fahren für alle, auch für wen ihn erstellt).
  static IndoorRoute? roundTrip(IndoorRoute route) {
    final encoded = encode(route);
    return decode(polyline: encoded.polyline, elevations: encoded.elevations, title: route.title);
  }

  static String _encodeInts(List<int> values) {
    final buffer = StringBuffer();
    var last = 0;
    for (final value in values) {
      final delta = value - last;
      last = value;
      var rest = delta < 0 ? ~(delta << 1) : delta << 1;
      while (rest >= 0x20) {
        buffer.writeCharCode((0x20 | (rest & 0x1F)) + 63);
        rest >>= 5;
      }
      buffer.writeCharCode(rest + 63);
    }
    return buffer.toString();
  }

  static List<int> _decodeInts(String encoded) {
    final values = <int>[];
    var index = 0;
    var value = 0;
    while (index < encoded.length) {
      var result = 0;
      var shift = 0;
      while (index < encoded.length) {
        final byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1F) << shift;
        shift += 5;
        if (byte < 0x20) break;
      }
      value += (result & 1) != 0 ? ~(result >> 1) : result >> 1;
      values.add(value);
    }
    return values;
  }
}

/// Eigener Stand während der Fahrt; W/kg nur, wenn die Person es teilt (verrät mit den Watt ungefähr das Gewicht).
final class SquadRiderState {
  const SquadRiderState({
    required this.meters,
    required this.watts,
    required this.speedKmh,
    required this.elapsed,
    this.wattsPerKilogram,
    this.target,
    this.finished = false,
  });

  final double meters;
  final int watts;

  /// Eigene Ziel-Watt im Workout (im Squad mit Workout: wie nah alle an ihrem Ziel sind).
  final int? target;
  final double speedKmh;
  final int elapsed;
  final double? wattsPerKilogram;
  final bool finished;

  Map<String, Object?> toJson() {
    final wkg = wattsPerKilogram;
    return {
      'meters': (meters * 10).round() / 10,
      'watts': watts,
      'speed': (speedKmh * 10).round() / 10,
      'elapsed': elapsed,
      'wkg': ?wkg == null ? null : (wkg * 10).round() / 10,
      'target': ?target,
      'finished': finished,
    };
  }

  static SquadRiderState? fromJson(Object? json) {
    if (json is! Map) return null;
    final (meters, watts, speed, elapsed, wkg, target) = (
      json['meters'],
      json['watts'],
      json['speed'],
      json['elapsed'],
      json['wkg'],
      json['target'],
    );
    if (meters is! num ||
        watts is! num ||
        speed is! num ||
        elapsed is! num ||
        (wkg != null && wkg is! num) ||
        (target != null && target is! num)) {
      return null;
    }
    return SquadRiderState(
      meters: meters.toDouble(),
      watts: watts.round(),
      speedKmh: speed.toDouble(),
      elapsed: elapsed.round(),
      wattsPerKilogram: (wkg as num?)?.toDouble(),
      target: (target as num?)?.round(),
      finished: json['finished'] == true,
    );
  }
}

enum SquadStatus { joined, invited, none }

/// Mitglied mit letztem Stand; [age] Sekunden seit der letzten Meldung (Uhr des Workers).
final class SquadMember {
  const SquadMember({
    required this.username,
    required this.displayName,
    required this.status,
    this.isHost = false,
    this.state,
    this.age,
  });

  /// Ohne Meldung seit so vielen Sekunden gilt die Verbindung als weg.
  static const staleSeconds = 15;

  final String username;
  final String displayName;
  final SquadStatus status;
  final bool isHost;
  final SquadRiderState? state;
  final int? age;

  SocialPerson get person => SocialPerson(username: username, displayName: displayName);

  bool get isStale => age != null && age! > staleSeconds;

  String get name => displayName.isNotEmpty ? displayName : username;

  static SquadMember? fromJson(Object? json) {
    if (json is! Map) return null;
    final (username, displayName, status) = (json['username'], json['displayName'], json['status']);
    if (username is! String || displayName is! String || status is! String) return null;
    final state = json['state'] == null ? null : SquadRiderState.fromJson(json['state']);
    if (json['state'] != null && state == null) return null;
    return SquadMember(
      username: username,
      displayName: displayName,
      status: SquadStatus.values.asNameMap()[status] ?? SquadStatus.none,
      isHost: json['host'] == true,
      state: state,
      age: (json['age'] as num?)?.round(),
    );
  }
}

/// Squad, wie ihn der Worker liefert. [startsIn]: Sekunden bis zum gemeinsamen Start (negativ: läuft seit), `null`
/// ohne Start. Ein Event ([isPlanned]) hat von Anfang an eine feste Startzeit; offene Events ([isPublic]) sehen alle mit
/// Konto auf demselben Server.
final class Squad {
  const Squad({
    required this.code,
    required this.title,
    required this.host,
    required this.isHost,
    required this.status,
    required this.startsIn,
    required this.length,
    required this.isLoop,
    required this.limit,
    required this.members,
    this.route,
    this.hasRoute = true,
    this.workoutTitle,
    this.workout,
    this.isPublic = false,
    this.isPlanned = false,
  });

  final String code;
  final String title;
  final SocialPerson? host;
  final bool isHost;
  final SquadStatus status;
  final int? startsIn;
  final double length;
  final bool isLoop;
  final RideLimit limit;
  final List<SquadMember> members;
  final ({String polyline, String elevations})? route;

  /// Mit Strecke; ohne fahren alle nur das Workout (im ERG).
  final bool hasRoute;

  /// Titel des Workouts (auch in der Liste, wo das Workout selbst fehlt).
  final String? workoutTitle;

  /// Workout zum Fahren; `null` ohne oder in der Liste.
  final SquadWorkout? workout;

  /// Offenes Event: für alle mit Konto in der Liste, beitreten ohne Code.
  final bool isPublic;

  /// Event mit fester Startzeit (statt Start durch die Person, die ihn erstellt hat).
  final bool isPlanned;

  List<SquadMember> get joined => [
    for (final member in members)
      if (member.status == SquadStatus.joined) member,
  ];

  Squad copyWith({int? Function()? startsIn, List<SquadMember>? members}) => Squad(
    code: code,
    title: title,
    host: host,
    isHost: isHost,
    status: status,
    startsIn: startsIn == null ? this.startsIn : startsIn(),
    length: length,
    isLoop: isLoop,
    limit: limit,
    members: members ?? this.members,
    route: route,
    hasRoute: hasRoute,
    workoutTitle: workoutTitle,
    workout: workout,
    isPublic: isPublic,
    isPlanned: isPlanned,
  );

  /// Strecke zum Fahren; `null` ohne mitgelieferte Strecke oder wenn sie kaputt ist.
  IndoorRoute? decodeRoute() {
    final route = this.route;
    return route == null
        ? null
        : SquadRoute.decode(polyline: route.polyline, elevations: route.elevations, title: title);
  }

  /// Anfrage zum Erstellen: Strecke wie im Squad mit Ziel aus „Wie weit?“, Workout oder beides, Einladungen an
  /// Freunde; als Event mit Start in [startsIn] Sekunden, auf Wunsch offen für alle mit Konto.
  static Map<String, Object?> createRequest({
    IndoorRoute? route,
    RideLimit limit = (meters: null, seconds: null),
    SquadWorkout? workout,
    required List<String> invite,
    int? startsIn,
    bool isPublic = false,
  }) {
    final encoded = route == null ? null : SquadRoute.encode(route);
    return {
      'title': route?.title ?? workout?.title ?? 'Squad',
      if (route != null && encoded != null)
        'route': {
          'polyline': encoded.polyline,
          'elevations': encoded.elevations,
          'length': route.length.round(),
          'loop': route.isLoop,
          'limit': {'meters': ?limit.meters?.round(), 'seconds': ?limit.seconds},
        },
      'workout': ?workout?.toJson(),
      'invite': invite,
      'startsIn': ?startsIn,
      if (startsIn != null && isPublic) 'public': true,
    };
  }

  static Squad? fromJson(Object? json) {
    if (json is! Map) return null;
    final (code, title, length, status, members) = (
      json['code'],
      json['title'],
      json['length'],
      json['status'],
      json['members'],
    );
    if (code is! String || title is! String || length is! num || status is! String || members is! List) return null;
    final list = [for (final member in members) SquadMember.fromJson(member)];
    if (list.contains(null)) return null;
    final host = json['host'] is Map ? SocialPerson.fromJson(json['host']) : null;
    final limit = json['limit'] is Map ? json['limit'] as Map : const <String, Object?>{};
    final route = json['route'];
    return Squad(
      code: code,
      title: title,
      host: host,
      isHost: json['isHost'] == true,
      status: SquadStatus.values.asNameMap()[status] ?? SquadStatus.none,
      startsIn: (json['startsIn'] as num?)?.round(),
      length: length.toDouble(),
      isLoop: json['loop'] == true,
      limit: (meters: (limit['meters'] as num?)?.toDouble(), seconds: (limit['seconds'] as num?)?.round()),
      members: list.nonNulls.toList(),
      route: route is Map && route['polyline'] is String && route['elevations'] is String
          ? (polyline: route['polyline'] as String, elevations: route['elevations'] as String)
          : null,
      hasRoute: json['hasRoute'] != false,
      workoutTitle: json['workoutTitle'] is String ? json['workoutTitle'] as String : null,
      workout: json['workout'] == null ? null : SquadWorkout.fromJson(json['workout']),
      isPublic: json['public'] == true,
      isPlanned: json['planned'] == true,
    );
  }
}

/// Events: Grenzen wie im Worker und Zeitangaben auf Deutsch („Heute, 18:30“, „Sa., 20.12., 9:00“).
abstract final class SquadEvent {
  /// Start frühestens so weit voraus (Zeit zum Beitreten), höchstens 14 Tage (Grenze des Workers).
  static const minLead = Duration(minutes: 5);
  static const maxLead = Duration(days: 14);

  /// Erinnerung so lange vor dem Start (Trainer verbinden, Wartebereich öffnen).
  static const reminderLead = Duration(minutes: 10);

  /// Mitteilung zur Erinnerung: Kennung `coach.squadEvent.<Code>`, Art in `info['kind']`.
  static const reminderPrefix = 'coach.squadEvent.';
  static const reminderKind = 'squadEvent';

  static const _weekdays = ['Mo.', 'Di.', 'Mi.', 'Do.', 'Fr.', 'Sa.', 'So.'];

  static const _englishWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  static String _time(DateTime value) => GermanFormat.clock(value.hour, value.minute);

  /// Tag des Starts: „heute“, „morgen“ oder „Sa., 20.12.“.
  static String _day(DateTime start, DateTime now) {
    final day = DateTime(start.year, start.month, start.day);
    final today = DateTime(now.year, now.month, now.day);
    return switch ((day.difference(today).inHours / 24).round()) {
      0 => tr('heute'),
      1 => tr('morgen'),
      _ => L10n.pick(
        german: '${_weekdays[start.weekday - 1]}, ${start.day}.${start.month}.',
        english: '${_englishWeekdays[start.weekday - 1]} ${GermanFormat.dayMonth(CalendarDay.fromDate(start))}',
      ),
    };
  }

  /// Startzeit in Ortszeit für Listen: „Heute, 18:30“, „Morgen, 9:00“, sonst „Sa., 20.12., 9:00“.
  static String startLabel(DateTime start, {required DateTime now}) {
    final day = _day(start, now);
    return '${day[0].toUpperCase()}${day.substring(1)}, ${_time(start)}';
  }

  /// Wartezeit im Wartebereich: ab einer Stunde „Start heute um 18:30“, darunter „Start in 12:34“ bzw. „Start in
  /// 42 s“; `null` ab dem Start.
  static String? waitLabel(int seconds, {required DateTime now}) {
    if (seconds <= 0) return null;
    if (seconds >= 3600) {
      final start = now.add(Duration(seconds: seconds));
      return tr('Start {0} um {1}', [_day(start, now), _time(start)]);
    }
    if (seconds > 60) return tr('Start in {0}', ['${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}']);
    return tr('Start in {0}', ['$seconds s']);
  }

  /// Wann an den Start erinnern; `null`, wenn das schon vorbei ist.
  static DateTime? reminderAt(DateTime start, {required DateTime now}) {
    final at = start.subtract(reminderLead);
    return at.isAfter(now) ? at : null;
  }

  /// Ist [start] als Startzeit erlaubt (zwischen [minLead] und [maxLead] ab [now])?
  static bool isValidStart(DateTime start, {required DateTime now}) {
    final lead = start.difference(now);
    return lead >= minLead && lead <= maxLead;
  }
}

/// Abstand zu einer anderen Person im Squad: Meter (positiv = du vorn) und Sekunden bei deren bzw. deiner
/// Geschwindigkeit.
abstract final class SquadGap {
  /// Unter dieser Geschwindigkeit (km/h) lässt sich keine Zeit schätzen.
  static const minSpeed = 5.0;

  static ({double meters, int? seconds}) between({
    required double myMeters,
    required double mySpeedKmh,
    required SquadRiderState other,
  }) {
    final meters = myMeters - other.meters;
    // Wer hinten fährt, braucht für den Abstand ungefähr seine eigene Geschwindigkeit.
    final speed = meters >= 0 ? other.speedKmh : mySpeedKmh;
    final seconds = speed < minSpeed ? null : (meters.abs() / (speed / 3.6)).round() * meters.sign.toInt();
    return (meters: meters, seconds: seconds);
  }

  /// Reihenfolge nach gefahrener Strecke (bei Zeitzielen) bzw. Ankunft: Wer im Ziel ist, steht vorn, schneller zuerst.
  static List<T> ranked<T>(List<T> riders, SquadRiderState? Function(T rider) state) {
    final sorted = [...riders];
    sorted.sort((a, b) {
      final (first, second) = (state(a), state(b));
      if (first == null || second == null) return first == null ? (second == null ? 0 : 1) : -1;
      if (first.finished && second.finished) return first.elapsed.compareTo(second.elapsed);
      if (first.finished != second.finished) return first.finished ? -1 : 1;
      return second.meters.compareTo(first.meters);
    });
    return sorted;
  }

  /// „120 m“ bzw. „1,2 km“.
  static String meters(double value) {
    final abs = value.abs();
    if (Units.isImperial) return Units.distance(abs);
    if (abs < 1000) return '${abs.round()} m';
    final km = (abs / 100).round() / 10;
    return '${GermanFormat.mark(km.toStringAsFixed(km.truncateToDouble() == km ? 0 : 1))} km';
  }

  /// Geschätzte Zeit als „0:14“.
  static String clock(int seconds) {
    final abs = seconds.abs();
    return '${abs ~/ 60}:${(abs % 60).toString().padLeft(2, '0')}';
  }
}
