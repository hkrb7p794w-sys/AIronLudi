/// Rennstrecken für AIronQuads: alle Ironman-, Ironman-70.3- und Challenge-Rennen mit Lang- oder Mitteldistanz, dazu
/// Radrennen (Mallorca 312, Etappen der Tour de France 2027, `cycling_courses.dart`).
///
/// Fremde GPX-Dateien liegen nicht im Repo (öffentlich, Rechte der Veranstalter). Die App lädt sie beim Nutzer:
/// direkt, wo der Veranstalter eine Datei anbietet, sonst öffnet sie die offizielle Seite bzw. die Suche nach der
/// Radstrecke, und die geladene Datei wird importiert. Links zuletzt geprüft am 13.12.2026; die Seiten von Ironman
/// lassen sich nicht automatisch prüfen, deshalb dort die Suche. Die Liste der Rennen stammt aus den öffentlichen
/// Rennkalendern für 2026 und 2027 (Stand 13.12.2026, `docs/decisions.md`).
library;

import '../l10n/l10n.dart';
import '../nutrition/food_search.dart';
import 'cycling_courses.dart';
import 'race_course_links.dart';

enum RaceSeries {
  ironman('Ironman'),
  challenge('Challenge'),
  mallorca312('Mallorca 312'),
  tourDeFrance('Tour de France');

  const RaceSeries(this._label);

  final String _label;
  String get label => tr(_label);
}

enum RaceDistance {
  /// 3,8 km Schwimmen, 180 km Rad, 42,2 km Laufen.
  full('Langdistanz'),

  /// 1,9 km, 90 km, 21,1 km (Ironman 70.3).
  middle('Mitteldistanz'),

  /// Challenge „100“: 2 km, 80 km, 18 km – ersetzt seit 2027 die meisten Mitteldistanzen von Challenge.
  hundred('100er-Distanz'),

  /// Radmarathon, z. B. Mallorca 312.
  granFondo('Radmarathon'),

  /// Etappe einer Rundfahrt.
  stage('Etappe');

  const RaceDistance(this._label);

  final String _label;
  String get label => tr(_label);
}

/// Gruppen im Katalog.
enum RaceRegion {
  europe('Europa'),
  northAmerica('Nordamerika'),
  latinAmerica('Mittel- und Südamerika'),
  africaMiddleEast('Afrika und Naher Osten'),
  asiaPacific('Asien und Ozeanien');

  const RaceRegion(this._label);

  final String _label;
  String get label => tr(_label);

  /// Region eines Landes (deutscher Name wie in [RaceCourse.country]); `null` für ein unbekanntes Land.
  static RaceRegion? of(String country) => _countries[country];

  static const _countries = {
    'Belgien': europe, 'Dänemark': europe, 'Deutschland': europe, 'Estland': europe, 'Finnland': europe,
    'Frankreich': europe, 'Griechenland': europe, 'Großbritannien': europe, 'Italien': europe, 'Kroatien': europe,
    'Luxemburg': europe, 'Niederlande': europe, 'Österreich': europe, 'Polen': europe, 'Portugal': europe,
    'Schweden': europe, 'Schweiz': europe, 'Serbien': europe, 'Slowakei': europe, 'Spanien': europe,
    'Tschechien': europe, 'Türkei': europe, 'Aserbaidschan': europe, 'Usbekistan': asiaPacific, //
    'USA': northAmerica, 'Kanada': northAmerica, //
    'Mexiko': latinAmerica, 'El Salvador': latinAmerica, 'Panama': latinAmerica, 'Puerto Rico': latinAmerica,
    'Argentinien': latinAmerica, 'Brasilien': latinAmerica, 'Chile': latinAmerica, 'Kolumbien': latinAmerica,
    'Paraguay': latinAmerica, 'Peru': latinAmerica, 'Uruguay': latinAmerica, //
    'Ägypten': africaMiddleEast, 'Bahrain': africaMiddleEast, 'Israel': africaMiddleEast, 'Katar': africaMiddleEast,
    'Marokko': africaMiddleEast, 'Oman': africaMiddleEast, 'Ruanda': africaMiddleEast, 'Südafrika': africaMiddleEast,
    'Vereinigte Arabische Emirate': africaMiddleEast, //
    'Australien': asiaPacific, 'China': asiaPacific, 'Indien': asiaPacific, 'Japan': asiaPacific,
    'Malaysia': asiaPacific, 'Neuseeland': asiaPacific, 'Philippinen': asiaPacific, 'Südkorea': asiaPacific,
    'Taiwan': asiaPacific, 'Vietnam': asiaPacific,
  };
}

