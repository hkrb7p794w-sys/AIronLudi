// Melden: Grund wählen, Fehler und Erfolg; Liste des Betreibers mit Entfernen und Behalten.
import 'dart:convert';

import 'package:aironludi/features/social/report_views.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/social/report_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeReports implements ReportService {
  final calls = <String>[];
  String? error;
  bool broken = false;
  List<ContentReport> reports = [];

  @override
  Future<void> report(ReportKind kind, String id, ReportReason reason) async {
    if (broken) throw StateError('errno 7');
    if (error case final message?) throw AIClientError.network(message);
    calls.add('${kind.name} $id ${reason.name}');
  }

  @override
  Future<List<ContentReport>> open() async {
    if (broken) throw StateError('errno 7');
    if (error case final message?) throw AIClientError.network(message);
    return reports;
  }

  @override
  Future<void> resolve(ContentReport report, {required bool remove, bool suspend = false}) async {
    calls.add('${report.id} ${remove ? 'weg' : 'bleibt'}${suspend ? ' gesperrt' : ''}');
    reports = [...reports.where((other) => other.id != report.id)];
  }
}

ContentReport _report(String id, {String kind = 'post', String excerpt = 'Unfug'}) => ContentReport.fromJson({
  'kind': kind,
  'id': id,
  'excerpt': excerpt,
  'count': 2,
  'reasons': ['spam', 'neu'],
  'author': {'username': 'ben', 'displayName': 'Ben'},
})!;

void main() {
  late _FakeReports service;

  setUp(() => service = _FakeReports());

  Future<void> open(WidgetTester tester, Widget home, {double scale = 1}) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [reportServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Fehler bleibt im Blatt stehen, danach klappt es; große Schrift ohne Überlauf', (tester) async {
    bool? sent;
    await open(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => sent = await showReportSheet(context, kind: ReportKind.comment, id: 'c1'),
            child: const Text('los'),
          ),
        ),
      ),
      scale: 2,
    );
    await tester.tap(find.text('los'));
    await tester.pumpAndSettle();
    expect(find.text('Kommentar melden'), findsOneWidget);
    service.error = 'Kein Netz.';
    await tester.tap(find.text('Beleidigung oder Hass'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nicht gemeldet. '), findsOneWidget);
    expect(sent, isNull);

    service.broken = true;
    await tester.ensureVisible(find.text('Beleidigung oder Hass'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beleidigung oder Hass'));
    await tester.pumpAndSettle();
    expect(find.text('Nicht gemeldet. Bitte versuche es noch einmal.'), findsOneWidget);
    service.broken = false;

    service.error = null;
    await tester.ensureVisible(find.text('Beleidigung oder Hass'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beleidigung oder Hass'));
    await tester.pumpAndSettle();
    expect(service.calls, ['comment c1 insult']);
    expect(sent, isTrue);
    expect(find.text('Gemeldet. Danke, wir prüfen das.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Betreiber: entfernen nach Rückfrage, behalten ohne, dann leer', (tester) async {
    service.reports = [_report('p1'), _report('a1', kind: 'person', excerpt: 'Böser Name')];
    await open(tester, const ReportsScreen());
    expect(find.textContaining('2 Meldungen: Werbung oder Spam, Etwas anderes'), findsWidgets);
    await tester.tap(find.text('Für alle entfernen'));
    await tester.pumpAndSettle();
    expect(service.calls, isEmpty);
    await tester.tap(find.text('Entfernen'));
    await tester.pumpAndSettle();
    expect(service.calls, ['p1 weg']);
    expect(find.text('Unfug'), findsNothing);
    expect(find.text('Namen zurücksetzen'), findsOneWidget);
    await tester.tap(find.text('Ist in Ordnung'));
    await tester.pumpAndSettle();
    expect(service.calls, ['p1 weg', 'a1 bleibt']);
    expect(find.text('Keine offenen Meldungen.'), findsOneWidget);
  });

  testWidgets('Betreiber: Konto sperren erst nach Rückfrage', (tester) async {
    service.reports = [_report('a1', kind: 'person', excerpt: 'Böser Name')];
    await open(tester, const ReportsScreen());
    await tester.tap(find.text('Konto sperren'));
    await tester.pumpAndSettle();
    expect(find.text('@ben sperren?'), findsOneWidget);
    expect(service.calls, isEmpty);
    await tester.tap(find.widgetWithText(TextButton, 'Konto sperren'));
    await tester.pumpAndSettle();
    expect(service.calls, ['a1 weg gesperrt']);
  });

  testWidgets('Betreiber: Fehler mit erneutem Versuch', (tester) async {
    service.error = 'Kein Netz.';
    await open(tester, const ReportsScreen());
    expect(find.text('Das hat nicht geklappt'), findsOneWidget);
    service.error = null;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Keine offenen Meldungen.'), findsOneWidget);
  });

  testWidgets('Betreiber: unbekannter Fehler wiederholt den Titel nicht', (tester) async {
    service.broken = true;
    await open(tester, const ReportsScreen());
    expect(find.text('Das hat nicht geklappt'), findsOneWidget);
    expect(find.text('Bitte versuche es noch einmal.'), findsOneWidget);
  });

  test('unbekannte Art einer neueren Version wird übergangen', () {
    expect(ContentReport.fromJson({'kind': 'video', 'id': 'x'}), isNull);
    expect(
      jsonEncode(ReportKind.values.map((kind) => kind.name).toList()),
      '["post","comment","route","event","person"]',
    );
  });
}
