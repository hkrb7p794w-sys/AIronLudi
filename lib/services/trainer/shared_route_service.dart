import 'dart:convert';
import 'dart:typed_data';

import 'package:coach_core/coach_core.dart';

import '../account/account_service.dart';
import '../ai/ai_client.dart';
import 'indoor_route_store.dart';

/// Geteilte Strecken in AIronQuads über den Worker (`worker/src/shared-routes.ts`, Wunsch vom 15.12.2026): Jede eigene
/// Strecke (GPX-Datei, Rennstrecke, Routenplaner) ist für alle mit AIronLudi-Konto sichtbar, außer sie steht auf „Nur
/// für mich“; Strecken von anderen lassen sich laden und fahren. Ohne Konto bleibt alles auf dem Gerät.
class SharedRouteService {
  SharedRouteService({required this._ai, required this._account, required this._store});

  final AIClient _ai;
  final AccountService _account;
  final IndoorRouteStore _store;

  bool get isAvailable => _account.isSignedIn;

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

  static SharedRoute _route(List<int> data) => SharedRoute.fromJson(_object(data)['route']) ?? _unexpected();

  /// Fehlercode, wenn der Worker geteilte Strecken noch nicht kennt (vor Version 0.9.0).
  static const unsupported = 'routes_unsupported';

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
      // Ältere Worker antworten auf `/v1/routes` mit 404 ohne Fehlercode.
      if (error.status != 404 || error.code != null) rethrow;
      throw AIClientError.http(
        404,
        tr('Der Worker kennt geteilte Strecken noch nicht. Bitte den Worker aktualisieren (ab Version 0.9.0).'),
        code: unsupported,
      );
    }
  }

  /// Alle geteilten Strecken ohne Punkte, neueste zuerst (eigene mit `mine`).
  Future<List<SharedRoute>> list() async {
    final json = _object(await _send('v1/routes', method: 'GET'));
    return listStrict(json['routes'], SharedRoute.fromJson) ?? _unexpected();
  }

  /// Eine Strecke mit Punkten.
  Future<SharedRoute> fetch(String id) async => _route(await _send('v1/routes/$id', method: 'GET'));

  /// Strecke teilen; hat sie schon jemand anderes geteilt, kommt dessen Eintrag zurück (`mine` falsch).
  Future<SharedRoute> share(String id, Map<String, Object?> request) async =>
      _route(await _send('v1/routes/$id', method: 'PUT', body: request));

  /// Nicht mehr teilen; schon entfernt gilt als erledigt.
  Future<void> unshare(String id) async {
    try {
      await _send('v1/routes/$id', method: 'DELETE');
    } on AIHttpError catch (error) {
      if (error.status != 404) rethrow;
    }
  }

  /// Teilt alle eigenen Strecken, die noch nicht geteilt sind – auch die, die vor dieser Funktion gespeichert wurden
  /// (beim Start und Zurückkehren der App, beim Öffnen der Strecken und nach jedem Import). Gibt zurück, wie viele
  /// Einträge sich geändert haben. Netzfehler brechen ab (nächster Versuch beim nächsten Mal); kennt der Worker
  /// geteilte Strecken noch nicht, passiert nichts.
  Future<int> shareOwn() async {
    if (!isAvailable) return 0;
    var changed = 0;
    for (final saved in await _store.list()) {
      if (!saved.needsSharing) continue;
      try {
        // Ungeglättet: Wer die Strecke lädt, glättet selbst.
        final route = await _store.load(saved, smoothing: 0);
        final answer = await share(
          saved.id,
          SharedRoute.request(route, title: saved.title, elevationGain: saved.elevationGain, courseId: saved.courseId),
        );
        await _store.update(
          saved.copyWith(sharedId: () => answer.id, sharedBy: () => answer.mine ? null : answer.byName),
        );
      } on AIHttpError catch (error) {
        if (error.code == unsupported) return changed;
        switch (error.status) {
          // Schon geteilt von jemandem, mit dem eine Sperre besteht: gilt als geteilt, ohne Namen.
          case 409:
            await _store.update(saved.copyWith(sharedId: () => saved.id, sharedBy: () => ''));
          // Kaputt oder zu groß: diese auslassen, die übrigen trotzdem teilen.
          case 400 || 413:
            continue;
          default:
            rethrow;
        }
      }
      changed++;
    }
    return changed;
  }

  /// „Nur für mich“ ein- oder ausschalten. Eingeschaltet verschwindet die eigene Strecke vom Server (braucht das
  /// Konto), ausgeschaltet wird sie gleich wieder geteilt. Gibt den neuen Eintrag zurück.
  Future<SavedIndoorRoute> setPrivate(SavedIndoorRoute saved, {required bool private}) async {
    if (!private) {
      final updated = saved.copyWith(private: false);
      await _store.update(updated);
      try {
        await shareOwn();
      } on Object {
        // Wird beim nächsten Öffnen der Strecken geteilt.
      }
      return (await _store.list()).where((route) => route.id == saved.id).firstOrNull ?? updated;
    }
    if (saved.sharedId case final id? when saved.isOwn) {
      if (!isAvailable) throw AIClientError.signedOut;
      await unshare(id);
    }
    final updated = saved.copyWith(private: true, sharedId: () => null);
    await _store.update(updated);
    return updated;
  }

  /// Strecke löschen; eine selbst geteilte verschwindet auch für alle anderen (mit Konto, sonst nur hier).
  Future<void> delete(SavedIndoorRoute saved) async {
    if (saved.sharedId case final id? when saved.isOwn && isAvailable) await unshare(id);
    await _store.delete(saved.id);
  }

  /// Strecke von jemand anderem laden und speichern (mit Rennen und Namen).
  Future<SavedIndoorRoute> download(SharedRoute shared) async {
    final full = await fetch(shared.id);
    final route = full.decode();
    if (route == null) throw AIClientError.network(tr('Die geteilte Strecke ist beschädigt.'));
    return _store.importShared(full, route);
  }
}
