import 'dart:io';

import 'package:aironludi/app/edition.dart';
import 'package:aironludi/features/settings/legal_screen.dart';
import 'package:aironludi/services/store/app_store.dart';
import 'package:aironludi/services/store/subscription_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> open(WidgetTester tester, LegalLinks links, {AppEdition edition = AppEdition.private}) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [legalLinksProvider.overrideWithValue(links), editionProvider.overrideWithValue(edition)],
          child: const MaterialApp(home: LegalScreen()),
        ),
      );

  testWidgets('Rechtliches zeigt alle Seiten des Anbieters, sobald die Adressen hinterlegt sind', (tester) async {
    await open(tester, const LegalLinks(privacy: 'https://x.example/privacy', terms: 'https://x.example/terms'));
    for (final title in ['Hilfe und Kontakt', 'Impressum', 'Datenschutzerklärung', 'Nutzungsbedingungen', 'Lizenzen']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.textContaining('Kein Medizinprodukt'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap-Mitwirkende'), findsOneWidget);
  });

  testWidgets('Ohne Adressen bleiben Zweck, Daten und Lizenzen', (tester) async {
    await open(tester, const LegalLinks());
    expect(find.text('Impressum'), findsNothing);
    expect(find.text('Nutzungsbedingungen'), findsNothing);
    expect(find.text('Lizenzen'), findsOneWidget);
  });

  testWidgets('Store: Quellen nach Themen mit Studien; die private App zeigt keine', (tester) async {
    await open(tester, const LegalLinks());
    expect(find.text('Wissenschaftliche Quellen'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await open(tester, const LegalLinks(), edition: AppEdition.store);
    await tester.tap(find.text('Wissenschaftliche Quellen'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ersetzt keinen ärztlichen Rat'), findsOneWidget);
    await tester.tap(find.text('Erholung und Schlaf'));
    await tester.pumpAndSettle();
    expect(find.text('Plews et al. 2012'), findsOneWidget);
    expect(find.byIcon(Icons.open_in_new), findsWidgets);
  });

  test('Impressum und Hilfe liegen neben der Datenschutzerklärung, fremde Adressen bleiben unberührt', () {
    const own = LegalLinks(privacy: 'https://x.example/privacy');
    expect(own.imprint, 'https://x.example/imprint');
    expect(own.support, 'https://x.example/support');
    expect(own.healthPrivacy, 'https://x.example/health-privacy');
    expect(const LegalLinks(privacy: 'https://x.example/datenschutz.html').imprint, isEmpty);
  });

  test('übernommener Code steht mit vollem Lizenztext in den Lizenzen', () {
    final entries = noticeLicenses(File('THIRD_PARTY_NOTICES.md').readAsStringSync().replaceAll('\r\n', '\n'));
    expect(entries.expand((entry) => entry.packages), containsAll(['Incyclist (devices)', 'Incyclist (services)']));
    for (final entry in entries) {
      final text = entry.paragraphs.map((paragraph) => paragraph.text).join(' ');
      expect(text, contains('Copyright'));
      expect(text, contains('WITHOUT WARRANTY'));
    }
  });
}