/// Filter im Katalog.
enum RaceFilter {
  all('Alle'),
  ironman('Ironman'),
  ironman703('Ironman 70.3'),
  challenge('Challenge'),
  tourDeFrance('Tour de France'),
  granFondo('Radmarathon');

  const RaceFilter(this._label);

  final String _label;
  String get label => tr(_label);

  bool matches(RaceCourse course) => switch (this) {
    all => true,
    ironman => course.series == RaceSeries.ironman && course.distance == RaceDistance.full,
    ironman703 => course.series == RaceSeries.ironman && course.distance == RaceDistance.middle,
    challenge => course.series == RaceSeries.challenge,
    tourDeFrance => course.series == RaceSeries.tourDeFrance,
    granFondo => course.distance == RaceDistance.granFondo,
  };
}

/// Eine Rennstrecke im Katalog.
final class RaceCourse {
  const RaceCourse({
    required this.id,
    required this.name,
    required this.series,
    required this.distance,
    required this.place,
    required this.country,
    this.page,
    this.download,
    this.searchQuery,
    this._note,
    this.trainingLap,
    this.stage,
    this.stageKilometers,
    this.stageKind,
  });

  final String id;
  final String name;
  final RaceSeries series;
  final RaceDistance distance;

  /// Austragungsort (deutsche Schreibweise, wo es eine gibt).
  final String place;

  /// Land auf Deutsch; bestimmt die [region].
  final String country;

  /// Seite mit der Radstrecke: beim Veranstalter oder bei Ride with GPS ([RaceCourseLinks]).
  final String? page;

  /// Direkter Download der Radstrecke (GPX oder ZIP mit GPX).
  final String? download;

  /// Eigene Suche, wo die erzeugte nicht passt.
  final String? searchQuery;

  /// Hinweis zur Datei, z. B. „nur am Renntag“.
  final String? _note;
  String? get note => switch (_note) {
    final note? => tr(note),
    null => null,
  };

  /// Trainingsrunde des Veranstalters, falls die Rennstrecke noch nicht freigegeben ist.
  final String? trainingLap;

  /// Nummer der Etappe bei einer Rundfahrt.
  final int? stage;

  /// Länge und Art der Etappe, z. B. „162 km, Berge“.
  String? get stageFacts => switch (stageKind) {
    final kind? => '$stageKilometers km, ${tr(kind)}',
    null => null,
  };

  final int? stageKilometers;
  final String? stageKind;

  String get label => switch (stage) {
    final stage? => tr('{0}, Etappe {1}', [CyclingCourses.tour, stage]),
    null => tr(name),
  };

  /// „Langdistanz“, „Mitteldistanz“, „100er-Distanz“ oder „Radmarathon“; bei Etappen Länge und Art.
  String get distanceClass => stageFacts ?? distance.label;

  /// Name der gespeicherten Strecke: „Ironman Frankfurt (Langdistanz)“, bei Etappen mit Start und Ziel.
  String get title => '$label (${stage == null ? distanceClass : tr(place)})';

  /// Überschrift im Katalog: Region, bei Radrennen das Rennen.
  String get group => switch (series) {
    RaceSeries.tourDeFrance => CyclingCourses.tour,
    RaceSeries.mallorca312 => RaceDistance.granFondo.label,
    _ => region.label,
  };

  RaceRegion get region => RaceRegion.of(country) ?? RaceRegion.europe;

  /// Name ohne Serie, z. B. „Kraichgau“ für „Ironman 70.3 Kraichgau“.
  String get shortName => label.replaceFirst(_series, '');

