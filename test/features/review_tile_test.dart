import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/settings/review_tile.dart';
import 'package:aironludi/features/settings/settings_screen.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/store/review_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

void main() {
  Future<void> open(WidgetTester tester, ReviewService Function(Ref ref) service) async {
    final widget = await tester.runAsync(
      () => app(onboarded: true, overrides: [reviewServiceProvider.overrideWith(service)]),
    );
    await tester.pumpWidget(widget!);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Rechtliches'),
      400,
      scrollable: find.descendant(of: find.byType(SettingsScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.ensureVisible(find.text('Rechtliches'));
    await tester.pumpAndSettle();
  }

  testWidgets('App bewerten: öffnet den Store, bei einem Fehler ein Hinweis', (tester) async {
    var works = false;
    var opened = 0;
    await open(
      tester,
      (ref) => ReviewService(
        settings: ref.watch(settingsStoreProvider),
        enabled: true,
        isIOS: false,
        open: () async => works ? opened++ : throw StateError('kein Store'),
      ),
    );
    await tester.ensureVisible(find.text('App bewerten'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('App bewerten'));
    await tester.pump();
    expect(find.textContaining('Der Store ließ sich nicht öffnen'), findsOneWidget);
    works = true;
    await tester.pumpAndSettle(const Duration(seconds: 5));
    await tester.tap(find.text('App bewerten'));
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('private App: kein Eintrag', (tester) async {
    await open(tester, (ref) => ReviewService(settings: ref.watch(settingsStoreProvider), enabled: false));
    expect(find.byType(ReviewTile), findsNothing);
  });
}
