// Kleines Android-Gerät (360 × 640 dp) mit großer Schrift (1,3): Texte, die der Prüfstand als abgeschnitten
// gemeldet hat, passen jetzt (Verbesserungen Punkt 13). Gemessen mit der Schrift des Prüfstands (Inter), weil die
// Testschrift jedes Zeichen ein Geviert breit setzt.
import 'dart:io';

import 'package:aironludi/app/theme.dart';
import 'package:aironludi/features/activities/activity_parts.dart';
import 'package:aironludi/features/routes/address_field.dart';
import 'package:aironludi/ui/components.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../app_test.dart' show app;

void _smallDeviceLargeText(WidgetTester tester) {
  tester.view.physicalSize = const Size(720, 1280);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
  });
}

/// Sichtbare Texte, die mit Auslassungspunkten oder nach `maxLines` enden (wie im Prüfstand).
List<String> _truncated(WidgetTester tester) => [
  for (final element in find.byType(RichText).evaluate())
    if (element.renderObject case final RenderParagraph paragraph when paragraph.didExceedMaxLines)
      paragraph.text.toPlainText(),
];

Widget _page(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(
    body: ListView(
      children: [
        FormSection(children: [child]),
      ],
    ),
  ),
);

Future<void> _loadInter() async {
  final weights = [
    for (final w in [400, 500, 600, 700]) File('test/screenshots/fonts/Inter-$w.ttf').readAsBytesSync(),
  ];
  for (final family in ['Roboto', 'Inter', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final bytes in weights) {
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await _loadInter();
  });

  testWidgets('Verlauf: „Intervalle 6 × 800 m“ bricht um statt abgeschnitten zu werden', (tester) async {
    _smallDeviceLargeText(tester);
    final entry = FeedEntry(
      id: '1',
      day: CalendarDay.today(),
      sortKey: '2026-12-09 07:00:00',
      title: 'Intervalle 6 × 800 m',
      sport: ActivitySport.run,
      sources: const [ActivitySource.garmin],
      activity: null,
      gym: null,
      values: const ['48 min', '9,6 km'],
      intensity: null,
      planned: null,
    );
    await tester.pumpWidget(_page(FeedRow(entry: entry, onTap: () {})));
    expect(find.text('Intervalle 6 × 800 m'), findsOneWidget);
    expect(_truncated(tester), isEmpty);
  });

  testWidgets('Routenplaner: Platzhalter „Startadresse oder Ort“ passt bei großer Schrift', (tester) async {
    _smallDeviceLargeText(tester);
    final scope = await tester.runAsync(() => app(onboarded: true)) as UncontrolledProviderScope;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope.container,
        child: _page(
          AddressField(hint: 'Startadresse oder Ort', icon: Icons.flag, color: Colors.green, onSelected: (_) {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Startadresse oder Ort'), findsOneWidget);
    expect(_truncated(tester), isEmpty);
  });
}
