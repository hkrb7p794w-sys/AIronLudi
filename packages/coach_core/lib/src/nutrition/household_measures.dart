import '../l10n/l10n.dart';
import 'bls.dart';
import 'food_search.dart';
import 'meal.dart';

/// Haushaltsmaße mit üblichen Mengen („1 EL Öl = 10 g“, „1 Scheibe Brot = 50 g“), wenn das Lebensmittel selbst keine
/// Portion nennt. Richtwerte zum Antippen – die genaue Menge bleibt jederzeit in Gramm änderbar.
abstract final class HouseholdMeasures {
  /// Wortende (kleingeschrieben, Umlaute ausgeschrieben) → Maße, üblichstes zuerst. Der erste Treffer gilt, daher
  /// Genaueres („erdnussbutter“) vor Allgemeinem („butter“). „=“ am Anfang: nur das ganze Wort („ei“, nicht „brei“).
  static const List<(String, List<Portion>)> _table = [
    // Aufstriche, Fette, Süßes
    ('erdnussbutter nussmus mandelmus tahin', [Portion('EL', 15), Portion('TL', 5)]),
    ('buttermilch', _milk),
    ('butterkaese', _cheese),
    ('kraeuterbutter butter margarine', [Portion('TL', 5), Portion('EL', 12)]),
    ('oel', [Portion('EL', 10), Portion('TL', 4)]),
    ('honig sirup agavendicksaft', [Portion('EL', 20), Portion('TL', 7)]),
    ('marmelade konfituere nutella nussnougatcreme gelee', [Portion('EL', 20), Portion('TL', 10)]),
    ('puderzucker zucker', [Portion('TL', 4), Portion('EL', 12)]),
    ('mayonnaise ketchup senf remoulade pesto dressing', [Portion('EL', 15), Portion('TL', 5)]),
    ('tomatenmark hummus', [Portion('EL', 20), Portion('TL', 7)]),
    ('essig sojasauce sojasosse', [Portion('EL', 15), Portion('TL', 5)]),
    // Milchprodukte und Käse
    ('frischkaese', [Portion('EL', 30), Portion('TL', 10)]),
    ('huettenkaese quark magerquark skyr joghurt jogurt', [Portion('Becher', 150), Portion('EL', 30)]),
    ('schmand =sahne schlagsahne =fraiche', [Portion('EL', 15), Portion('Becher', 200)]),
    ('mozzarella', [Portion('Kugel', 125), Portion('Scheibe', 20)]),
    ('parmesan', [Portion('EL', 8)]),
    ('leberkaese fleischkaese', [Portion('Scheibe', 100)]),
    ('kochkaese schichtkaese', [Portion('EL', 30)]),
    ('schafskaese =feta', [Portion('Portion', 50)]),
    ('grillkaese ofenkaese', []),
    ('gouda emmentaler edamer tilsiter cheddar leerdammer maasdamer schnittkaese kaese', _cheese),
    ('=milch vollmilch frischmilch hmilch haferdrink sojadrink mandeldrink hafermilch sojamilch mandelmilch', _milk),
    // Getreide
    ('knaeckebrot', [Portion('Scheibe', 10)]),
    ('toast toastbrot', [Portion('Scheibe', 25)]),
    ('brot', [Portion('Scheibe', 50)]),
    ('broetchen semmel', [Portion('Stück', 60), Portion('Hälfte', 30)]),
    ('brezel breze laugenbrezel', [Portion('Stück', 80)]),
    ('croissant hoernchen', [Portion('Stück', 60)]),
    ('haferflocken', [Portion('Portion', 50), Portion('EL', 10), Portion('Tasse', 90)]),
    ('flocken', [Portion('EL', 10)]),
    ('muesli granola', [Portion('Schale', 60), Portion('EL', 15)]),
    ('riegel', [Portion('Riegel', 40)]),
    ('mehl griess', [Portion('Tasse', 125), Portion('EL', 10)]),
    ('=reis basmatireis naturreis jasminreis', _rice),
    ('lebkuchen', [Portion('Stück', 30)]),
    ('kuchen torte strudel', [Portion('Stück', 100)]),
    ('waffel reiswaffel maiswaffel', [Portion('Stück', 8)]),
    ('pizza', [Portion('Stück', 350), Portion('Hälfte', 175)]),
    // Eier, Fleisch, Wurst
    ('=ei =eier huehnerei huehnereier spiegelei ruehrei', [Portion('Stück', 55)]),
    ('bratwurst currywurst bockwurst weisswurst', [Portion('Stück', 130)]),
    ('cocktailwuerstchen', [Portion('Stück', 10)]),
    ('kaesewiener wuerstchen', [Portion('Stück', 50)]),
    ('leberwurst teewurst', [Portion('EL', 20)]),
    ('salami', [Portion('Scheibe', 8)]),
    ('schinken lachsschinken kochschinken', [Portion('Scheibe', 20)]),
    ('wurst aufschnitt', [Portion('Scheibe', 15)]),
    // Obst und Gemüse
    ('banane bananen', [Portion('Stück', 120)]),
    ('=apfel =aepfel', [Portion('Stück', 150)]),
    ('=birne =birnen orange orangen nektarine nektarinen', [Portion('Stück', 150)]),
    ('pfirsich pfirsiche', [Portion('Stück', 130)]),
    ('kiwi kiwis', [Portion('Stück', 75)]),
    ('mandarine mandarinen clementine clementinen', [Portion('Stück', 60)]),
    ('pflaume pflaumen zwetschge zwetschgen aprikose aprikosen', [Portion('Stück', 35)]),
    ('dattel datteln', [Portion('Stück', 8)]),
    ('avocado', [Portion('Stück', 150), Portion('Hälfte', 75)]),
    ('beeren =beere trauben', [Portion('Handvoll', 60), Portion('Schale', 125)]),
    ('kirschtomate kirschtomaten cherrytomaten', [Portion('Stück', 15), Portion('Handvoll', 75)]),
    ('=tomate =tomaten', [Portion('Stück', 80)]),
    ('=paprika gemuesepaprika', [Portion('Stück', 150)]),
    ('=karotte =karotten =moehre =moehren', [Portion('Stück', 80)]),
    ('=gurke salatgurke', [Portion('Stück', 400), Portion('Scheibe', 8)]),
    ('=kartoffel =kartoffeln suesskartoffel', [Portion('Stück', 100)]),
    ('=zwiebel =zwiebeln', [Portion('Stück', 80)]),
    // Nüsse, Samen, Snacks
    // Einzeln stehend („Schwein Nuss“, „Nuss-Nougat“) keine Nüsse zum Essen.
    ('=nuss muskatnuss', []),
    (
      'nuss nuesse mandeln mandel cashews cashewkerne pistazien erdnusskerne',
      [Portion('Handvoll', 30), Portion('EL', 10)],
    ),
    ('samen leinsamen kerne', [Portion('EL', 10), Portion('TL', 4)]),
    ('schokolade', [Portion('Stück', 5), Portion('Riegel', 17), Portion('Tafel', 100)]),
    ('keks kekse', [Portion('Stück', 10)]),
    ('proteinpulver eiweisspulver whey', [Portion('Messlöffel', 30)]),
    // Getränke
    ('=rum =gin cognac weinbrand likoer schnaps wodka whisky obstbrand', [Portion('Glas', 20)]),
    ('espresso', [Portion('Tasse', 40)]),
    ('eistee', _glass),
    ('kaffee tee cappuccino kakao', [Portion('Tasse', 200)]),
    ('=wein rotwein weisswein sekt', [Portion('Glas', 150)]),
    ('=bier weissbier weizenbier pils', [Portion('Flasche', 500), Portion('Glas', 300)]),
    ('wasser saft schorle limonade =cola', _glass),
  ];

