import 'insights.dart';

abstract final class InsightNews {
  static int count(List<Insight> before, List<Insight> after) {
    final known = {for (final insight in before) insight.id: insight};
    return after.where((insight) {
      if (insight.status != InsightStatus.newInsight) return false;
      final previous = known[insight.id];
      return previous == null || previous.text != insight.text || previous.direction != insight.direction;
    }).length;
  }
}
