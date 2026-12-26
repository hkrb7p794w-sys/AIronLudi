// Fremde Marken und Skalen in Texten: Die Store-Ausgabe zeigt eigene Begriffe (`AppTerms`). Dieser Test sucht in allen
// Texten im Code nach solchen Namen; erlaubt sind sie nur in `AppTerms.pick(privat, store)` oder in den unten
// begründeten Dateien.
import 'dart:io';

import 'package:coach_core/coach_core.dart' show englishCatalog;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

final _names = RegExp(
  r'Body.Battery|\bTSS\b|Zwift(?! (Click|Ride|Play)\b)|Iron[mM]an|IRONMAN|70\.3|WHOOP-Strain|wie (bei )?WHOOP|'
  r'Training Readiness|Normalized Power|Strava|TrainingPeaks|TrainerRoad|0 bis 21|0–21|HYROX|Hyrox|CrossFit|(?:A?IronLudi|AIronQuads)|Tour de France|Mallorca 312|Daisy|Almere|0–21',
);

/// Dateien mit solchen Namen, die im Store nicht zu sehen sind oder sie brauchen.
const _allowed = {
  // Die Begriffe selbst.
  'packages/coach_core/lib/src/app/app_terms.dart',
  // Namen in Enums sind `const`; `AppTerms.text` ersetzt sie beim Lesen (coach_core/test/app_terms_test.dart).
  'packages/coach_core/lib/src/app/app_route.dart',
  'packages/coach_core/lib/src/health/health_dashboard.dart',
  'packages/coach_core/lib/src/health/morning_report.dart',
  'packages/coach_core/lib/src/widgets/widget_snapshot.dart',
  'packages/coach_core/lib/src/report/data_export.dart',
  // Saisonplan: nur private App (`AppEdition.hasSeasonPlan`).
  'lib/features/ai/coach_import_screen.dart',
  'lib/features/plan/plan_screen.dart',
  'lib/features/settings/season_plan_settings.dart',
  'lib/features/settings/settings_index.dart',
  'lib/features/training/benchmark_tests.dart',
  'lib/features/training/discipline_screens.dart',
  'lib/services/endurance/season_transfer_service.dart',
  'packages/coach_core/lib/src/coach/season_plan.dart',
  'packages/coach_core/lib/src/plan/season_schedule.dart',
  'packages/coach_core/lib/src/plan/today_plan.dart',
  'packages/coach_core/lib/src/plan/unit_guide.dart',
  'packages/coach_core/lib/src/report/season_plan_exchange.dart',
  'packages/coach_core/lib/src/plan/disciplines.dart',
  'packages/coach_core/lib/src/plan/season_adjustments.dart',
  'packages/coach_core/lib/src/plan/season_transfer.dart',
  'packages/coach_core/lib/src/plan/swim_budget.dart',
  // Rennkatalog: nur private App (`AppEdition.hasRaceCatalog`).
  'lib/features/indoor/indoor_race_catalog_screen.dart',
  'lib/features/indoor/indoor_routes_screen.dart',
  'packages/coach_core/lib/src/trainer/cycling_courses.dart',
  'packages/coach_core/lib/src/trainer/race_courses.dart',
  // Testpersonen für die Auswertung der Regeln, nicht in der App.
  'packages/coach_core/lib/src/report/persona_report.dart',
  // Erkennt eigene Eingaben („70.3 Kraichgau“), zeigt den Namen aber nicht.
  'packages/coach_core/lib/src/endurance/endurance_goals.dart',
  'packages/coach_core/lib/src/profile/race_entry.dart',
};

/// Einzelne Texte in Dateien, die sonst auch im Store zu sehen sind.
const _allowedTexts = {
  // Nur mit Saisonplan.
  "'Almere · ca. ",
  "'Zeitrahmen Schwimmen, Übertragung an Uhr und Zwift, KI-Anpassungen'",
  // Nur mit `AppEdition.hasGarminAccess`.
  'mehr Werte (Training Readiness, ',
  // Nur mit `AppEdition.canRestartLockedController`.
  'in der Zwift-App freigeschaltet',
  "'Zwift-App freigeschaltet, kannst du",
  "'Ohne Zwift-App betreiben'",
  // Protokoll und Bezeichner, keine Texte der Oberfläche.
  'debugPrint(',
  'DaisyPoint(',
};

/// Texte einer Datei ohne Kommentare und ohne alles in `AppTerms.pick(…)`, Zeilen bleiben gleich.
String _withoutTerms(String source) {
  var text = source.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
  text = _withoutCalls(text, 'AppTerms.pick(');
  // `tr` setzt den Namen der Ausgabe selbst ein; fremde Marken darin bleiben ein Fehler.
  final own = RegExp('A?IronLudi|AIronQuads');
  return _withoutCalls(text, 'tr(', replace: (call) => call.replaceAll(own, ''));
}

String _withoutCalls(String source, String call, {String Function(String call)? replace}) {
  var text = source;
  for (var start = text.indexOf(call); start >= 0; start = text.indexOf(call, start + 1)) {
    var depth = 0;
    var end = start + call.length - 1;
    do {
      if (text[end] == '(') depth++;
      if (text[end] == ')') depth--;
      end++;
    } while (depth > 0 && end < text.length);
    final found = text.substring(start, end);
    text = text.replaceRange(start, end, replace?.call(found) ?? '\n' * '\n'.allMatches(found).length);
  }
  return text;
}

void main() {
  test('fremde Namen in Texten nur über AppTerms', () {
    final found = <String>[];
    final used = <String>{};
    for (final dir in ['lib', 'packages/coach_core/lib']) {
      final files = Directory(dir).listSync(recursive: true).whereType<File>();
      for (final file in files.where((file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'))) {
        final path = p.posix.joinAll(p.split(p.normalize(file.path)));
        // Der Katalog wiederholt die Texte von oben als Schlüssel; der nächste Test prüft ihn.
        if (path.startsWith('packages/coach_core/lib/src/l10n/')) continue;
        for (final (index, line) in _withoutTerms(file.readAsStringSync()).split('\n').indexed) {
          final literal = RegExp("(['\"]).*?(?:${_names.pattern}).*\\1").hasMatch(line);
          if (!literal || line.startsWith('import ') || line.startsWith('part ')) continue;
          if (_allowedTexts.any(line.contains)) continue;
          _allowed.contains(path) ? used.add(path) : found.add('$path:${index + 1}: ${line.trim()}');
        }
      }
    }
    expect(found, isEmpty, reason: 'Im Store darf der Name nicht stehen: AppTerms.pick(privat, store) nutzen.');
    expect(_allowed.difference(used).difference({'packages/coach_core/lib/src/app/app_terms.dart'}), isEmpty);
  });

  test('englische Fassung nennt keinen fremden Namen, der im Deutschen fehlt', () {
    final found = [
      for (final MapEntry(:key, :value) in englishCatalog.entries)
        if (_names.hasMatch(value) && !_names.hasMatch(key)) '$key → $value',
    ];
    expect(found, isEmpty);
  });

  test('erkennt Namen außerhalb und übergeht sie in AppTerms.pick', () {
    expect(_withoutTerms("a(AppTerms.pick('Zwift (x)', 'y'), 'z')"), "a(, 'z')");
    expect(_names.hasMatch('Für Zwift exportieren'), isTrue);
    expect(_names.hasMatch('Zwift Click'), isFalse);
  });
}
