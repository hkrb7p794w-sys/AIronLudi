import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

/// Texte in `tr('…')` und `tr("…")`, auch über mehrere Zeilen zusammengesetzt.
final _call = RegExp(r"\btr\(\s*((?:'(?:[^'\\]|\\.)*'\s*)+)");
final _part = RegExp(r"'((?:[^'\\]|\\.)*)'");

Iterable<(String, String)> _texts() sync* {
  final root = Directory('lib').existsSync() && Directory('../../lib').existsSync() ? '../..' : '.';
  for (final folder in ['$root/lib', '$root/packages/coach_core/lib']) {
    for (final file in Directory(folder).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart') || file.path.contains('l10n')) continue;
      final source = file.readAsStringSync().replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
      for (final match in _call.allMatches(source)) {
        final text = _part.allMatches(match[1]!).map((part) => part[1]).join();
        yield (file.path, text.replaceAll(r"\'", "'").replaceAll(r'\n', '\n').replaceAll(r'\$', r'$'));
      }
    }
  }
}

Set<String> _placeholders(String text) => {for (final match in RegExp(r'\{\d+\}').allMatches(text)) match[0]!};

void main() {
  tearDown(() => L10n.language = AppLanguage.german);

  test('Deutsch ist der Schlüssel und bleibt unverändert', () {
    expect(tr('Darstellung'), 'Darstellung');
    expect(tr('Das {0} von {1}', [1, 'x']), 'Das 1 von x');
    expect(GermanFormat.number(52.5), '52,5');
    expect(GermanFormat.grouped(2400), '2.400');
    expect(GermanFormat.date(const CalendarDay(2026, 12, 5)), '05.12.2026');
    expect(Weekday.monday.long, 'Montag');
  });

  test('Englisch: Texte, Zahlen und Datum; ohne Übersetzung der deutsche Text', () {
    L10n.language = AppLanguage.english;
    expect(tr('Darstellung'), 'Appearance');
    expect(tr('Gibt es nicht: {0}', [3]), 'Gibt es nicht: 3');
    expect(GermanFormat.decimal(4.5), '4.5');
    expect(GermanFormat.number(13.75), '13.75');
    expect(GermanFormat.grouped(-1250), '-1,250');
    expect(GermanFormat.date(const CalendarDay(2026, 12, 5)), '5 Dec 2026');
    expect(Weekday.monday.short, 'Mon');
    expect(AppDesign.endurance.title, 'Endurance');
  });

  test('Hauptwörter mitten im Satz: Englisch klein, Deutsch und Abkürzungen unverändert', () {
    expect(inSentence('Ballaststoffe'), 'Ballaststoffe');
    L10n.language = AppLanguage.english;
    expect(tr('Mehr {0}', [inSentence(tr('Ballaststoffe'))]), 'More fibre');
    expect(inSentence('HRV'), 'HRV');
  });

  test('Eingesetztes wird nicht noch einmal ersetzt', () {
    expect(tr('{0} und {1}', ['{1}', 'b']), '{1} und b');
  });

  test('Sprache: eigene Wahl, sonst Gerät; ohne vollständige Übersetzung immer Deutsch', () {
    AppLanguage resolve(String device, {String? stored, bool enabled = true}) =>
        AppLanguage.resolve(stored: stored, device: device, enabled: enabled);
    expect(resolve('de'), AppLanguage.german);
    expect(resolve('fr'), AppLanguage.english);
    expect(resolve('fr', stored: 'de'), AppLanguage.german);
    expect(resolve('de', stored: 'en'), AppLanguage.english);
    expect(resolve('de', stored: 'xx'), AppLanguage.german);
    expect(resolve('en', stored: 'en', enabled: false), AppLanguage.german);
  });

  test('Jeder Text in tr(…) hat eine englische Fassung mit denselben Platzhaltern', () {
    final texts = _texts().toList();
    expect(texts, isNotEmpty);
    expect([
      for (final (path, text) in texts)
        if (!englishCatalog.containsKey(text)) '$path: $text',
    ], isEmpty);
    expect([
      for (final MapEntry(:key, :value) in englishCatalog.entries)
        if (value.trim().isEmpty || !_same(_placeholders(key), _placeholders(value))) key,
    ], isEmpty);
  });

  test('Tabellen, die erst bei der Anzeige übersetzt werden, sind vollständig', () {
    expect([
      for (final text in [
        ...RecoveryEvaluator.hrvStatusGerman.values,
        ...SeasonPlan.weekdayNames,
        ...TargetsSource.values.map((source) => source.rawValue).where((text) => text != 'Garmin'),
      ])
        if (!englishCatalog.containsKey(text)) text,
    ], isEmpty);
  });

  test('Ernährungslücken bleiben für die KI deutsch und erscheinen in der Sprache der App', () {
    const gap = 'Ballaststoffe: im Schnitt 24 von 30 g (79 %)';
    expect(RecipePlanner.gapText(gap), gap);
    L10n.language = AppLanguage.english;
    expect(RecipePlanner.gapText(gap), 'Fibre: on average 24 of 30 g (79%)');
    expect(RecipePlanner.gapText('unbekannt'), 'unbekannt');
  });

  test('Laufplan: die Qualitätseinheit jeder Woche, Stufe und Phase ist englisch', () {
    Iterable<String> all() => [
      for (final level in ExperienceLevel.values)
        for (final phase in RunPhase.values)
          for (var week = 0; week < 4; week++) RunPlanner.quality(level, week: week, phase: phase),
    ];
    final german = all().toList();
    L10n.language = AppLanguage.english;
    expect(all(), [for (final text in german) englishCatalog[text]]);
  });

  test('Begleiter, Dateiendungen und Einkaufshinweis: Englisch ohne deutsche Reste', () {
    expect(CompanionKind.daisy.label, endsWith(' (animiert)'));
    expect(WorkoutFile.endings, '.zwo, .erg, .mrc oder .fit');
    L10n.language = AppLanguage.english;
    expect(CompanionKind.daisy.label, endsWith(' (animated)'));
    expect(WorkoutFile.endings, '.zwo, .erg, .mrc or .fit');
  });

  test('Kein deutscher Text steht in zwei Dateien der Übersetzung', () {
    expect(englishParts.fold(0, (sum, part) => sum + part.length), englishCatalog.length);
  });
}

bool _same(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);