  static final _series = RegExp(r'^(Ironman 70\.3|Ironman|Challenge) ');

  /// Ort und Land, z. B. „Bad Schönborn, Deutschland“.
  String get location => '${tr(place)}, ${tr(country)}';

  /// Suche nach der Radstrecke: Name des Rennens, dazu der Ort, wenn er nicht schon im Namen steckt.
  String get query {
    if (searchQuery case final query?) return query;
    final brand = name.replaceFirst('Ironman', 'IRONMAN');
    final town = place.replaceAll(RegExp(r'\s*\(.*\)'), '');
    final nameWords = RaceCourses.searchKey(name).split(' ').toSet();
    final named = RaceCourses.searchKey(town).split(' ').any((word) => word.length > 3 && nameWords.contains(word));
    return '${named ? brand : '$brand $town'} Bike Course GPX';
  }

  /// Wo die Strecke zu finden ist: Seite, sonst Suche.
  Uri get source => page != null ? Uri.parse(page!) : RaceCourses.webSearch(query);

  /// Die Seite liegt bei Ride with GPS: GPX gibt es dort nur mit (kostenlosem) Konto über „Export“.
  bool get onRideWithGps => source.host == 'ridewithgps.com';
}

abstract final class RaceCourses {
  /// Zuerst die Rennen, die der Nutzer am 13.12.2026 als erste wollte; danach weitere.
  static const featured = {
    'ironman-kona',
    'ironman-frankfurt',
    'ironman-703-duisburg',
    'challenge-roth',
    'challenge-almere-middle',
    'mallorca-312',
  };

  /// Alle Rennen; Reihenfolge: Ironman, Ironman 70.3, Challenge (in der App nach Region und Name sortiert), Radrennen.
  static final all = <RaceCourse>[
    for (final (id, name, place, country) in _ironman)
      RaceCourse(
        id: 'ironman-$id',
        name: 'Ironman $name',
        series: RaceSeries.ironman,
        distance: RaceDistance.full,
        place: place,
        country: country,
        page: RaceCourseLinks.page('ironman-$id'),
      ),
    for (final (id, name, place, country) in _ironman703)
      RaceCourse(
        id: 'ironman-703-$id',
        name: 'Ironman 70.3 $name',
        series: RaceSeries.ironman,
        distance: RaceDistance.middle,
        place: place,
        country: country,
        page: RaceCourseLinks.page('ironman-703-$id'),
      ),
    ..._challengeWithFiles,
    for (final (id, name, place, country, distances) in _challenge)
      for (final distance in distances)
        RaceCourse(
          id: _challengeId(id, distance),
          name: 'Challenge $name',
          series: RaceSeries.challenge,
          distance: distance,
          place: place,
          country: country,
          page: RaceCourseLinks.page(_challengeId(id, distance)),
        ),
    ...CyclingCourses.all,
  ];

  /// Überschriften im Katalog in ihrer Reihenfolge.
  static List<String> get groups => [
    for (final region in RaceRegion.values) region.label,
    CyclingCourses.tour,
    RaceDistance.granFondo.label,
  ];

  /// Kennung der Langdistanz ohne Zusatz, sonst mit „-middle“ bzw. „-hundred“.
  static String _challengeId(String id, RaceDistance distance) =>
      'challenge-$id${distance == RaceDistance.full ? '' : '-${distance.name}'}';

  static RaceCourse? byId(String? id) => all.where((course) => course.id == id).firstOrNull;

  /// Rennen zum Suchtext (Name, Ort oder Land; ohne Rücksicht auf Akzente) und Filter; sortiert nach dem Namen ohne
  /// Serie (wie im Katalog), bei gleichem Namen die längere Distanz zuerst; Etappen nach Nummer.
  static List<RaceCourse> search(String text, {RaceFilter filter = RaceFilter.all}) {
    final words = searchKey(text).split(' ').where((word) => word.isNotEmpty).toList();
    final found = [
      for (final course in all)
        if (filter.matches(course) &&
            words.every(
              searchKey('${course.name} ${course.label} ${course.place} ${course.country} ${course.location}').contains,
            ))
          course,
    ];
    int order(RaceCourse a, RaceCourse b) {
      if ((a.stage, b.stage) case (final first?, final second?)) return first.compareTo(second);
      final byName = searchKey(a.shortName).compareTo(searchKey(b.shortName));
      return byName != 0 ? byName : a.distance.index.compareTo(b.distance.index);
    }

    return found..sort(order);
  }

