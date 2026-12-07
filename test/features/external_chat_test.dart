// „Mit Claude auswerten“: Prompt samt Daten in die Zwischenablage, Claude öffnen, Antwort mit einem Tipp übernehmen.
import 'dart:async';

import 'package:aironludi/features/ai/coach_exchange.dart';
import 'package:aironludi/features/ai/prompt_library_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/share/external_chat_launcher.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_test.dart' show app;

/// Antwort, wie sie aus der Claude-App kopiert wird: Text, dann der Block.
const answer = '''Kernaussagen: Vor harten Tagen war der Schlaf kurz.

```ironludi
{"empfehlungen": [{"thema": "erholung", "betreff": "schlaf", "titel": "Vor harten Tagen früher schlafen",
  "text": "Vor Intervallen 8 Stunden Schlaf einplanen.", "richtung": "mehr", "prioritaet": 1, "gueltig_tage": 14,
  "begruendung": "Schlaf vor harten Tagen kurz"}], "modell": "Claude"}
```''';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  String? clipboard;
  late List<(Uri, LaunchMode)> opened;

  setUp(() {
    clipboard = null;
    opened = [];
  });

  Future<void> open(WidgetTester tester, {bool claudeOpens = true}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          clipboard = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        case 'Clipboard.getData':
          return clipboard == null ? null : {'text': clipboard};
        case 'Clipboard.hasStrings':
          return {'value': clipboard != null};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final launcher = ExternalChatLauncher(
      open: (url, mode) async {
        opened.add((url, mode));
        return claudeOpens;
      },
    );
    await tester.pumpWidget(
      await tester.runAsync(
        () => app(onboarded: true, overrides: [externalChatLauncherProvider.overrideWithValue(launcher)]),
      ) as Widget,
    );
    await tester.pumpAndSettle();
    unawaited(
      Navigator.of(tester.element(find.byType(LiquidTabBar)))
          .push(MaterialPageRoute<void>(builder: (_) => PromptDetailScreen(template: PromptLibrary.builtIn.first))),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  /// Im obersten Bildschirm ([screen]) bis zum Eintrag scrollen und tippen.
  Future<void> tap(WidgetTester tester, Finder finder, {Type screen = PromptDetailScreen}) async {
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, Finder finder) => tester.scrollUntilVisible(
    finder,
    300,
    scrollable: find.descendant(of: find.byType(CoachImportScreen), matching: find.byType(Scrollable)).first,
  );

  testWidgets('Prompt mit Antwortformat in die Zwischenablage, Claude-App öffnen, Antwort übernehmen', (tester) async {
    await open(tester);
    expect(find.text('Antwort übernehmen'), findsNothing);
    await tap(tester, find.text('In Claude öffnen'));

    expect(clipboard, startsWith('Analysiere meine Trainingsdaten'));
    expect(clipboard, contains(PromptLibrary.answerForImport));
    expect(clipboard, contains('```ironludi'));
    expect(opened, [(ExternalChat.claudeNewChat, LaunchMode.externalNonBrowserApplication)]);

    // Zurück ohne kopierte Antwort: Hinweis statt Fehler im Format.
    await tap(tester, find.text('Antwort übernehmen'));
    expect(find.textContaining('noch der Prompt'), findsOneWidget);
    Navigator.of(tester.element(find.byType(CoachImportScreen))).pop();
    await tester.pumpAndSettle();

    // Antwort kopiert: wird eingefügt und gleich geprüft.
    clipboard = answer;
    await tap(tester, find.text('Antwort übernehmen'));
    await show(tester, find.text('Vor harten Tagen früher schlafen'));
    expect(find.text('Vor harten Tagen früher schlafen'), findsOneWidget);
    expect(find.textContaining('EMPFEHLUNGEN VON CLAUDE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ohne Claude-App: Browser; geht gar nichts auf, Hinweis', (tester) async {
    await open(tester, claudeOpens: false);
    await tap(tester, find.text('In Claude öffnen'));
    expect(opened.map((entry) => entry.$2), [LaunchMode.externalNonBrowserApplication, LaunchMode.externalApplication]);
    expect(find.textContaining('ließ sich nicht öffnen'), findsOneWidget);
    expect(clipboard, isNotNull);
  });
}
