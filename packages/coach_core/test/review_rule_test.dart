import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2027, 3, 1);
  bool ask(int points, {int known = 30, int? asked, int? error}) => ReviewRule.shouldAsk(
    points: points,
    now: now,
    firstSuccess: now.subtract(Duration(days: known)),
    lastAsked: asked == null ? null : now.subtract(Duration(days: asked)),
    lastError: error == null ? null : now.subtract(Duration(days: error)),
  );

  test('fragt nach fünf Punkten, frühestens nach einer Woche und höchstens alle 120 Tage', () {
    expect(ask(4), isFalse);
    expect(ask(5), isTrue);
    expect(ask(50, known: 6), isFalse);
    expect(ask(5, known: 7), isTrue);
    expect(ask(50, asked: 119), isFalse);
    expect(ask(50, asked: 120), isTrue);
  });

  test('nicht in den zwei Tagen nach einem Fehler', () {
    expect(ask(5, error: 1), isFalse);
    expect(ask(5, error: 2), isTrue);
  });
}