  /// Vergleichsschlüssel: klein, ohne Akzente; „ö“, „oe“ und „o“ gelten gleich („Jönköping“ = „Jonkoping“).
  static String searchKey(String text) =>
      FoodSearch.normalized(text.replaceAll('ø', 'o').replaceAll('Ø', 'o'))
          .replaceAll('ae', 'a')
          .replaceAll('oe', 'o')
          .replaceAll('ue', 'u')
          .replaceAll(RegExp(r"[-'’.,()]"), ' ');

  /// Websuche nach einem Text (für Rennen ohne geprüften Link und Rennen, die nicht im Katalog stehen).
  static Uri webSearch(String query) => Uri.https('www.google.com', '/search', {'q': query});

  // Ironman (Langdistanz): Kennung, Name ohne „Ironman“, Ort, Land.
  static const _ironman = [
    ('kona', 'World Championship Kona', 'Kailua-Kona (Hawaii)', 'USA'),
    ('frankfurt', 'Frankfurt', 'Frankfurt am Main', 'Deutschland'),
    ('hamburg', 'Hamburg', 'Hamburg', 'Deutschland'),
    ('austria', 'Kärnten-Klagenfurt', 'Klagenfurt', 'Österreich'),
    ('lanzarote', 'Lanzarote', 'Puerto del Carmen', 'Spanien'),
    ('vitoria-gasteiz', 'Vitoria-Gasteiz', 'Vitoria-Gasteiz', 'Spanien'),
    ('barcelona', 'Calella-Barcelona', 'Calella', 'Spanien'),
    ('france', 'France', 'Nizza', 'Frankreich'),
    ('tours', 'Tours Métropole', 'Tours', 'Frankreich'),
    ('vichy', 'Vichy', 'Vichy', 'Frankreich'),
    ('switzerland', 'Switzerland', 'Thun', 'Schweiz'),
    ('italy', 'Italy Emilia-Romagna', 'Cervia', 'Italien'),
    ('portugal', 'Portugal-Cascais', 'Cascais', 'Portugal'),
    ('kalmar', 'Kalmar', 'Kalmar', 'Schweden'),
    ('copenhagen', 'Copenhagen', 'Kopenhagen', 'Dänemark'),
    ('tallinn', 'Tallinn', 'Tallinn', 'Estland'),
    ('leeds', 'Leeds', 'Leeds', 'Großbritannien'),
    ('wales', 'Wales', 'Tenby', 'Großbritannien'),
    ('texas', 'Texas', 'The Woodlands', 'USA'),
    ('jacksonville', 'Jacksonville', 'Jacksonville', 'USA'),
    ('lake-placid', 'Lake Placid', 'Lake Placid', 'USA'),
    ('wisconsin', 'Wisconsin', 'Madison', 'USA'),
    ('maryland', 'Maryland', 'Cambridge', 'USA'),
    ('chattanooga', 'Chattanooga', 'Chattanooga', 'USA'),
    ('california', 'California', 'Sacramento', 'USA'),
    ('florida', 'Florida', 'Panama City Beach', 'USA'),
    ('arizona', 'Arizona', 'Tempe', 'USA'),
    ('canada', 'Canada', 'Ottawa', 'Kanada'),
    ('cozumel', 'Cozumel', 'Cozumel', 'Mexiko'),
    ('brasil', 'Brasil', 'Florianópolis', 'Brasilien'),
    ('argentina', 'Argentina', 'San Juan', 'Argentinien'),
    ('chile', 'Chile', 'Valdivia', 'Chile'),
    ('south-africa', 'South Africa', 'Nelson Mandela Bay', 'Südafrika'),
    ('oman', 'Oman', 'Maskat', 'Oman'),
    ('new-zealand', 'New Zealand', 'Taupō', 'Neuseeland'),
    ('australia', 'Australia', 'Port Macquarie', 'Australien'),
    ('cairns', 'Cairns', 'Cairns', 'Australien'),
    ('western-australia', 'Western Australia', 'Busselton', 'Australien'),
    ('taiwan', 'Taiwan', 'Penghu', 'Taiwan'),
    ('vietnam', 'Vietnam', 'Da Nang', 'Vietnam'),
    ('philippines', 'Philippines', 'Subic Bay', 'Philippinen'),
    ('malaysia', 'Malaysia', 'Langkawi', 'Malaysia'),
    ('japan', 'Japan South Hokkaido', 'Hokkaidō', 'Japan'),
    ('korea', 'Gurye Korea', 'Gurye', 'Südkorea'),
  ];

