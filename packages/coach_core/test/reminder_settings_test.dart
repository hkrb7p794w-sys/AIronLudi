// Schalter je Mitteilung (Ich › Mitteilungen): Standard an, einzeln abschaltbar, ältere Daten bleiben lesbar.
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  const added = ['loggedMeal', 'weeklyAnalysis', 'restOver', 'squadEvent', 'offRoute', 'routeArrival'];

  test('ältere Daten ohne die neuen Schalter: alle an', () {
    final json = ReminderSettings.fromJson({'enabled': false}).toJson();
    expect(json['enabled'], isFalse);
    for (final key in added) {
      expect(json[key], isTrue, reason: key);
    }
  });

  test('jeder Schalter bleibt einzeln erhalten', () {
    for (final key in added) {
      final restored = ReminderSettings.fromJson({...ReminderSettings().toJson(), key: false});
      expect(restored.copy(), restored);
      expect(restored, isNot(ReminderSettings()));
      expect(
        [
          for (final other in added)
            if (restored.toJson()[other] == false) other,
        ],
        [key],
      );
    }
  });
}
