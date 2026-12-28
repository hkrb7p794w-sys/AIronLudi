import 'package:coach_core/coach_core.dart';
import 'package:coach_core/src/l10n/american.dart';
import 'package:test/test.dart';

void main() {
  setUp(() {
    L10n.language = AppLanguage.english;
    Units.system = UnitSystem.imperial;
  });
  tearDown(() {
    L10n.language = AppLanguage.german;
    L10n.american = false;
    Units.system = UnitSystem.metric;
  });

  test('Einheiten nach dem Land des Geräts, eigene Wahl geht vor', () {
    expect(UnitSystem.resolve(country: 'US'), UnitSystem.imperial);
    expect(UnitSystem.resolve(country: 'DE'), UnitSystem.metric);
    expect(UnitSystem.resolve(country: 'GB'), UnitSystem.metric);
    expect(UnitSystem.resolve(country: 'US', stored: 'metric'), UnitSystem.metric);
    expect(UnitSystem.resolve(country: null, stored: 'quatsch'), UnitSystem.metric);
  });

  const cases = {
    '10.2 km': '6.3 mi',
    '5.24 km done': '3.26 mi done',
    '1,234.5 km': '767.1 mi',
    '72 / 100 km': '44.7 / 62.1 mi',
    '16 → 32 km': '9.9 → 19.9 mi',
    '10.2 of 20 km': '6.3 of 12.4 mi',
    '27.4 km/h at 200 W': '17 mph at 200 W',
    'Threshold 5:00 /km': 'Threshold 8:03 /mi',
    '5:10–5:30 /km': '8:19–8:51 /mi',
    '5:10 min/km': '8:19 min/mi',
    'Running threshold pace (m:ss /km)': 'Running threshold pace (m:ss /mi)',
    'Speed (km/h)': 'Speed (mph)',
    '80 kg × 5': '176.4 lb × 5',
    '+2.5 kg': '+5.5 lb',
    '−0.4 kg per week': '−0.9 lb per week',
    '3,720 kg lifted': '8,201 lb lifted',
    '12 °C': '54 °F',
    '-3–5 °C': '27–41 °F',
    '180 hm': '591 ft',
    'and 420 m of climbing': 'and 1,378 ft of climbing',
    '5 × 1 km fast': '5 × 1 km fast',
    '6 × 800 m': '6 × 800 m',
    '7,700 kcal per kg': '3,500 kcal per lb',
    'from km 12.5': 'from mi 7.8',
    'First 5 km 5–10 s/km slower': 'First 3.1 mi 8–16 s/mi slower',
    '3.2 W/kg': '3.2 W/kg',
    '1.6 g/kg': '1.6 g/kg',
    '1:30 /100 m': '1:30 /100 m',
    '250 ml water, 30 g protein, 45 min': '250 ml water, 30 g protein, 45 min',
  };
  test('Texte werden umgerechnet, beim zweiten Mal passiert nichts mehr', () {
    for (final MapEntry(:key, :value) in cases.entries) {
      expect(Units.text(key), value, reason: key);
      expect(Units.text(value), value, reason: value);
    }
  });

  test('metrisch bleibt jeder Text, wie er ist; Exporte sind immer metrisch', () {
    expect(L10n.inGerman(() => Units.text('10,2 km')), '10,2 km');
    expect(L10n.inGerman(() => Units.toKilograms(80)), 80);
    Units.system = UnitSystem.metric;
    for (final text in cases.keys) {
      expect(Units.text(text), text);
    }
  });

  test('deutsche Schreibweise mit Meilen', () {
    L10n.language = AppLanguage.german;
    expect(Units.text('1.234,5 km'), '767,1 mi');
    expect(Units.text('72,5 kg'), '159,8 lb');
  });

  test('Eingaben gehen ohne Verlust hin und zurück', () {
    for (var pounds = 1.0; pounds <= 600; pounds += 0.5) {
      final kilograms = (Units.toKilograms(pounds) * 100).round() / 100;
      expect(Units.weight(kilograms), '${GermanFormat.decimal(pounds)} lb');
    }
    expect(Units.fromPace(Units.toPace(480)).round(), 480);
    expect(Units.fromKilometers(Units.toKilometers(26.2)), closeTo(26.2, 1e-9));
  });

  test('Trinkmengen gehen in fl oz auf 1 ml genau hin und zurück', () {
    for (final (ounces, milliliters) in [(8.0, 237.0), (12.0, 355.0), (16.0, 473.0), (24.0, 710.0)]) {
      expect(Units.toMilliliters(ounces).roundToDouble(), milliliters);
      expect(Units.fromMilliliters(Units.toMilliliters(ounces)), closeTo(ounces, 1e-9));
      expect(Units.fluid(milliliters), '${ounces.round()} fl oz');
    }
    expect(Hydration.glass, 237);
    expect(Hydration.amounts, [237, 355, 473, 710]);
    expect(Units.fluid(2600), '88 fl oz');
    expect(L10n.inGerman(() => Units.fluid(250)), '250 ml');
    Units.system = UnitSystem.metric;
    expect(Units.fluid(250), '250 ml');
    expect(Units.toMilliliters(250), 250);
    expect(Hydration.glass, 250);
    expect(Hydration.amounts, [150, 200, 250, 330, 500, 750, 1000]);
  });

  test('Wert und Einheit getrennt', () {
    expect(Units.pair('10.2', 'km'), (value: '6.3', unit: 'mi'));
    expect(Units.pair('5:00', '/km'), (value: '8:03', unit: '/mi'));
    expect(Units.pair('–', 'km'), (value: '–', unit: 'mi'));
    expect(Units.pair('152', 'bpm'), (value: '152', unit: 'bpm'));
    expect(Units.unit('km/h'), 'mph');
  });

  test('kurze Strecken in runden Fuß', () {
    expect(Units.shortDistance(100), '350 ft');
    expect(Units.shortDistance(20), '70 ft');
    expect(Units.distance(100), '350 ft');
    expect(Units.distance(10200), '6.3 mi');
    expect(Units.elevation(420), '1,378 ft');
    expect(Units.spokenDistance(1609), '1 mile');
    expect(Units.spokenDistance(300, dative: true), '1000 feet');
  });

  test('amerikanisch: Schreibweise und Datum', () {
    L10n.american = true;
    expect(L10n.locale, 'en_US');
    expect(GermanFormat.date(CalendarDay(2026, 12, 25)), 'Dec 25, 2026');
    expect(tr('Kilometer {0}', [3]), isNot(contains('metre')));
    L10n.american = false;
    expect(GermanFormat.date(CalendarDay(2026, 12, 25)), '25 Dec 2026');
  });

  test('Isolate übernimmt die Einheiten', () async {
    expect(await L10n.isolate(() => Units.text('10 km')), '6.2 mi');
  });

  group('USA: Datum, Uhrzeit, Texte', () {
    setUp(() {
      L10n.language = AppLanguage.english;
      L10n.american = true;
      Units.system = UnitSystem.imperial;
    });

    test('Zeitraum, Stunde, Durchschnitt, Volumen', () {
      expect(GermanFormat.range(const CalendarDay(2026, 12, 21), const CalendarDay(2026, 12, 27)), 'Dec 21–27');
      expect(GermanFormat.range(const CalendarDay(2026, 11, 30), const CalendarDay(2026, 12, 6)), 'Nov 30 – Dec 6');
      expect([0, 8, 12, 18, 24].map(GermanFormat.hour), ['12 AM', '8 AM', '12 PM', '6 PM', '12 AM']);
      expect(GermanFormat.average('190 W'), 'Avg 190 W');
      expect(Units.volume(3720), '8,201 lb');
    });

    test('Halbmarathon und Marathon in Meilen, Höhenmeter in Fuß', () {
      expect(TrophyMetric.runLongest.detail(21), contains('13.1 mi'));
      expect(TrophyMetric.runLongest.detail(42), contains('26.2 mi'));
    });

    test('Feste Uhrzeiten und „analyses“ als Verb', () {
      expect(tr('Morgens um 8 Uhr Morgenbericht'), 'Morning report at 8 AM');
      expect(tr('Koffein nach 14 Uhr'), 'Caffeine after 2 PM');
      expect(AmericanEnglish.text('In an emergency, call 112 or your local emergency number.'), contains('call 911'));
      expect(Diet.omnivore.label, 'Everything');
      expect(
        AmericanEnglish.text('The AI only analyses data. Good for longer analyses.'),
        'The AI only analyzes data. Good for longer analyses.',
      );
    });
  });

  test('Deutsch: Zeitraum, Stunde, Durchschnitt, Volumen', () {
    L10n.language = AppLanguage.german;
    Units.system = UnitSystem.metric;
    expect(GermanFormat.range(const CalendarDay(2026, 11, 23), const CalendarDay(2026, 11, 29)), '23.–29.11.');
    expect(GermanFormat.range(const CalendarDay(2026, 11, 30), const CalendarDay(2026, 12, 6)), '30.11.–6.12.');
    expect(GermanFormat.hour(8), '8 Uhr');
    expect(GermanFormat.average('190 W'), 'Ø 190 W');
    expect(Units.volume(3720), '3,7 t');
  });
}
