// Suche unter „Ich“ (Verbesserungen Punkt 12): Treffer mit Weg öffnen die Seite, auf der die Einstellung steht; jeder
// Eintrag des Verzeichnisses führt auf eine Seite, die seinen Titel wirklich zeigt.
import 'package:aironludi/features/settings/discipline_settings.dart';
import 'package:aironludi/features/settings/settings_index.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

final _searchField = find.byKey(const ValueKey('einstellungen-suche'));

Future<void> _openMe(WidgetTester tester, {UserProfile? profile}) async {
  final scope = await tester.runAsync(() async {
    final scope = await app(onboarded: true) as UncontrolledProviderScope;
    if (profile != null) scope.container.read(coachSettingsProvider).profile = profile;
    return scope;
  });
  await tester.pumpWidget(scope!);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(LiquidTabBar), matching: find.text('Ich')));
  await tester.pumpAndSettle();
}

/// Zurück auf „Ich“ (der Stapel des Reiters, in dem das Suchfeld liegt).
Future<void> _back(WidgetTester tester) async {
  Navigator.of(tester.element(find.byKey(const ValueKey('einstellungen-suche'), skipOffstage: false))).pop();
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

/// Text mit [title], ohne Groß-/Kleinschreibung (Abschnittsköpfe stehen in Großbuchstaben).
Finder _textIgnoringCase(String title) => find.byWidgetPredicate((widget) {
  final text = switch (widget) {
    Text(:final data?) => data,
    Text(:final textSpan?) => textSpan.toPlainText(),
    _ => null,
  };
  return text != null && text.toLowerCase() == title.toLowerCase();
});

void main() {
  group('Verzeichnis', () {
    final personal = UserProfile(mode: ProfileMode.personal, onboardingDone: true);

    test('„pause“ findet den Pausenton im Gym, Umlaute und Großschreibung zählen nicht', () {
      final withGym = UserProfile(
        mode: ProfileMode.personal,
        sports: const [TrainingSport.strength],
        onboardingDone: true,
      );
      final hits = SettingsSearch.find('pause', profile: withGym);
      final tone = hits.singleWhere((entry) => entry.title == 'Ton am Pausenende');
      expect(tone.trail, 'Training und Fitness › Gym');
      expect(SettingsSearch.find('PAUSENTON', profile: withGym), [tone]);
      expect(SettingsSearch.find('ernahrungsziel', profile: personal).first.title, 'Ernährungsziel');
      expect(SettingsSearch.find('gym ton', profile: withGym), [tone]);
    });

    test('Titeltreffer stehen vor Treffern in Weg oder Stichwörtern', () {
      final hits = SettingsSearch.find('sperrbildschirm', profile: personal);
      expect(hits.first.title, 'Sperrbildschirm');
    });

    test('Seiten, die es für das Profil nicht gibt, bleiben weg', () {
      final runOnly = UserProfile(mode: ProfileMode.personal, sports: const [TrainingSport.run], onboardingDone: true);
      expect(SettingsSearch.find('pausenton', profile: runOnly), isEmpty);
      expect(SettingsSearch.find('saisonplan', profile: runOnly), isEmpty);
      expect(SettingsSearch.find('laufen', profile: runOnly), isNotEmpty);
    });

    test('leere Anfrage liefert nichts', () {
      expect(SettingsSearch.find('   ', profile: personal), isEmpty);
    });

    test('Store-Ausgabe: keine Treffer, die ins Leere führen', () {
      List<String> titles(String query) => [
        for (final hit in SettingsSearch.find(query, profile: personal, edition: AppEdition.store)) hit.title,
      ];
      for (final query in ['garmin-konto', 'personal api', 'rohantworten', 'claude-key', 'benutzer']) {
        expect(SettingsSearch.find(query, profile: personal), isNotEmpty, reason: query);
        expect(titles(query), isEmpty, reason: query);
      }
      expect(titles('datensicherung'), isNotEmpty);
    });
  });

  testWidgets('„pause“ unter „Ich“: Treffer mit Weg öffnet die Gym-Einstellungen', (tester) async {
    await _openMe(
      tester,
      profile: UserProfile(mode: ProfileMode.personal, sports: const [TrainingSport.strength], onboardingDone: true),
    );
    expect(find.text('Freunde & Liga'), findsOneWidget);
    await tester.enterText(_searchField, 'pause');
    await tester.pump();
    expect(find.text('Freunde & Liga'), findsNothing);
    expect(find.text('Ton am Pausenende'), findsOneWidget);
    expect(find.text('Training und Fitness › Gym'), findsWidgets);

    // Mehr Treffer als auf den Bildschirm passen (u. a. „Pause nach Puls“): erst in den sichtbaren Bereich holen.
    await tester.ensureVisible(find.text('Ton am Pausenende'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ton am Pausenende'));
    await _settle(tester);
    expect(find.byType(GymSettingsScreen), findsOneWidget);

    // Zurück und wieder nach oben: Das Suchfeld ist beim Scrollen zum Treffer aus der Liste gefallen.
    Navigator.of(tester.element(find.byType(GymSettingsScreen))).pop();
    await _settle(tester);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.enterText(_searchField, 'xyzzy');
    await tester.pump();
    expect(find.text('Keine Einstellung zu „xyzzy“ gefunden.'), findsOneWidget);
    await tester.tap(find.byTooltip('Suche leeren'));
    await tester.pump();
    expect(find.text('Freunde & Liga'), findsOneWidget);
  });

  testWidgets('jeder Eintrag öffnet eine Seite, die seinen Titel zeigt', (tester) async {
    // Im Saisonplan gibt es alle Seiten (alle Disziplinen, Saison und Saisonplan).
    final season = UserProfile(mode: ProfileMode.season, onboardingDone: true);
    await _openMe(tester, profile: season);
    // Abo und Einwilligungen gibt es nur in der Store-Ausgabe (`subscription_test.dart`, `consent_test.dart`).
    final all = settingsEntries().where((entry) => entry.inEdition?.call(AppEdition.private) ?? true).toList();
    final entries = all.where((entry) => entry.page.availableFor(season)).toList();
    expect(entries.length, all.where((entry) => entry.page != SettingsPage.subscription).length);
    final missing = <String>[];
    for (final entry in entries) {
      await tester.enterText(_searchField, entry.title);
      await tester.pump();
      final row = find.byKey(ValueKey('suche:$entry'));
      await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(row);
      await _settle(tester);
      final target = _textIgnoringCase(entry.title);
      if (target.evaluate().isEmpty) {
        final vertical = find.byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
        );
        try {
          await tester.scrollUntilVisible(target, 200, scrollable: vertical.first, maxScrolls: 60);
        } on StateError {
          // Bleibt leer und wird unten gemeldet.
        }
      }
      if (target.evaluate().isEmpty) missing.add('$entry');
      await _back(tester);
    }
    expect(missing, isEmpty, reason: 'Titel nicht auf der Zielseite gefunden');
  });
}
