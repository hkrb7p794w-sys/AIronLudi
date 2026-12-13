/// Rennstrecken für die Rolle: wo es die offizielle Radstrecke gibt.
///
/// Fremde GPX-Dateien liegen nicht im Repo (öffentlich, Rechte der Veranstalter). Die App lädt sie beim Nutzer:
/// direkt, wo der Veranstalter eine Datei anbietet, sonst öffnet sie die offizielle Seite bzw. die Suche danach, und
/// die geladene Datei wird importiert. Links zuletzt geprüft am 13.12.2026; die Seiten von Ironman lassen sich nicht
/// automatisch prüfen, deshalb dort die Suche nach der Streckenseite.
library;

enum RaceSeries {
  ironman('Ironman'),
  challenge('Challenge');

  const RaceSeries(this.label);

  final String label;
}

/// Eine Rennstrecke im Katalog.
final class RaceCourse {
  const RaceCourse({
    required this.id,
    required this.name,
    required this.series,
    required this.distanceClass,
    this.page,
    this.download,
    this.searchQuery,
    this.note,
    this.trainingLap,
  });

  final String id;
  final String name;
  final RaceSeries series;

  /// „Langdistanz“ oder „Mitteldistanz“.
  final String distanceClass;

  /// Offizielle Seite mit der Radstrecke.
  final String? page;

  /// Direkter Download der Radstrecke (GPX oder ZIP mit GPX).
  final String? download;

  /// Suche nach der offiziellen Streckenseite, wo es keinen geprüften Link gibt.
  final String? searchQuery;

  /// Hinweis zur Datei, z. B. „nur am Renntag“.
  final String? note;

  /// Trainingsrunde des Veranstalters, falls die Rennstrecke noch nicht freigegeben ist.
  final String? trainingLap;

  /// Wo die Strecke zu finden ist: Seite, sonst Suche.
  Uri get source =>
      page != null ? Uri.parse(page!) : Uri.https('www.google.com', '/search', {'q': searchQuery ?? '$name Bike GPX'});
}

abstract final class RaceCourses {
  /// Zuerst die Rennen, die der Nutzer am 13.12.2026 als erste wollte; danach weitere.
  static const featured = {
    'ironman-kona',
    'ironman-frankfurt',
    'ironman-703-duisburg',
    'challenge-roth',
    'challenge-almere-middle',
  };

  static const all = <RaceCourse>[
    RaceCourse(
      id: 'ironman-kona',
      name: 'Ironman World Championship Kona',
      series: RaceSeries.ironman,
      distanceClass: 'Langdistanz',
      searchQuery: 'IRONMAN World Championship Kona Bike Course GPX ironman.com',
    ),
    RaceCourse(
      id: 'ironman-frankfurt',
      name: 'Ironman Frankfurt',
      series: RaceSeries.ironman,
      distanceClass: 'Langdistanz',
      searchQuery: 'IRONMAN Frankfurt Bike Course GPX ironman.com',
    ),
    RaceCourse(
      id: 'ironman-703-duisburg',
      name: 'Ironman 70.3 Duisburg',
      series: RaceSeries.ironman,
      distanceClass: 'Mitteldistanz',
      searchQuery: 'IRONMAN 70.3 Duisburg Bike Course GPX ironman.com',
    ),
    RaceCourse(
      id: 'challenge-roth',
      name: 'Challenge Roth',
      series: RaceSeries.challenge,
      distanceClass: 'Langdistanz',
      page: 'https://www.challenge-roth.com/de/streckeninfo.html',
      download:
          'https://www.challenge-roth.com/files/downloads/Streckeninfo/DATEV%20Challenge%20Roth%20Bike%20Course.zip',
    ),
    RaceCourse(
      id: 'challenge-almere-middle',
      name: 'Challenge Almere-Amsterdam',
      series: RaceSeries.challenge,
      distanceClass: 'Mitteldistanz',
      page: 'https://afstandmeten.nl/index.php?id=3438914',
      note: 'Die Datei gibt der Veranstalter erst am Renntag frei.',
    ),
    RaceCourse(
      id: 'challenge-almere',
      name: 'Challenge Almere-Amsterdam',
      series: RaceSeries.challenge,
      distanceClass: 'Langdistanz',
      page: 'https://afstandmeten.nl/index.php?id=4184461',
      note: 'Die Datei gibt der Veranstalter erst am Renntag frei; bis dahin die Trainingsrunde.',
      trainingLap: 'https://afstandmeten.nl/index.php?id=4186166',
    ),
    RaceCourse(
      id: 'ironman-hamburg',
      name: 'Ironman Hamburg',
      series: RaceSeries.ironman,
      distanceClass: 'Langdistanz',
      searchQuery: 'IRONMAN Hamburg Bike Course GPX ironman.com',
    ),
    RaceCourse(
      id: 'ironman-austria',
      name: 'Ironman Austria Klagenfurt',
      series: RaceSeries.ironman,
      distanceClass: 'Langdistanz',
      searchQuery: 'IRONMAN Austria Klagenfurt Bike Course GPX ironman.com',
    ),
    RaceCourse(
      id: 'ironman-lanzarote',
      name: 'Ironman Lanzarote',
      series: RaceSeries.ironman,
      distanceClass: 'Langdistanz',
      searchQuery: 'IRONMAN Lanzarote Bike Course GPX ironman.com',
    ),
  ];

  static RaceCourse? byId(String? id) => all.where((course) => course.id == id).firstOrNull;
}