  // Ironman 70.3 (Mitteldistanz): Kennung, Name ohne „Ironman 70.3“, Ort, Land.
  static const _ironman703 = [
    ('duisburg', 'Duisburg', 'Duisburg', 'Deutschland'),
    ('kraichgau', 'Kraichgau', 'Bad Schönborn', 'Deutschland'),
    ('erkner', 'Erkner', 'Erkner', 'Deutschland'),
    ('leipzig', 'Leipzig', 'Leipzig', 'Deutschland'),
    ('zell-am-see', 'Zell am See-Kaprun', 'Zell am See', 'Österreich'),
    ('switzerland', 'Switzerland', 'Rapperswil-Jona', 'Schweiz'),
    ('luxembourg', 'Luxembourg', 'Remich', 'Luxemburg'),
    ('westfriesland', 'Westfriesland', 'Hoorn', 'Niederlande'),
    ('knokke-heist', 'Knokke-Heist', 'Knokke-Heist', 'Belgien'),
    ('elsinore', 'Elsinore', 'Helsingør', 'Dänemark'),
    ('jonkoping', 'Jönköping', 'Jönköping', 'Schweden'),
    ('tallinn', 'Tallinn', 'Tallinn', 'Estland'),
    ('poznan', 'Poznań', 'Posen', 'Polen'),
    ('krakow', 'Kraków', 'Krakau', 'Polen'),
    ('hradec-kralove', 'Hradec Králové', 'Hradec Králové', 'Tschechien'),
    ('bolton', 'Bolton', 'Bolton', 'Großbritannien'),
    ('swansea', 'Swansea', 'Swansea', 'Großbritannien'),
    ('weymouth', 'Weymouth', 'Weymouth', 'Großbritannien'),
    ('nice', 'Nice', 'Nizza', 'Frankreich'),
    ('pays-d-aix', "Pays d'Aix", 'Aix-en-Provence', 'Frankreich'),
    ('vichy', 'Vichy', 'Vichy', 'Frankreich'),
    ('versailles', 'Versailles', 'Versailles', 'Frankreich'),
    ('tours', 'Tours Métropole', 'Tours', 'Frankreich'),
    ('les-sables-d-olonne', "Les Sables d'Olonne-Vendée", "Les Sables-d'Olonne", 'Frankreich'),
    ('valencia', 'Valencia', 'Valencia', 'Spanien'),
    ('mallorca', 'Mallorca', 'Alcúdia', 'Spanien'),
    ('vitoria-gasteiz', 'Vitoria-Gasteiz', 'Vitoria-Gasteiz', 'Spanien'),
    ('malaga', 'Málaga', 'Málaga', 'Spanien'),
    ('cascais', 'Portugal-Cascais', 'Cascais', 'Portugal'),
    ('venice-jesolo', 'Venice-Jesolo', 'Jesolo', 'Italien'),
    ('alghero', 'Alghero', 'Alghero', 'Italien'),
    ('emilia-romagna', 'Italy Emilia-Romagna', 'Cervia', 'Italien'),
    ('porec', 'Poreč', 'Poreč', 'Kroatien'),
    ('belgrade', 'Belgrade', 'Belgrad', 'Serbien'),
    ('costa-navarino', 'Costa Navarino', 'Costa Navarino', 'Griechenland'),
    ('turkiye', 'Türkiye', 'Belek', 'Türkei'),
    ('baku', 'Baku', 'Baku', 'Aserbaidschan'),
    ('oceanside', 'Oceanside', 'Oceanside', 'USA'),
    ('st-george', 'St. George', 'St. George', 'USA'),
    ('texas', 'Texas', 'Galveston', 'USA'),
    ('dallas', 'Dallas-Little Elm', 'Little Elm', 'USA'),
    ('waco', 'Waco', 'Waco', 'USA'),
    ('gulf-coast', 'Gulf Coast', 'Panama City Beach', 'USA'),
    ('florida', 'Florida', 'Haines City', 'USA'),
    ('chattanooga', 'Chattanooga', 'Chattanooga', 'USA'),
    ('augusta', 'Augusta', 'Augusta (Georgia)', 'USA'),
    ('north-carolina', 'North Carolina', 'Wilmington', 'USA'),
    ('eagleman', 'Eagleman', 'Cambridge', 'USA'),
    ('atlantic-city', 'Atlantic City', 'Atlantic City', 'USA'),
    ('new-york', 'New York', 'Jones Beach', 'USA'),
    ('pennsylvania', 'Pennsylvania Happy Valley', 'State College', 'USA'),
    ('maine', 'Maine', 'Augusta (Maine)', 'USA'),
    ('ohio', 'Ohio', 'Delaware (Ohio)', 'USA'),
    ('steelhead', 'Steelhead', 'Benton Harbor', 'USA'),
    ('rockford', 'Rockford', 'Rockford', 'USA'),
    ('wisconsin', 'Wisconsin', 'Madison', 'USA'),
    ('des-moines', 'Des Moines', 'Des Moines', 'USA'),
    ('omaha', 'Omaha', 'Omaha', 'USA'),
    ('boulder', 'Boulder', 'Boulder', 'USA'),
    ('ruidoso', 'Ruidoso', 'Ruidoso', 'USA'),
    ('boise', 'Boise', 'Boise', 'USA'),
    ('coeur-d-alene', "Coeur d'Alene", "Coeur d'Alene", 'USA'),
    ('washington-tri-cities', 'Washington Tri-Cities', 'Richland', 'USA'),
    ('oregon', 'Oregon', 'Salem', 'USA'),
    ('northern-california', 'Northern California', 'Redding', 'USA'),
    ('santa-cruz', 'Santa Cruz', 'Santa Cruz', 'USA'),
    ('morro-bay', 'Morro Bay', 'Morro Bay', 'USA'),
    ('superfrog', 'Superfrog', 'Coronado', 'USA'),
    ('indian-wells', 'Indian Wells-La Quinta', 'La Quinta', 'USA'),
    ('hawaii', 'Hawaii', 'Kohala Coast (Hawaii)', 'USA'),
    ('calgary', 'Calgary', 'Calgary', 'Kanada'),
    ('mont-tremblant', 'Mont-Tremblant', 'Mont-Tremblant', 'Kanada'),
    ('muskoka', 'Muskoka', 'Huntsville', 'Kanada'),
    ('los-cabos', 'Los Cabos', 'Los Cabos', 'Mexiko'),
    ('monterrey', 'Monterrey', 'Monterrey', 'Mexiko'),
    ('campeche', 'Campeche', 'Campeche', 'Mexiko'),
    ('veracruz', 'Veracruz', 'Veracruz', 'Mexiko'),
    ('cozumel', 'Cozumel', 'Cozumel', 'Mexiko'),
    ('san-salvador', 'San Salvador', 'San Salvador', 'El Salvador'),
    ('panama', 'Panama', 'Panama-Stadt', 'Panama'),
    ('puerto-rico', 'Puerto Rico', 'San Juan', 'Puerto Rico'),
    ('barranquilla', 'Barranquilla', 'Barranquilla', 'Kolumbien'),
    ('cartagena', 'Cartagena', 'Cartagena', 'Kolumbien'),
    ('peru', 'Peru', 'Lima', 'Peru'),
    ('pucon', 'Pucón', 'Pucón', 'Chile'),
    ('puerto-varas', 'Puerto Varas', 'Puerto Varas', 'Chile'),
    ('valdivia', 'Valdivia', 'Valdivia', 'Chile'),
    ('buenos-aires', 'Buenos Aires', 'Buenos Aires', 'Argentinien'),
    ('punta-del-este', 'Punta del Este', 'Punta del Este', 'Uruguay'),
    ('encarnacion', 'Encarnación', 'Encarnación', 'Paraguay'),
    ('florianopolis', 'Florianópolis', 'Florianópolis', 'Brasilien'),
    ('curitiba', 'Curitiba', 'Curitiba', 'Brasilien'),
    ('sao-paulo', 'São Paulo', 'São Paulo', 'Brasilien'),
    ('rio-de-janeiro', 'Rio de Janeiro', 'Rio de Janeiro', 'Brasilien'),
    ('brasilia', 'Brasília', 'Brasília', 'Brasilien'),
    ('sergipe', 'Sergipe', 'Aracaju', 'Brasilien'),
    ('sharm-el-sheikh', 'Sharm El Sheikh', 'Scharm El-Scheich', 'Ägypten'),
    ('agadir', 'Agadir', 'Agadir', 'Marokko'),
    ('durban', 'Durban', 'Durban', 'Südafrika'),
    ('mossel-bay', 'Mossel Bay', 'Mossel Bay', 'Südafrika'),
    ('rwanda', 'Rwanda', 'Rubavu', 'Ruanda'),
    ('bahrain', 'Bahrain', 'Manama', 'Bahrain'),
    ('doha', 'Doha', 'Doha', 'Katar'),
    ('oman', 'Oman', 'Maskat', 'Oman'),
    ('dhofar', 'Dhofar', 'Salala', 'Oman'),
    ('goa', 'Goa', 'Goa', 'Indien'),
    ('langkawi', 'Langkawi', 'Langkawi', 'Malaysia'),
    ('desaru', 'Desaru Coast', 'Desaru', 'Malaysia'),
    ('phu-quoc', 'Phu Quoc', 'Phu Quoc', 'Vietnam'),
    ('subic-bay', 'Subic Bay', 'Subic Bay', 'Philippinen'),
    ('lapu-lapu', 'Lapu-Lapu', 'Cebu', 'Philippinen'),
    ('davao', 'Davao', 'Davao', 'Philippinen'),
    ('kenting', 'Kenting', 'Kenting', 'Taiwan'),
    ('dali', 'Dali', 'Dali', 'China'),
    ('hengqin', 'Hengqin', 'Zhuhai', 'China'),
    ('geelong', 'Geelong', 'Geelong', 'Australien'),
    ('melbourne', 'Melbourne', 'St Kilda', 'Australien'),
    ('western-sydney', 'Western Sydney', 'Penrith', 'Australien'),
    ('sunshine-coast', 'Sunshine Coast', 'Mooloolaba', 'Australien'),
    ('cairns', 'Cairns', 'Cairns', 'Australien'),
    ('port-macquarie', 'Port Macquarie', 'Port Macquarie', 'Australien'),
    ('western-australia', 'Western Australia', 'Busselton', 'Australien'),
    ('taupo', 'Taupō', 'Taupō', 'Neuseeland'),
  ];

