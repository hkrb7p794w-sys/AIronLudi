import '../l10n/l10n.dart';
import '../plan/today_focus.dart';
import '../profile/user_profile.dart';

/// Durchgängiges Design der App (Ich › Allgemein, Abschnitt „Design“). „Schlicht“ ist das bisherige „Clean Liquid Design“; die
/// sportlichen Designs sind immer dunkel, haben eine eigene Akzentfarbe und auf „Heute“ ein Kopfbild zum Training
/// des Tages (docs/decisions.md, „Designs zur Auswahl“).
enum AppDesign {
  clean('Schlicht', 'Ruhig und hell oder dunkel, wie bisher'),
  athletic('Athletisch', 'Schwarz und Rot, Kopfbild zum Training des Tages'),
  endurance('Ausdauer', 'Schwarz und Orange, Kopfbild zum Training des Tages');

  const AppDesign(this._title, this._subtitle);

  final String _title;
  final String _subtitle;

  String get title => tr(_title);
  String get subtitle => tr(_subtitle);

  static const storageKey = 'appDesign';

  /// Sportliche Designs: immer dunkel, Kopfbild auf „Heute“, Überschriften in Versalien.
  bool get isSporty => this != AppDesign.clean;

  /// Unbekannte oder fehlende Werte fallen auf „Schlicht“ zurück.
  static AppDesign fromStored(String? stored) =>
      AppDesign.values.where((value) => value.name == stored).firstOrNull ?? AppDesign.clean;
}

/// Motiv des Kopfbilds auf „Heute“: richtet sich nach der Einheit, die heute dran ist.
enum TrainingHero {
  swim('Schwimmen', 'Zug um Zug.'),
  bike('Rad', 'Kurbeln. Drücken. Dranbleiben.'),
  run('Laufen', 'Schritt für Schritt.'),
  strength('Kraft', 'Trainieren. Steigern. Wiederholen.'),
  other('Bewegung', 'Jede Bewegung zählt.'),
  rest('Ruhetag', 'Erholung ist Training.');

  const TrainingHero(this._title, this._tagline);

  /// Kurzname des Motivs (für die Bildbeschreibung).
  final String _title;
  String get title => tr(_title);

  /// Zeile unter „Heute“.
  final String _tagline;
  String get tagline => tr(_tagline);

  static TrainingHero forSport(TrainingSport sport) => switch (sport) {
    TrainingSport.swim => TrainingHero.swim,
    TrainingSport.bike => TrainingHero.bike,
    TrainingSport.run => TrainingHero.run,
    TrainingSport.strength => TrainingHero.strength,
    TrainingSport.other => TrainingHero.other,
  };

  /// Motiv aus „Jetzt dran“: die erste noch offene Einheit mit Sportart; ist alles erledigt, die erste Einheit des
  /// Tages (das Bild zeigt weiter, was heute trainiert wurde). Ohne Einheit mit Sportart: Ruhetag.
  static TrainingHero forItems(List<TodayFocusItem> items) {
    final withSport = [
      for (final item in items)
        if (item.sport != null) item,
    ];
    if (withSport.isEmpty) return TrainingHero.rest;
    final open = withSport.where((item) => !(item.status?.counts ?? false)).firstOrNull;
    return forSport((open ?? withSport.first).sport!);
  }
}
