import 'package:flutter_test/flutter_test.dart';

import '../../tool/missing_texts.dart';

void main() {
  // `l10n_test` sieht nur Texte direkt in `tr('…')`. Auf dem Kaufbildschirm blieb deshalb „pro Jahr“ aus einem Enum deutsch.
  test('Auch Texte in Enums und Klassen, die erst beim Anzeigen übersetzt werden, haben eine englische Fassung', () {
    expect(missingTexts(['lib', 'packages/coach_core/lib']), isEmpty);
  });
}
