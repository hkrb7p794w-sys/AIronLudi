import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _name = r'(?:e|ex|err|error|exception|failure|cause|openError|lastError)';

final _patterns = [
  RegExp('\\\$$_name(?!\\w)'),
  RegExp('\\\$\\{\\s*$_name\\s*(?:\\}|\\?\\?|\\.toString\\(\\)|\\.osError|\\.details)'),
  RegExp('\\\$\\{[\\w?!.]*\\.(?:error|exception|failure|openError|lastError)[!?]?\\s*(?:\\}|\\?\\?|\\.toString\\(\\))'),
  RegExp('\\.(?:error|exception|failure|openError|lastError)[!?]?\\.toString\\(\\)'),
  RegExp('(?<![\\w.])$_name[!?]?\\.toString\\(\\)'),
  RegExp('[\\[,]\\s*$_name!?\\s*(?=[\\],])'),
  RegExp(':\\s*$_name!?\\s*\\]'),
];

const _allowed = <String, Map<String, String>>{
  'lib/ui/error_text.dart': {
    r"HealthNotEntitled() => '$error'": 'Beide Klassen liefern in toString() einen für Menschen geschriebenen Satz.',
    '(final a, final b, final c, final d, final e': 'Felder eines Records, kein Fehler.',
  },
  'lib/services/gym/gym_book_reader.dart': {
    r"GymBookOpenError('$error')": 'Nur Detail der Ausnahme, die Meldung enthält es nicht.',
    r"error.message : '$error')": 'Nur Detail der Ausnahme, die Meldung enthält es nicht.',
  },
  'lib/services/health/health_source.dart': {
    r"message: '$error'": 'Nur um das fehlende HealthKit-Entitlement zu erkennen, nie angezeigt.',
  },
  'lib/services/health/health_writer.dart': {
    r"message: '$error'": 'Entitlement-Erkennung; die Diagnose zeigt dafür einen eigenen Satz.',
  },
  'lib/data/storage.dart': {
    r"openError: '$error'": 'Wird nirgends angezeigt, nur als Merkmal für den vorläufigen Speicher.',
  },
};

List<String> rawErrorTexts(String path, String source) {
  final allowed = _allowed[path]?.keys ?? const Iterable<String>.empty();
  final lines = source.split('\n');
  final code = [for (final line in lines) line.trimLeft().startsWith('//') ? '' : line].join('\n');
  final found = <int>{
    for (final pattern in _patterns)
      for (final match in pattern.allMatches(code)) _lineOf(code, match),
  };
  return [
    for (final index in found.toList()..sort())
      if (!lines[index].contains('debugPrint(') && !allowed.any(lines[index].contains))
        '$path:${index + 1}: ${lines[index].trim()}',
  ];
}

int _lineOf(String code, Match match) {
  final start = match.start + match[0]!.indexOf(RegExp(r'\w'));
  return '\n'.allMatches(code.substring(0, start)).length;
}

void main() {
  test('die Suche erkennt die üblichen Formen von Rohtext', () {
    for (final line in [
      r"Text('$error')",
      r"Text('$e')",
      r"Text('${error}')",
      r"Text('$exception')",
      r"Text('Fehler: ${error.toString()}')",
      'Text(error.toString())',
      "tr('Fehler: {0}', [error])",
      "tr('Fehler: {0}', [name, failure])",
      "tr('Fehler: {0}', [failure])",
      "tr('Fehler: {0}', [error is AIClientError ? error.message : error])",
      r"Text('${snapshot.error}')",
      r"lastResult = '$error';",
      "tr('Fehler: {0}', [\n  error,\n])",
      "tr('Fehler: {0}', [\n  name,\n  failure,\n])",
      'Text(snapshot.error.toString())',
      r"Text('Fehler: ${snapshot.error.toString()}')",
    ]) {
      expect(rawErrorTexts('lib/x.dart', line), isNotEmpty, reason: line);
    }
    for (final line in [
      r"debugPrint('Karte: $error');",
      "tr('Garmin: {0}', [userErrorText(error, fallback)])",
      "tr('Garmin: {0}', [error.message])",
      'errorLog.record(error, stack, context: name);',
      r"Text('${error.status}')",
      "// tr('Fehler: {0}', [error])",
      "tr('Fehler: {0}', [\n  userErrorText(error, fallback),\n])",
    ]) {
      expect(rawErrorTexts('lib/x.dart', line), isEmpty, reason: line);
    }
  });

  test('lib zeigt keine rohen Fehler an', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart') && !file.path.endsWith('.g.dart'));
    expect(files, isNotEmpty);
    expect([
      for (final file in files) ...rawErrorTexts(p.posix.joinAll(p.split(file.path)), file.readAsStringSync()),
    ], isEmpty);
  });

  test('jede Ausnahme wird noch gebraucht', () {
    for (final MapEntry(key: path, value: entries) in _allowed.entries) {
      final source = File(path).readAsStringSync();
      for (final MapEntry(key: snippet, value: reason) in entries.entries) {
        expect(source, contains(snippet), reason: '$path: $reason');
      }
    }
  });
}
