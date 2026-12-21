import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

TodayFocusItem _item(TrainingSport? sport, [SessionStatus? status]) => TodayFocusItem(
  id: '${sport?.name}-${status?.name}',
  sport: sport,
  title: 'Einheit',
  target: '',
  demanding: false,
  status: status,
  chip: '',
  detail: '',
);

void main() {
  group('AppDesign', () {
    test('unbekannte Werte fallen auf „Schlicht“ zurück', () {
      expect(AppDesign.fromStored(null), AppDesign.clean);
      expect(AppDesign.fromStored('neon'), AppDesign.clean);
      expect(AppDesign.fromStored('athletic'), AppDesign.athletic);
    });

    test('nur die sportlichen Designs haben das Kopfbild', () {
      expect(AppDesign.clean.isSporty, isFalse);
      expect(AppDesign.athletic.isSporty, isTrue);
      expect(AppDesign.endurance.isSporty, isTrue);
    });
  });

  group('TrainingHero', () {
    test('ohne Einheit mit Sportart ist Ruhetag', () {
      expect(TrainingHero.forItems(const []), TrainingHero.rest);
      expect(TrainingHero.forItems([_item(null)]), TrainingHero.rest);
    });

    test('jede Sportart hat ihr Motiv', () {
      expect(TrainingHero.forItems([_item(TrainingSport.swim)]), TrainingHero.swim);
      expect(TrainingHero.forItems([_item(TrainingSport.bike)]), TrainingHero.bike);
      expect(TrainingHero.forItems([_item(TrainingSport.run)]), TrainingHero.run);
      expect(TrainingHero.forItems([_item(TrainingSport.strength)]), TrainingHero.strength);
      expect(TrainingHero.forItems([_item(TrainingSport.other)]), TrainingHero.other);
    });

    test('die nächste offene Einheit bestimmt das Bild', () {
      final items = [_item(TrainingSport.run, SessionStatus.done), _item(TrainingSport.strength)];
      expect(TrainingHero.forItems(items), TrainingHero.strength);
    });

    test('ist alles erledigt, bleibt die erste Einheit des Tages', () {
      final items = [_item(TrainingSport.run, SessionStatus.done), _item(TrainingSport.bike, SessionStatus.partial)];
      expect(TrainingHero.forItems(items), TrainingHero.run);
    });

    test('Ruhetag-Eintrag vor der Einheit zählt nicht', () {
      expect(TrainingHero.forItems([_item(null), _item(TrainingSport.swim)]), TrainingHero.swim);
    });
  });
}
