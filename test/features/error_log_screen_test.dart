// Fehlerprotokoll unter Ich › Technik › Diagnose: Einträge, Zahl in der Diagnose-Zeile, Leeren.
import 'dart:async';

import 'package:aironludi/features/settings/error_log_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  testWidgets('Einträge mit Ort und Zahl, ausklappbar, leeren', (tester) async {
    await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
    final log = container.read(errorLogProvider)
      ..record(StateError('Widget-Ordner nicht erreichbar'), StackTrace.current, context: 'Zurückkehren: Widgets')
      ..record(StateError('Widget-Ordner nicht erreichbar'), null, context: 'Zurückkehren: Widgets');
    expect(errorLogSummary(log.entries), '1 Eintrag');

    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => const ErrorLogScreen())),
    );
    await tester.pumpAndSettle();
    expect(find.text('StateError: Bad state: Widget-Ordner nicht erreichbar'), findsOneWidget);
    expect(find.textContaining('Zurückkehren: Widgets · 2×'), findsOneWidget);
    expect(find.text('Protokoll teilen'), findsOneWidget);

    await tester.tap(find.text('Protokoll leeren'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Fehler aufgezeichnet'), findsOneWidget);
    expect(log.entries, isEmpty);
  });
}
