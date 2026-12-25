/// Englische Zutatennamen für Ernährungsweise und Allergene. Englisch schreibt Zusammensetzungen getrennt, deshalb
/// zählen hier ganze Wörter; Ersatzprodukte („almond milk“, „corn tortilla“) werden vorher herausgenommen.
abstract final class EnglishIngredients {
  static RegExp _words(String pattern) => RegExp('\\b(?:$pattern)\\b', caseSensitive: false);

  static final _plantDairy = _words(
    '(?:almond|oat|soya?|coconut|rice|cashew|hazelnut|pea|peanut|nut|hemp|cocoa|shea|apple|vegan|plant[- ]based) '
    '(?:milk|cream|yogh?urt|butter|cheese|drink)|butter ?beans?|cream of tartar',
  );
  static final _plantMeat = _words(
    '(?:soya?|pea|tofu|seitan|jackfruit) (?:mince|meat|sausages?|schnitzel|chunks)|coconut meat',
  );
  static final _glutenFreeGrains = _words(
    '(?:rice|corn|maize|buckwheat|chickpea|almond|coconut|tapioca|potato|gram|cassava|lentil|glass|shirataki|konjac|'
    'lettuce) (?:flour|noodles?|pasta|tortillas?|cakes?|crackers?|wraps?|starch)|oyster mushrooms?',
  );

  /// Englische Wörter, in denen ein deutsches Stichwort steckt („broth“ enthält „Brot“).
  static final _harmless = _words('broths?|fermented|al dente|tamarind|speckled');

  static final _meat = _words(
    r'\w*meat|meatballs?|beef|steaks?|veal|pork|ham|gammon|bacon|pancetta|prosciutto|chorizo|salami|pepperoni|'
    'sausages?|frankfurters?|hot ?dogs?|hamburgers?|burger patt(?:y|ies)|chicken|poultry|turkey|duck|goose|lamb|'
    'mutton|venison|rabbit|mince|liver|lard|gelatine?|jerky|pastrami|brisket|spare ?ribs|kebabs?|quail|pheasant|bison|'
    'boar|oxtail|tallow|suet',
  );
  static final _fish = _words(
    r'\w*fish|salmon|tuna|trout|cod|haddock|pollock|herrings?|mackerel|sardines?|anchov(?:y|ies)|plaice|sole|halibut|'
    '(?:sea ?)?bass|(?:sea ?)?bream|tilapia|carp|pike|perch|hake|sprats?|kippers?|eels?|caviar|roe|surimi|snapper|'
    'barramundi|turbot|dashi|bonito|whitebait',
  );
  static final _shellfish = _words(
    'shellfish|seafood|shrimps?|prawns?|crabs?|crabmeat|lobsters?|crayfish|crawfish|langoustines?|mussels?|clams?|'
    'oysters?(?! mushrooms?)|scallops?|squid|calamari|octopus|cuttlefish|cockles?|krill|whelks?|abalone',
  );
  static final _dairy = _words(
    r'milk|buttermilk|cream|yogh?urts?|\w*cheese|cheesecake|butter|curds?|whey|custard|creme|paneer|parmesan|stilton|'
    'edam|swiss|dairy',
  );
  static final _egg = _words(
    'eggs?|yolks?|eggnog|meringues?|omelett?es?|hollandaise|frittata|tartare? sauce|frangipane',
  );
  static final _gluten = _words(
    r'wheat|flour|\w*bread|breadcrumbs?|breaded|battered|rolls?|buns?|bagels?|pitt?as?|naan|tortillas?|wraps?|bulgh?ur|'
    'semolina|spelt|rye|barley|oats?|oatmeal|porridge|granola|muesli|noodles?|pasta|macaroni|dough|pastry|filo|phyllo|'
    'crackers?|biscuits?|cookies?|cakes?|waffles?|pancakes?|croutons?|malt|farro|kamut|triticale|freekeh|pretzels?|beer|'
    'crumpets?|muffins?|baklava|soy sauce|soya sauce|shoyu|hoisin',
  );
  static final _nuts = _words(
    r'nuts?|almonds?|walnuts?|hazelnuts?|cashews?|pistachios?|pecans?|macadamias?|baklava|frangipane',
  );
  static final _peanuts = _words('peanuts?|groundnuts?|satay');
  static final _soy = _words(r'soy\w*|tamari|shoyu|hoisin|natto|tvp');
  static final _sesame = _words(r'sesame|halva|hoisin|gomasio');
  static final _honey = _words('honey|honeycomb');
  static final _plantBased = _words('vegetarian|veggie|plant[- ]based|meat[- ]free|meatless');

  static bool isPlantBased(String name) => _plantBased.hasMatch(name);
  static bool isFree(String name, String of) => _words('$of[- ]free').hasMatch(name);

  /// Name ohne englische Wörter, die ein deutsches Stichwort nur zufällig enthalten.
  static String forGermanWords(String name) => name.replaceAll(_harmless, ' ');
  static String withoutPlantDairy(String name) => name.replaceAll(_plantDairy, ' ');
  static String withoutGlutenFree(String name) => name.replaceAll(_glutenFreeGrains, ' ');

  static bool isMeat(String name) => _meat.hasMatch(name.replaceAll(_plantMeat, ' '));
  static bool isFish(String name) => _fish.hasMatch(name);
  static bool isShellfish(String name) => _shellfish.hasMatch(name);
  static bool isDairy(String name) => !isFree(name, 'dairy') && _dairy.hasMatch(withoutPlantDairy(name));
  static bool isEgg(String name) => !isFree(name, 'egg') && _egg.hasMatch(name);
  static bool hasGluten(String name) => !isFree(name, 'gluten') && _gluten.hasMatch(withoutGlutenFree(name));
  static bool hasNuts(String name) => !isFree(name, 'nut') && _nuts.hasMatch(name);
  static bool hasPeanuts(String name) => !isFree(name, 'peanut') && _peanuts.hasMatch(name);
  static bool hasSoy(String name) => !isFree(name, 'soya?') && _soy.hasMatch(name);
  static bool hasSesame(String name) => !isFree(name, 'sesame') && _sesame.hasMatch(name);
  static bool isHoney(String name) => _honey.hasMatch(name);
}
