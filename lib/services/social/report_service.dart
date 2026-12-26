import 'dart:convert';

import 'package:coach_core/coach_core.dart';

import '../ai/ai_client.dart';

/// Inhalte anderer melden (Worker `reports.ts`); der Betreiber sieht und entscheidet die offenen Meldungen.
class ReportService {
  const ReportService(this._ai);

  final AIClient _ai;

  Future<List<int>> _send(String path, {required String method, Object? body}) async {
    try {
      return await _ai.send(
        path,
        method: method,
        body: body == null ? null : utf8.encode(jsonEncode(body)),
        timeout: const Duration(seconds: 20),
        auth: AIAuth.session,
      );
    } on AIHttpError catch (error) {
      // Ältere Worker antworten mit 404 ohne Fehlercode.
      if (error.status != 404 || error.code != null) rethrow;
      throw AIClientError.http(
        404,
        tr('Der Worker kennt Meldungen noch nicht. Bitte den Worker aktualisieren (ab Version 0.17.0).'),
      );
    }
  }

  /// [id]: Beitrag, Kommentar, geteilte Strecke, Code des Events oder Benutzername.
  Future<void> report(ReportKind kind, String id, ReportReason reason) =>
      _send('v1/reports', method: 'POST', body: {'kind': kind.name, 'id': id, 'reason': reason.name});

  /// Offene Meldungen, älteste zuerst (nur Betreiber). Arten, die diese Version nicht kennt, fehlen.
  Future<List<ContentReport>> open() async {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(await _send('v1/reports', method: 'GET')));
    } on FormatException {
      throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));
    }
    if (json is! Map || json['reports'] is! List) throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));
    return (json['reports'] as List).map(ContentReport.fromJson).nonNulls.toList();
  }

  /// [suspend]: Das Konto der Verfasserin oder des Verfassers wird abgemeldet und kann sich nicht mehr anmelden.
  Future<void> resolve(ContentReport report, {required bool remove, bool suspend = false}) => _send(
    'v1/reports/resolve',
    method: 'POST',
    body: {'kind': report.kind.name, 'id': report.id, 'remove': remove, if (suspend) 'suspend': true},
  );
}
