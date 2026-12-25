import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final at = DateTime.utc(2026, 12, 25, 9);

  test('ohne Angaben ist nichts erlaubt, jede Einwilligung steht für sich', () {
    const none = Consents();
    expect(ConsentKind.values.any(none.has), isFalse);
    final health = none.granting(ConsentKind.health, at);
    expect(health.has(ConsentKind.health), isTrue);
    expect(health.has(ConsentKind.ai), isFalse);
  });

  test('Widerruf nimmt nur die eine zurück', () {
    final both = const Consents().granting(ConsentKind.health, at).granting(ConsentKind.ai, at);
    final without = both.revoking(ConsentKind.ai);
    expect(without.has(ConsentKind.ai), isFalse);
    expect(without.has(ConsentKind.health), isTrue);
  });

  test('JSON behält Textstand und Zeitpunkt', () {
    final read = Consents.fromJson(const Consents().granting(ConsentKind.ai, at).toJson());
    expect(read.records[ConsentKind.ai]?.at, at);
    expect(read.records[ConsentKind.ai]?.version, ConsentKind.ai.version);
  });

  test('ein älterer Textstand oder Unlesbares zählt nicht', () {
    expect(
      Consents.fromJson({
        'health': {'version': 0, 'at': at.toIso8601String()},
      }).has(ConsentKind.health),
      isFalse,
    );
    expect(Consents.fromJson('kaputt').has(ConsentKind.health), isFalse);
    expect(Consents.fromJson({'health': true}).has(ConsentKind.health), isFalse);
  });

  test('eine Sicherung überträgt keine Einwilligung', () {
    expect(AppBackup.isBackedUp('coach.consents'), isFalse);
  });
}
