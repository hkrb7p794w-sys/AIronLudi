/// Radrennen im Katalog von AIronQuads (Wunsch vom 22.12.2026): Mallorca 312 und die Etappen der Tour de France 2027.
///
/// Wie bei den Triathlons liegen keine fremden GPX-Dateien im Repo; die App lädt sie beim Nutzer: Mallorca 312 beim
/// Veranstalter, die Etappen bei cyclingstage.com, das sie zum freien Download anbietet. Alle Dateien am 22.12.2026
/// geladen und mit `GpxReader` gelesen: Höhen vorhanden, Länge höchstens 2 km neben der Angabe.
library;

import 'race_courses.dart';

abstract final class CyclingCourses {
  static const tour = 'Tour de France 2027';

  static final all = <RaceCourse>[
    const RaceCourse(
      id: 'mallorca-312',
      name: 'Mallorca 312',
      series: RaceSeries.mallorca312,
      distance: RaceDistance.granFondo,
      place: 'Platja de Muro',
      country: 'Spanien',
      page: 'https://mallorca312.com/en/mallorca-312/',
      download: 'https://mallorca312.com/wp-content/uploads/2025/03/Mallorca312_OKMobility_2025.gpx',
      note: '312 km. Strecke von 2025, eine neuere Datei gibt es beim Veranstalter noch nicht.',
    ),
    for (final (index, (start, finish, kilometers, kind, country)) in _tour.indexed)
      RaceCourse(
        id: 'tour-de-france-2027-${index + 1}',
        name: '$tour, Etappe ${index + 1}',
        series: RaceSeries.tourDeFrance,
        distance: RaceDistance.stage,
        place: '$start – $finish',
        country: country,
        page: 'https://www.cyclingstage.com/tour-de-france-2027-gpx/',
        // Nur die Datei der ersten Etappe heißt anders.
        download:
            'https://cdn.cyclingstage.com/images/tour-de-france/2027/stage-${index + 1}${index == 0 ? '' : '-route'}.gpx',
        stage: index + 1,
        stageKilometers: kilometers,
        stageKind: kind,
      ),
  ];

  // Start, Ziel, Länge in km, Art, Land des Starts (Stand der Vorstellung im Oktober 2026).
  static const _tour = [
    ('Edinburgh', 'Carlisle', 184, 'flach', 'Großbritannien'),
    ('Keswick', 'Liverpool', 223, 'hügelig', 'Großbritannien'),
    ('Welshpool', 'Cardiff', 223, 'hügelig', 'Großbritannien'),
    ('Cherbourg-en-Cotentin', 'Cherbourg-en-Cotentin', 171, 'hügelig', 'Frankreich'),
    ('Pontorson', 'Plumelec', 178, 'hügelig', 'Frankreich'),
    ('Vannes', 'Angers', 193, 'flach', 'Frankreich'),
    ('Blois', 'Chambord', 38, 'Einzelzeitfahren', 'Frankreich'),
    ('Bourges', 'Le Creusot', 224, 'hügelig', 'Frankreich'),
    ('Villars-les-Dombes', 'Grand Colombier', 162, 'Berge', 'Frankreich'),
    ('Annecy', 'Sallanches', 171, 'Berge', 'Frankreich'),
    ('Cluses', 'Les Saisies', 150, 'Berge', 'Frankreich'),
    ('Chambéry', 'Valence', 162, 'flach', 'Frankreich'),
    ('Aubenas', 'Montpellier', 164, 'flach', 'Frankreich'),
    ('Montpellier', 'Mende', 199, 'hügelig', 'Frankreich'),
    ('Rodez', 'Albi', 169, 'hügelig', 'Frankreich'),
    ('Toulouse', 'Toulouse', 33, 'Einzelzeitfahren', 'Frankreich'),
    ('Muret', 'Pau', 186, 'flach', 'Frankreich'),
    ('Pau', 'Col de Portet', 174, 'Berge', 'Frankreich'),
    ('Hasparren', 'Laruns', 160, 'Berge', 'Frankreich'),
    ('Maubourguet', 'Libourne', 198, 'flach', 'Frankreich'),
    ('Saint-Quentin-en-Yvelines', 'Paris', 116, 'flach', 'Frankreich'),
  ];
}