  static const _milk = [Portion('Glas', 200), Portion('Schuss', 30)];
  static const _cheese = [Portion('Scheibe', 30)];
  static const _glass = [Portion('Glas', 200), Portion('Flasche', 500)];
  static const _rice = [Portion('Portion', 60), Portion('Tasse', 180), Portion('EL', 15)];

  /// Gekocht nimmt Reis Wasser auf: andere Mengen als trocken.
  static const _cookedRice = [Portion('Portion', 180), Portion('Tasse', 160), Portion('EL', 25)];

  /// Ab hier folgt eine Beilage oder Beschreibung: „Joghurt | mit Frucht“, „Hühnerei | (Größe M)“.
  static final _rest = RegExp(r',|\(|\bmit\b|\bund\b|\baus\b|\bin\b|\bim\b|/|&', caseSensitive: false);

  /// Verarbeitet: Maße des frischen Lebensmittels passen nicht („Apfel getrocknet“).
  static final _processed = RegExp('getrocknet|pulver|konzentrat|eigelb|eiklar|gewürzgurke');

  /// Gerichte, Teige und Mischungen heißen nach ihren Zutaten, haben aber nicht deren Maße („Kartoffelsalat“,
  /// „Tomaten-Paprikasalat“, „Eier-Frischteigwaren“).
  static final _dish = RegExp(
    r'(salat|(?<!soja)sauce|suppe|eintopf|gratin|auflauf|teig|teigwaren|fuellung|gefuellt|mischung|masse|boden|brei|'
    r'pueree|(birnen|apfel|frucht)mus|kompott|pastete|pralinen|cookies|gebaeck|plunder|schnecken|gemuese|starke|staerke|'
    r'kleie|speiseeis|aufstrich|misch|backhendl)( |$)',
  );

  static const _drinks = {'Glas', 'Flasche', 'Tasse', 'Schuss'};

  /// Maße für eine Position: Auf Englisch zählt der deutsche Name aus dem BLS oder der KI, denn die Tabelle ist deutsch.
  static List<Portion> ofItem(MealItem item) {
    final code = item.blsCode;
    final german = L10n.isEnglish ? (code == null ? null : BLS.food(code)?.name) ?? item.searchTerm : null;
    return of(german ?? item.name, isDrink: item.isDrink);
  }

  /// Übliche Maße für [name]; leer, wenn nichts Passendes bekannt ist. Im Deutschen steht die Hauptsache hinten
  /// („Butter Keks“ = Keks), daher zählt das letzte bekannte Wort.
  static List<Portion> of(String name, {bool isDrink = false}) {
    final lower = name.toLowerCase();
    if (_processed.hasMatch(lower) && !RegExp('proteinpulver|eiwei(ß|ss)pulver|whey').hasMatch(lower)) return const [];
    final words = FoodSearch.words(name.split(_rest).first);
    if (_dish.hasMatch(words.join(' '))) return const [];
    for (final word in words.reversed) {
      for (final (endings, measures) in _table) {
        final hit = endings
            .split(' ')
            .any((ending) => ending.startsWith('=') ? word == ending.substring(1) : word.endsWith(ending));
        if (!hit) continue;
        // „Apfelschorle“, nicht „1 Stück Fruchtsaftschorle Apfel“.
        if (isDrink && !measures.every((measure) => _drinks.contains(measure.name))) continue;
        return measures == _rice && RegExp('gekocht|gedünstet|gegart').hasMatch(lower) ? _cookedRice : measures;
      }
    }
    return const [];
  }
}