  // Challenge mit geprüftem Link oder Download.
  static const _challengeWithFiles = [
    RaceCourse(
      id: 'challenge-roth',
      name: 'Challenge Roth',
      series: RaceSeries.challenge,
      distance: RaceDistance.full,
      place: 'Roth',
      country: 'Deutschland',
      page: 'https://www.challenge-roth.com/de/streckeninfo.html',
      download:
          'https://www.challenge-roth.com/files/downloads/Streckeninfo/DATEV%20Challenge%20Roth%20Bike%20Course.zip',
    ),
    RaceCourse(
      id: 'challenge-almere',
      name: 'Challenge Almere-Amsterdam',
      series: RaceSeries.challenge,
      distance: RaceDistance.full,
      place: 'Almere',
      country: 'Niederlande',
      page: 'https://afstandmeten.nl/index.php?id=4184461',
      note: 'Die Datei gibt der Veranstalter erst am Renntag frei; bis dahin die Trainingsrunde.',
      trainingLap: 'https://afstandmeten.nl/index.php?id=4186166',
    ),
    RaceCourse(
      id: 'challenge-almere-middle',
      name: 'Challenge Almere-Amsterdam',
      series: RaceSeries.challenge,
      distance: RaceDistance.middle,
      place: 'Almere',
      country: 'Niederlande',
      page: 'https://afstandmeten.nl/index.php?id=3438914',
      note: 'Die Datei gibt der Veranstalter erst am Renntag frei.',
    ),
  ];

