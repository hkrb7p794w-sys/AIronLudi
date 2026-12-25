import 'dart:convert';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';

import '../account/account_service.dart';
import '../ai/ai_client.dart';

/// Workouts mit Freunden teilen (Worker `worker/src/shared-workouts.ts`, Auftrag vom 23.12.2026); nur mit Konto und nur,
/// was ausdrücklich geteilt wird.
class SharedWorkoutService {
  SharedWorkoutService({required this._ai, required this._account});

  final AIClient _ai;
  final AccountService _account;

  bool get isAvailable => _account.isSignedIn;

  static Never _unexpected() => throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));

  Future<Uint8List> _send(String path, {required String method, Object? body}) async {
    try {
      return await _ai.send(
        path,
        method: method,
        body: body == null ? null : utf8.encode(jsonEncode(body)),
        timeout: const Duration(seconds: 20),
        auth: AIAuth.session,
      );
    } on AIHttpError catch (error) {
      // Ältere Worker antworten auf `/v1/workouts` mit 404 ohne Fehlercode.
      if (error.status != 404 || error.code != null) rethrow;
      throw AIClientError.http(
        404,
        tr('Der Worker kennt geteilte Workouts noch nicht. Bitte den Worker aktualisieren (ab Version 0.14.0).'),
        code: 'workouts_unsupported',
      );
    }
  }

  /// Eigene geteilte und die der Freunde, neueste zuerst.
  Future<List<SharedWorkout>> list() async {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(await _send('v1/workouts', method: 'GET')));
    } on FormatException {
      _unexpected();
    }
    final items = json is Map ? json['workouts'] : null;
    if (items is! List) _unexpected();
    // Ein unlesbares Workout blendet die übrigen nicht aus.
    return [for (final item in items) ?SharedWorkout.fromJson(item)];
  }

  /// Teilen bzw. den geteilten Stand ersetzen.
  Future<void> share(CustomWorkout workout) => _send(
    'v1/workouts/${Uri.encodeComponent(SharedWorkout.serverId(workout.id))}',
    method: 'PUT',
    body: SharedWorkout.request(workout),
  );

  Future<void> unshare(String id) =>
      _send('v1/workouts/${Uri.encodeComponent(SharedWorkout.serverId(id))}', method: 'DELETE');
}
