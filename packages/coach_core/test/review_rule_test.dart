import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2027, 3, 1);
  bool ask(int successes, {int? daysAgo}) => ReviewRule.shouldAsk(
    successes: successes,
    now: now,
    lastAsked: daysAgo == null ? null : now.subtract(Duration(days: daysAgo)),
  );

  test('fragt erst nach fünf beendeten Einheiten und dann höchstens alle 120 Tage', () {
    expect(ask(4), isFalse);
    expect(ask(5), isTrue);
    expect(ask(50, daysAgo: 119), isFalse);
    expect(ask(50, daysAgo: 120), isTrue);
  });
}
