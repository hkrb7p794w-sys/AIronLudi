import 'dart:convert';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';

import '../account/account_service.dart';
import '../ai/ai_client.dart';

/// Squads in AIronQuads über den Worker (`worker/src/squads.ts`): erstellen, beitreten, gemeinsam starten und während der Fahrt
/// Stände tauschen. Nur mit Konto (Sitzung).
final class SquadService {
  SquadService({required this._ai, required this._account});

  final AIClient _ai;
  final AccountService _account;

  bool get isAvailable => _account.isSignedIn;

  /// Eigener Benutzername (für „du“ in der Liste).
  String? get username => _account.account?.username;

  String get workerURL => _ai.workerURL;

  static Never _unexpected() => throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));

  static Map<Object?, Object?> _object(List<int> data) {
    try {
      final json = jsonDecode(utf8.decode(data));
      if (json is Map) return json;
    } on FormatException {
      // unten
    }
    _unexpected();
  }

  static Squad _squad(List<int> data) => Squad.fromJson(_object(data)['squad']) ?? _unexpected();

  Future<Uint8List> _send(String path, {required String method, Object? body}) => _ai.send(
    path,
    method: method,
    body: body == null ? null : utf8.encode(jsonEncode(body)),
    timeout: const Duration(seconds: 15),
    auth: AIAuth.session,
  );

  /// Offene Squads, in denen du dabei oder eingeladen bist, und offene Events aller mit Konto (ein Worker vor
  /// Version 0.10.0 liefert keine Events).
  Future<({List<Squad> squads, List<Squad> events})> list() async {
    final json = _object(await _send('v1/squads', method: 'GET'));
    final squads = listStrict(json['squads'], Squad.fromJson) ?? _unexpected();
    final events = json['events'] == null
        ? const <Squad>[]
        : listStrict(json['events'], Squad.fromJson) ?? _unexpected();
    return (squads: squads, events: events);
  }

  /// Neuer Squad mit Strecke, Workout oder beidem; mit [startsIn] als Event mit fester Startzeit, auf Wunsch offen
  /// für alle mit Konto.
  Future<Squad> create({
    IndoorRoute? route,
    RideLimit limit = (meters: null, seconds: null),
    SquadWorkout? workout,
    List<String> invite = const [],
    int? startsIn,
    bool isPublic = false,
  }) async {
    final squad = _squad(
      await _send(
        'v1/squads',
        method: 'POST',
        body: Squad.createRequest(
          route: route,
          limit: limit,
          workout: workout,
          invite: invite,
          startsIn: startsIn,
          isPublic: isPublic,
        ),
      ),
    );
    if (startsIn == null || squad.isPlanned) return squad;
    // Ein älterer Worker übergeht die Startzeit und macht einen sofortigen Squad daraus: wieder beenden.
    try {
      await end(squad.code);
    } on AIClientError {
      // Er verfällt sonst nach zehn Stunden von selbst.
    }
    throw AIClientError.http(
      501,
      tr('Der Worker kennt Events noch nicht. Bitte den Worker aktualisieren (ab Version 0.10.0).'),
      code: 'events_unsupported',
    );
  }

  Future<Squad> open(String code) async => _squad(await _send('v1/squads/$code', method: 'GET'));

  Future<Squad> join(String code) async => _squad(await _send('v1/squads/$code/join', method: 'POST', body: {}));

  Future<Squad> invite(String code, List<String> usernames) async =>
      _squad(await _send('v1/squads/$code/invite', method: 'POST', body: {'invite': usernames}));

  Future<Squad> start(String code, {int delay = 10}) async =>
      _squad(await _send('v1/squads/$code/start', method: 'POST', body: {'delay': delay}));

  /// Eigenen Stand melden; zurück kommen alle Stände und der Abstand zum Start.
  Future<({int? startsIn, List<SquadMember> members})> report(String code, SquadRiderState state) async {
    final json = _object(await _send('v1/squads/$code/state', method: 'PUT', body: state.toJson()));
    final members = listStrict(json['members'], SquadMember.fromJson) ?? _unexpected();
    return (startsIn: (json['startsIn'] as num?)?.round(), members: members);
  }

  Future<void> leave(String code) => _send('v1/squads/$code/membership', method: 'DELETE');

  Future<void> end(String code) => _send('v1/squads/$code', method: 'DELETE');
}
