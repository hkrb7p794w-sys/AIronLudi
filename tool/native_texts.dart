// Erzeugt aus dem Katalog in `coach_core` die englischen (und für iOS auch die deutschen) Texte der nativen Teile:
// `dart run tool/native_texts.dart`. `test/native_texts_test.dart` prüft, ob die Dateien aktuell sind.
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart' show englishCatalog;

const kotlinFolder = 'android/app/src/main/kotlin/io/github/hkrb7p794w/aironludi';
const resourceFolder = 'android/app/src/main/res';

void main() {
  for (final MapEntry(key: path, value: content) in nativeTextFiles().entries) {
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
    stdout.writeln(path);
  }
  final missing = missingNativeTexts();
  for (final text in missing) {
    stderr.writeln('Ohne englische Fassung: $text');
  }
  if (missing.isNotEmpty) exitCode = 1;
}

/// Ein Text im nativen Code: [template] mit `{0}` statt der eingesetzten Ausdrücke [values].
typedef NativeLiteral = ({String template, List<String> values, bool isCall, bool isDeclared});

/// Angaben, die iOS beim Bau liest und selbst übersetzt (Namen von Widgets, Einstellungen, Siri).
final _declared = RegExp(
  r'LocalizedStringResource|@Parameter\(|TypeDisplayRepresentation =|[dD]isplayName\(|\.description\(|'
  r'IntentDescription\(|DisplayRepresentation\(|IntentDialog\(|Summary\(|shortTitle:|phrases|applicationName',
);

/// Alle Texte in [source], auch solche in eingesetzten Ausdrücken; Kommentare zählen nicht.
List<NativeLiteral> nativeLiterals(String source, {required bool swift}) {
  final found = <NativeLiteral>[];
  var index = 0;
  while (index < source.length) {
    if (source.startsWith('//', index)) {
      final end = source.indexOf('\n', index);
      index = end < 0 ? source.length : end;
    } else if (source.startsWith('/*', index)) {
      index = source.indexOf('*/', index) + 2;
    } else if (!swift && source[index] == "'") {
      index++;
      while (source[index] != "'") {
        index += source[index] == r'\' ? 2 : 1;
      }
      index++;
    } else if (source[index] == '"') {
      final (end, template, values) = _literal(source, index, swift);
      for (final value in values) {
        found.addAll(nativeLiterals(value, swift: swift));
      }
      found.add((
        template: template,
        values: values,
        isCall: RegExp(r'(?<!\w)tr\(\s*$').hasMatch(source.substring(index < 40 ? 0 : index - 40, index)),
        isDeclared: swift && _isDeclared(source, index),
      ));
      index = end;
    } else {
      index++;
    }
  }
  return found;
}

(int, String, List<String>) _literal(String source, int start, bool swift) {
  final text = StringBuffer();
  final values = <String>[];
  var index = start + 1;
  while (source[index] != '"') {
    if (source.startsWith(swift ? r'\(' : r'${', index)) {
      final (open, close) = swift ? ('(', ')') : ('{', '}');
      var end = index + 2;
      for (var depth = 1; depth > 0;) {
        if (source[end] == '"') {
          end = _literal(source, end, swift).$1;
          continue;
        }
        if (source[end] == open) depth++;
        if (source[end] == close) depth--;
        end++;
      }
      text.write('{${values.length}}');
      values.add(source.substring(index + 2, end - 1));
      index = end;
    } else if (!swift && RegExp(r'\$[A-Za-z_]').matchAsPrefix(source, index) != null) {
      final name = RegExp(r'\w+').matchAsPrefix(source, index + 1)![0]!;
      text.write('{${values.length}}');
      values.add(name);
      index += name.length + 1;
    } else if (source[index] == r'\') {
      text.write(source[index + 1] == 'n' ? '\n' : source[index + 1]);
      index += 2;
    } else {
      text.write(source[index++]);
    }
  }
  return (index + 1, text.toString(), values);
}

bool _isDeclared(String source, int index) {
  if (RegExp(r'ystemImage(Name)?:\s*$').hasMatch(source.substring(index < 40 ? 0 : index - 40, index))) return false;
  final lineStart = index == 0 ? 0 : source.lastIndexOf('\n', index - 1) + 1;
  final lineEnd = source.indexOf('\n', index);
  if (_declared.hasMatch(source.substring(lineStart, lineEnd < 0 ? source.length : lineEnd))) return true;
  if (lineStart > 1) {
    final before = source.substring(source.lastIndexOf('\n', lineStart - 2) + 1, lineStart - 1);
    if (before.trimRight().endsWith('(') && _declared.hasMatch(before)) return true;
  }
  bool within(String start, String end) {
    final from = source.lastIndexOf(start, index);
    return from >= 0 && source.indexOf(end, from) > index;
  }

  return within('caseDisplayRepresentations', '\n  ]') || within(': AppShortcutsProvider', '\n}');
}

List<String> _swiftFiles(String folder) => [
  for (final directory in [folder, 'ios/Shared'])
    for (final file in Directory(directory).listSync().whereType<File>())
      if (file.path.endsWith('.swift')) file.path,
]..sort();

