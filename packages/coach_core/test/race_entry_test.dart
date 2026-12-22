// Weitere Wettkämpfe: Liste im Profil, bekannte Ziele, KI-Kontext, Export und Import (Entscheidung vom 21.12.2026,
// docs/decisions.md).
import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  final today = CalendarDay(2027, 1, 5);
  const roth = RaceEntry(
    id: 'r1',
    name: 'Challenge Roth',
    day: CalendarDay(2027, 7, 4),
    event: EnduranceEvent.triFull,
    priority: RacePriority.a,
    targetMinutes: 690,
  );
  const city = RaceEntry(
    id: 'r2',
    name: 'Stadtlauf',
    day: CalendarDay(2027, 3, 14),
    event: EnduranceEvent.run10k,
    priority: RacePriority.c,
  );
  const past = RaceEntry(id: 'r0', name: 'Silvesterlauf', day: CalendarDay(2026, 12, 31), event: EnduranceEvent.run10k);

  test('Gespeichert im Profil, tolerant gelesen, Sicherung bleibt kompatibel', () {
    final profile = UserProfile(races: [roth, city]);
    final copy = UserProfile.fromJson(profile.toJson());
    expect(copy.races, [roth, city]);
    // Ohne Wettkämpfe kein neuer Schlüssel (Profil wie bisher).
    expect(UserProfile().toJson().containsKey('races'), isFalse);
    // Ein kaputter Eintrag fällt allein weg.
    final json = profile.toJson()
      ..['races'] = [
        roth.toJson(),
        {'name': 'kaputt'},
      ];
    expect(UserProfile.fromJson(json).races, [roth]);
    expect(roth.summary, 'Challenge Roth (Triathlon Langdistanz, A – Saisonhöhepunkt) am 04.07.2027, Ziel 11:30 h');
  });

  test('Fließen in die bekannten Ziele des Ausdauerplans ein, ohne Doppel am selben Tag', () {
    final profile = UserProfile(
      event: EventGoal(name: 'Marathon', date: const CalendarDay(2027, 3, 14), kind: EventKind.marathon),
      races: [roth, city, past],
    );
    final known = EnduranceGoals.known(profile, SeasonConfig.standard, today: today);
    expect(known.map((goal) => goal.name), ['Marathon', 'Challenge Roth']);
    expect(known.last.event, EnduranceEvent.triFull);
    expect(known.last.targetMinutes, 690);
    expect(known.last.source, 'Wettkämpfe (A)');
  });

  test('KI-Kontext nennt die kommenden Wettkämpfe', () {
    expect(Races.contextLines([past, roth, city], today: today), [
      'Weitere Wettkämpfe (A/B/C = Priorität): Stadtlauf (10 km, C – Trainingswettkampf) am 14.03.2027; '
          'Challenge Roth (Triathlon Langdistanz, A – Saisonhöhepunkt) am 04.07.2027, Ziel 11:30 h.',
    ]);
    expect(Races.contextLines([past], today: today), isEmpty);
  });

  test('Priorität in Worten', () {
    for (final (text, priority) in [
      ('A-Rennen', RacePriority.a),
      ('C-Rennen', RacePriority.c),
      ('Priorität B', RacePriority.b),
      ('Saisonhöhepunkt', RacePriority.a),
    ]) {
      expect(RacePriority.lenient(text), priority, reason: text);
    }
  });

  test('Art, Priorität und Zielzeit aus Antworten der KI', () {
    expect(Races.eventFrom('Ironman 70.3'), EnduranceEvent.triMiddle);
    expect(Races.eventFrom('Langdistanz'), EnduranceEvent.triFull);
    expect(Races.eventFrom('halfMarathon'), EnduranceEvent.halfMarathon);
    expect(Races.eventFrom('Radmarathon'), EnduranceEvent.bikeEvent);
    expect(Races.eventFrom('Paradeslauf'), isNull);
    expect(Races.eventFrom('Stadtlauf 10 km'), EnduranceEvent.run10k);
    expect(RacePriority.lenient('a'), RacePriority.a);
    expect(RacePriority.lenient('Trainingswettkampf'), RacePriority.c);
    expect(Races.minutesFrom('5:30 h'), 330);
    expect(Races.minutesFrom('45 min'), 45);
    expect(Races.minutesFrom(95), 95);
  });

  ImportPreview preview(String body, {List<RaceEntry> races = const []}) => CoachImport.preview(
    '```ironludi\n{$body}\n```',
    profile: UserProfile(races: races),
    equipment: Equipment.gym,
    custom: [],
    now: DateTime(2027, 1, 5, 12),
  );

  test('Import aus Claude: neue Wettkämpfe, gleicher Name und Tag aktualisiert, Vergangenes abgelehnt', () {
    final result = preview(
      '"wettkaempfe": [{"name": "Challenge Roth", "datum": "2027-07-04", "art": "Langdistanz", "prioritaet": "A", '
      '"zielzeit": "11:15"}, {"name": "Halbmarathon Berlin", "datum": "04.04.2027", "art": "halfMarathon", '
      '"prioritaet": "B"}, {"name": "Alter Lauf", "datum": "2026-11-01", "art": "10 km"}, {"name": "Ohne Art", '
      '"datum": "2027-05-01"}]',
      races: [roth],
    );
    expect(result.races.map((race) => race.name), ['Challenge Roth', 'Halbmarathon Berlin']);
    expect(result.races.first.id, 'r1');
    expect(result.races.first.targetMinutes, 675);
    expect(result.corrections, hasLength(2));
    final selection = ImportSelection.defaults(result, existing: []);
    expect(CoachImport.hasChanges(result, selection: selection), isTrue);
    final merged = CoachImport.races(result, selection: selection, existing: [roth, city]);
    expect(merged.map((race) => race.name), ['Stadtlauf', 'Halbmarathon Berlin', 'Challenge Roth']);
    expect(merged.last.targetMinutes, 675);
  });

  test('Unverändert übernommene Wettkämpfe sind keine Änderung', () {
    final result = preview(
      '"wettkaempfe": [{"name": "Challenge Roth", "datum": "2027-07-04", "art": "triFull", "prioritaet": "A", '
      '"zielzeit": "11:30"}]',
      races: [roth],
    );
    expect(result.races, isEmpty);
    expect(result.isEmpty, isTrue);
  });

  test('Export für die KI: Liste im Profil und Antwortformat', () {
    final input = CoachExportInput(
      profile: UserProfile(races: [city, roth]),
      schedule: WeekSchedule(),
      routines: [],
      custom: [],
      equipment: Equipment.gym,
      metrics: [],
      activities: [],
      gym: [],
      meals: [],
      weights: [],
    );
    final profile = CoachExport.profile(input).join('\n');
    expect(profile, contains('- Weiterer Wettkampf: Stadtlauf (10 km, C – Trainingswettkampf) am 14.03.2027'));
    expect(profile, contains('- Wettkampf: Challenge Roth'));
    expect(CoachExport.instructions(input).join('\n'), contains('"wettkaempfe"'));
  });

  test('Schon hinterlegte Rennen: Saisonplan und Hauptwettkampf, Doppel nach Name oder Tag', () {
    final season = SeasonConfig.standard;
    final seasonProfile = UserProfile(mode: ProfileMode.season);
    final fixed = EnduranceGoals.fixed(seasonProfile, season);
    expect(fixed.map((goal) => goal.name), [season.mainRaceName, 'Marathon']);
    expect(
      EnduranceGoals.duplicateOf('challenge almere ', const CalendarDay(2027, 2, 15), seasonProfile, season)?.name,
      season.mainRaceName,
    );
    expect(EnduranceGoals.duplicateOf('Stadtlauf', season.marathonDate, seasonProfile, season)?.name, 'Marathon');
    expect(EnduranceGoals.duplicateOf('Stadtlauf', const CalendarDay(2027, 3, 14), seasonProfile, season), isNull);
    // Persönliches Profil: keine Saisonrennen, nur der eigene Hauptwettkampf.
    final personal = UserProfile(
      event: EventGoal(name: 'Berlin', date: const CalendarDay(2027, 9, 26), kind: EventKind.marathon),
    );
    expect(EnduranceGoals.fixed(personal, season).map((goal) => goal.name), ['Berlin']);
    expect(Races.eventFrom('Challenge Almere'), EnduranceEvent.triMiddle);
  });
}
