import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  List<bool> features(AppEdition edition) => [
    edition.hasGarminAccess,
    edition.canRestartLockedController,
    edition.hasRaceCatalog,
    edition.usesPublicOsmTiles,
    edition.usesPublicMapServices,
    edition.hasGroceryOffers,
    edition.hasSeasonPlan,
    edition.hasDeviceUsers,
    edition.hasDiagnostics,
    edition.hasPromptLibrary,
    edition.allowsOwnAIKey,
    edition.checksForUpdates,
  ];

  test('ohne Angabe die private App mit allen Funktionen', () {
    expect(AppEdition.parse(''), AppEdition.private);
    expect(AppEdition.parse('private'), AppEdition.private);
    expect(features(AppEdition.private), everyElement(isTrue));
  });

  test('Store-Ausgabe ohne die ausgeschlossenen Funktionen', () {
    expect(AppEdition.parse('store'), AppEdition.store);
    expect(features(AppEdition.store), everyElement(isFalse));
  });

  test('offene Anmeldung nur im Store, die private App bleibt bei Einladungen', () {
    expect(AppEdition.store.hasOpenSignIn, isTrue);
    expect(AppEdition.private.hasOpenSignIn, isFalse);
  });

  test('ein Tippfehler bricht ab, statt die private App zu bauen', () {
    expect(() => AppEdition.parse('Store'), throwsArgumentError);
    expect(() => AppEdition.parse('stroe'), throwsArgumentError);
  });
}