List<NativeLiteral> _swift(String folder) => [
  for (final path in _swiftFiles(folder)) ...nativeLiterals(File(path).readAsStringSync(), swift: true),
];

List<NativeLiteral> _kotlin() => [
  for (final file in Directory(kotlinFolder).listSync().whereType<File>())
    ...nativeLiterals(File(file.path).readAsStringSync(), swift: false),
];

bool _hasWords(String template) =>
    template.replaceAll(RegExp(r'\{\d+\}'), '').contains(RegExp('[A-Za-zÄÖÜäöüß]{2}')) &&
    !RegExp(r'^[a-z][\w-]*(\.[\w-]+)+(\{\d+\})?$').hasMatch(template);

bool _isPhrase(NativeLiteral literal) => literal.values.contains('.applicationName');

/// Schlüssel, unter dem iOS den Text sucht: Parameter heißen `${meal}`, der Name der App `${applicationName}`.
String _key(String template, List<String> values) => template.replaceAllMapped(
  RegExp(r'\{(\d+)\}'),
  (match) => '\${${values[int.parse(match[1]!)].replaceFirst(RegExp(r'^\\?\.\$?'), '')}}',
);

/// Texte ohne englische Fassung im Katalog.
Set<String> missingNativeTexts() => {
  for (final literal in [..._swift('ios/CoachWidgets'), ..._swift('ios/Runner'), ..._kotlin()])
    if (literal.isCall || (literal.isDeclared && _hasWords(literal.template)))
      if (!englishCatalog.containsKey(literal.template)) literal.template,
  for (final text in [..._usageTexts().values, ..._androidStrings().values])
    if (!englishCatalog.containsKey(text)) text,
};

/// Deutsche Texte, die weder in `tr("…")` stehen noch von iOS übersetzt werden.
Set<String> untranslatedNativeTexts() => {
  for (final literal in [..._swift('ios/CoachWidgets'), ..._swift('ios/Runner'), ..._kotlin()])
    if (!literal.isCall && !literal.isDeclared)
      if (literal.template.contains(RegExp('[äöüÄÖÜß]')) ||
          (englishCatalog[literal.template] ?? literal.template) != literal.template)
        literal.template,
};

/// Begründungen der Systemabfragen in der `Info.plist`.
Map<String, String> _usageTexts() => {
  for (final match in RegExp(
    r'<key>(\w+UsageDescription)</key>\s*<string>([^<]*)</string>',
  ).allMatches(File('ios/Runner/Info.plist').readAsStringSync()))
    match[1]!: match[2]!,
};

Map<String, String> _androidStrings() => {
  for (final match in RegExp(
    '<string name="([^"]+)">([^<]*)</string>',
  ).allMatches(File('$resourceFolder/values/widget_strings.xml').readAsStringSync()))
    match[1]!: match[2]!,
};

/// Pfad und Inhalt aller erzeugten Dateien.
Map<String, String> nativeTextFiles() {
  const note = 'Erzeugt mit `dart run tool/native_texts.dart`, nicht von Hand ändern.';
  String english(String german) => englishCatalog[german] ?? german;
  String quoted(String text) => jsonEncode(text);
  String strings(Map<String, String> entries) => [
    '/* $note */',
    for (final key in entries.keys.toList()..sort()) '${quoted(key)} = ${quoted(entries[key]!)};',
    '',
  ].join('\n');

  final files = <String, String>{};
  for (final folder in ['ios/CoachWidgets', 'ios/Runner']) {
    final literals = _swift(folder);
    final declared = literals.where((literal) => literal.isDeclared && _hasWords(literal.template)).toList();
    for (final (language, translate) in [('de', (String text) => text), ('en', english)]) {
      Map<String, String> table(Iterable<NativeLiteral> literals) => {
        for (final (:template, :values, isCall: _, isDeclared: _) in literals)
          _key(template, values): _key(translate(template), values),
      };
      final target = '$folder/$language.lproj';
      files['$target/Localizable.strings'] = strings({
        ...table(declared.where((literal) => !_isPhrase(literal))),
        if (language == 'en')
          for (final literal in literals.where((literal) => literal.isCall))
            literal.template: translate(literal.template),
      });
      if (folder == 'ios/Runner') {
        files['$target/AppShortcuts.strings'] = strings(table(declared.where(_isPhrase)));
        files['$target/InfoPlist.strings'] = strings({
          for (final MapEntry(:key, :value) in _usageTexts().entries) key: translate(value),
        });
      }
    }
  }

  final calls = {
    for (final literal in _kotlin())
      if (literal.isCall) literal.template,
  }.toList()..sort();
  files['$resourceFolder/raw/native_en.json'] =
      '${const JsonEncoder.withIndent('  ').convert({for (final text in calls) text: english(text)})}\n';
  String xml(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll("'", r"\'");
  files['$resourceFolder/values-en/widget_strings.xml'] = [
    '<?xml version="1.0" encoding="utf-8"?>',
    '<!-- $note -->',
    '<resources>',
    for (final MapEntry(:key, :value) in _androidStrings().entries)
      '    <string name="$key">${xml(english(value))}</string>',
    '</resources>',
    '',
  ].join('\n');
  return files;
}