  // Weitere Challenge-Rennen (ohne Datei des Veranstalters): Kennung, Name ohne „Challenge“, Ort, Land, Distanzen.
  // Kennung der Langdistanz ohne Zusatz, sonst mit „-middle“ bzw. „-hundred“.
  static const _challenge = [
    ('israman', 'Israman', 'Eilat', 'Israel', [RaceDistance.full, RaceDistance.middle]),
    (
      'sir-bani-yas',
      'Sir Bani Yas',
      'Sir Bani Yas',
      'Vereinigte Arabische Emirate',
      [RaceDistance.full, RaceDistance.middle],
    ),
    ('taiwan', 'Taiwan', 'Taitung', 'Taiwan', [RaceDistance.full, RaceDistance.middle]),
    ('quebec', 'Québec', 'Québec', 'Kanada', [RaceDistance.middle]),
    ('montreal', 'Esprit Montréal', 'Montréal', 'Kanada', [RaceDistance.middle]),
    ('turku', 'Turku', 'Turku', 'Finnland', [RaceDistance.middle]),
    ('sanremo', 'Sanremo', 'Sanremo', 'Italien', [RaceDistance.middle]),
    ('canberra', 'Canberra', 'Canberra', 'Australien', [RaceDistance.middle]),
    ('florianopolis', 'Florianópolis', 'Florianópolis', 'Brasilien', [RaceDistance.middle, RaceDistance.hundred]),
    ('wanaka', 'Wānaka', 'Wānaka', 'Neuseeland', [RaceDistance.hundred]),
    ('gran-canaria', 'Mogán-Gran Canaria', 'Mogán', 'Spanien', [RaceDistance.hundred]),
    ('salou', 'Salou-Costa Daurada', 'Salou', 'Spanien', [RaceDistance.hundred]),
    ('peguera', 'Peguera-Mallorca', 'Peguera', 'Spanien', [RaceDistance.hundred]),
    ('barcelona', 'Barcelona', 'Barcelona', 'Spanien', [RaceDistance.hundred]),
    ('cesenatico', 'Cesenatico', 'Cesenatico', 'Italien', [RaceDistance.hundred]),
    ('forte-village', 'Forte Village', 'Santa Margherita di Pula (Sardinien)', 'Italien', [RaceDistance.hundred]),
    ('the-championship', 'The Championship', 'Šamorín', 'Slowakei', [RaceDistance.hundred]),
    ('gdansk', 'Gdańsk', 'Danzig', 'Polen', [RaceDistance.hundred]),
    ('walchsee', 'Kaiserwinkl-Walchsee', 'Walchsee', 'Österreich', [RaceDistance.hundred]),
    ('vieux-boucau', 'Vieux-Boucau', 'Vieux-Boucau-les-Bains', 'Frankreich', [RaceDistance.hundred]),
    ('samarkand', 'Samarkand', 'Samarkand', 'Usbekistan', [RaceDistance.hundred]),
    ('fortaleza', 'Fortaleza', 'Fortaleza', 'Brasilien', [RaceDistance.hundred]),
    ('gunsan', 'Gunsan-Saemangeum', 'Gunsan', 'Südkorea', [RaceDistance.hundred]),
    ('shanghai', 'Shanghai', 'Shanghai', 'China', [RaceDistance.hundred]),
    ('xiamen', 'Xiamen', 'Xiamen', 'China', [RaceDistance.hundred]),
  ];
}
