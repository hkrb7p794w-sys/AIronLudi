// Macht aus dieser Arbeitskopie die Store-Ausgabe: Name, Kennung, Symbol und eigene Begriffe in allen nativen Teilen.
// `dart run tool/store_build.dart`, danach `flutter build … --dart-define-from-file=store/store.json`.
//
// Name und Kennung stehen nur in `store/store.json`. Die Änderungen gehören nicht ins Repo; gedacht ist das Werkzeug für
// den Store-Lauf in GitHub Actions. Zurück geht es mit `git restore .`
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart' show englishCatalog;
import 'package:path/path.dart' as p;

const storeFile = 'store/store.json';
const overlayFolder = 'store/overlay';
const storeTestKey = 'STORE_TEST';

void main(List<String> arguments) {
  if (arguments.contains('--upload-check')) {
    final missing = missingForUpload(jsonDecode(File(storeFile).readAsStringSync()) as Map<String, dynamic>);
    if (missing.isNotEmpty) {
      stderr.writeln('Hochladen gesperrt. In $storeFile fehlt oder ist ungültig: ${missing.join(', ')}');
      exitCode = 1;
    }
    return;
  }
  if (arguments.contains('--without-sso')) {
    final file = File(storeFile);
    final values = withoutSso(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
    file.writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(values)}\n');
    return;
  }
  final StoreBrand brand;
  try {
    brand = StoreBrand.fromJson(jsonDecode(File(storeFile).readAsStringSync()) as Map<String, dynamic>);
  } on FormatException catch (error) {
    stderr.writeln('$storeFile: ${error.message}');
    exitCode = 1;
    return;
  }
  if (arguments.contains('--id')) {
    stdout.writeln(brand.id);
    return;
  }
  final dirty = unsavedFiles(
    Process.runSync('git', ['status', '--porcelain', '--untracked-files=no']).stdout as String,
  );
  if (dirty.isNotEmpty) {
    stderr.writeln('Nicht gespeicherte Änderungen: ${dirty.join(', ')}');
    if (Platform.environment['GITHUB_ACTIONS'] != 'true') {
      stderr.writeln('Erst committen, damit sich alles zurücknehmen lässt.');
      exitCode = 1;
      return;
    }
  }
  final changed = storeFiles(brand);
  changed.forEach((path, content) => File(path).writeAsStringSync(content));
  final left = [for (final MapEntry(:key, :value) in changed.entries) ...leftovers(key, value)];
  for (final file in Directory(overlayFolder).listSync(recursive: true).whereType<File>()) {
    file.copySync(p.relative(file.path, from: overlayFolder));
  }
  stdout.writeln('${brand.name} (${brand.id}): ${changed.length} Dateien angepasst');
  if (left.isNotEmpty) {
    stderr.writeln('Noch mit altem Namen:\n${left.join('\n')}');
    exitCode = 1;
  }
}

/// Geänderte Dateien aus `git status --porcelain`, ohne `store/store.json`.
List<String> unsavedFiles(String status) => [
  for (final line in const LineSplitter().convert(status))
    if (line.length > 3 && line.substring(3) != storeFile) line.substring(3),
];

/// Angaben, ohne die nichts hochgeladen wird: der Name, der Server und die Adressen, die beide Stores auf dem Kaufbildschirm
/// verlangen. Ohne Adresse blendet die App den Link still aus.
List<String> missingForUpload(Map<String, dynamic> json) => [
  if ((json['APP_NAME'] as String? ?? '').trim().isEmpty) 'APP_NAME',
  for (final key in ['TERMS_URL', 'PRIVACY_URL', 'SSO_SERVER'])
    if (Uri.tryParse((json[key] as String? ?? '').trim()) case final uri
        when uri?.scheme != 'https' || uri!.host.isEmpty)
      key,
  if (json.containsKey(storeTestKey)) storeTestKey,
];

Map<String, dynamic> withoutSso(Map<String, dynamic> json) => {
  for (final MapEntry(:key, :value) in json.entries)
    key: key == 'SSO_APPLE' || key.startsWith('SSO_GOOGLE_') ? '' : value,
};

/// Name und Kennungen aus `store/store.json`.
final class StoreBrand {
  const StoreBrand({required this.name, required this.id, this.appleSignIn = false, this.googleIosClientId = ''});

  factory StoreBrand.fromJson(Map<String, dynamic> json) {
    String text(String key) => (json[key] as String? ?? '').trim();
    if (text('EDITION') != 'store') throw const FormatException('EDITION muss „store“ sein.');
    if (json.containsKey(storeTestKey)) {
      throw const FormatException('$storeTestKey ist hier nie erlaubt, nur der Testlauf für SideStore setzt es.');
    }
    final name = text('APP_NAME');
    if (name.isEmpty) throw const FormatException('APP_NAME fehlt – hier den Namen der App eintragen.');
    // Beide Stores erlauben 30 Zeichen; ohne Sonderzeichen passt der Name unverändert in Swift, Kotlin und XML.
    if (!RegExp(r'^[\p{L}\p{N}][\p{L}\p{N} -]{1,29}$', unicode: true).hasMatch(name)) {
      throw const FormatException('APP_NAME: 2 bis 30 Buchstaben, Ziffern, Leerzeichen oder Bindestriche.');
    }
    final id = text('APP_ID').isEmpty ? defaultId(name) : text('APP_ID');
    if (!RegExp(r'^[a-z][a-z0-9]*(\.[a-z][a-z0-9]*)+$').hasMatch(id)) {
      throw const FormatException('APP_ID: Kleinbuchstaben und Ziffern, mit Punkten getrennt (app.beispiel.coach).');
    }
    return StoreBrand(
      name: name,
      id: id,
      appleSignIn: text('SSO_APPLE') == 'true',
      googleIosClientId: text('SSO_GOOGLE_IOS_CLIENT_ID'),
    );
  }

  final String name;

  /// Bundle-ID und Application-ID. Nach der ersten Veröffentlichung lässt sie sich nicht mehr ändern.
  final String id;
  final bool appleSignIn;
  final String googleIosClientId;

  static String defaultId(String name) {
    const letters = {'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ß': 'ss'};
    var slug = name.toLowerCase();
    letters.forEach((from, to) => slug = slug.replaceAll(from, to));
    slug = slug.replaceAll(RegExp('[^a-z0-9]'), '');
    return 'app.${slug.startsWith(RegExp('[a-z]')) ? slug : 'app$slug'}.coach';
  }
}

const _oldIds = ['io.github.hkrb7p794w.coach', 'io.github.hkrb7p794w.gym'];

/// Texte, die im Store anders heißen (wie `AppTerms`), deutsch → deutsch; die englische Fassung kommt aus dem Katalog.
const _terms = {'Body Battery': 'Energiereserve', 'AIronQuads': 'Indoor Ride', '0–21': '0–100'};

const _widgetTexts = {
  'Body Battery, Schlaf, HRV, Erholung, Ruhepuls oder Stress der letzten Nacht.':
      'Ruhepuls, Schlaf, HRV oder Erholung der letzten Nacht.',
  'Body Battery, Schlaf, HRV und mehr aus dem Morgenbericht': 'Ruhepuls, Schlaf, HRV und mehr aus dem Morgenbericht',
  'Erholung, Belastung und Body Battery – mittelgroß mit zwei frei wählbaren Zusatzwerten.':
      'Erholung, Belastung und Schlaf – mittelgroß mit zwei frei wählbaren Zusatzwerten.',
  'Schlaf, Erholung, Belastung oder andere Werte – jeder Ring öffnet seine Seite.':
      'Schlaf, Erholung, Belastung oder andere Werte – jeder Wert öffnet seine Seite.',
  'Die drei Ringe von „Heute“ mit Body Battery': 'Schlaf, Erholung und Belastung oder drei andere Werte',
  'Schlaf der letzten Nacht und Body Battery': 'Schlaf der letzten Nacht und Schritte',
  'Erholung von heute und Body Battery': 'Erholung von heute und Schritte',
  'Belastung von heute (0–21) und Body Battery': 'Belastung von heute (0–21) und Schritte',
  'Drei Ringe': 'Drei Werte',
  'Ring außen': 'Wert links',
  'Ring innen': 'Wert rechts',
  'Ring 1': 'Wert 1',
  'Ring 2': 'Wert 2',
  'Ring 3': 'Wert 3',
};

String _german(String text, StoreBrand brand) {
  var result = text;
  _widgetTexts.forEach((from, to) => result = result.replaceAll(from, to));
  _terms.forEach((from, to) => result = result.replaceAll(from, to));
  // Nicht in Bezeichnern wie `AIronLudiShortcuts`.
  return result
      .replaceAll(RegExp(r'(?<![\w/])AIronLudi(?!\w)'), brand.name)
      .replaceAll(RegExp(r'(?<![\w/])AIRONLUDI(?!\w)'), brand.name.toUpperCase());
}

String _english(String text, StoreBrand brand) {
  var result = text;
  _widgetTexts.forEach((from, to) => result = result.replaceAll(englishCatalog[from]!, englishCatalog[to]!));
  return _german(result.replaceAll('Body Battery', englishCatalog['Energiereserve']!), brand);
}

String _identifiers(String text, StoreBrand brand) =>
    _oldIds.fold(text, (result, id) => result.replaceAll(id, brand.id));

/// Alle Dateien, die sich für [brand] ändern, mit neuem Inhalt.
Map<String, String> storeFiles(StoreBrand brand) {
  final result = <String, String>{};
  void change(String path, String Function(String source) work) {
    final source = File(path).readAsStringSync();
    final next = work(source);
    if (next != source) result[p.posix.joinAll(p.split(path))] = next;
  }

  for (final path in _files(const [
    'ios/Runner',
    'ios/Shared',
    'ios/CoachWidgets',
    'ios/Runner.xcodeproj',
    'android/app',
  ])) {
    final english = path.contains('en.lproj') || path.contains('values-en') || path.endsWith('native_en.json');
    change(path, (source) {
      final text = english ? _translated(source, brand) : _german(source, brand);
      return _signIn(path, _identifiers(_widgets(path, text), brand), brand);
    });
  }
  for (final path in _files(const ['lib', 'packages/coach_core/lib'])) {
    change(path, (source) => _identifiers(source, brand));
  }
  return result;
}

/// Englische Dateien: links der deutsche Text aus dem Code als Schlüssel, rechts die Übersetzung.
String _translated(String source, StoreBrand brand) => source
    .split('\n')
    .map((line) {
      final entry = RegExp(r'^(\s*"(?:[^"\\]|\\.)*"\s*[=:]\s*)(.*)$').firstMatch(line);
      return entry == null ? _english(line, brand) : _german(entry[1]!, brand) + _english(entry[2]!, brand);
    })
    .join('\n');

String _widgets(String path, String source) {
  final name = p.posix.joinAll(p.split(path));
  return switch (p.posix.basename(name)) {
    'HomeWidgets.swift' => _swiftWidgets(source),
    'HomeWidgets.kt' => _replaced(source, 'const val IS_STORE = false', 'const val IS_STORE = true'),
    'AndroidManifest.xml' when name.contains('/main/') => _replaced(
      source,
      RegExp(r'        <receiver android:name="\.FitnessAgeWidget"[\s\S]*?</receiver>\n'),
      '',
    ),
    'widget_vitals_info.xml' => _replaced(source, '@layout/widget_vitals"', '@layout/widget_balance"'),
    'widget_rings_info.xml' => _replaced(source, '@layout/widget_rings_three"', '@layout/widget_values_three"'),
    'widget_sleep_ring_info.xml' ||
    'widget_recovery_ring_info.xml' ||
    'widget_strain_ring_info.xml' => _replaced(source, '@layout/widget_ring_single"', '@layout/widget_value_single"'),
    'widget_strings.xml' => _replaced(
      source,
      RegExp(r'(?<=<string name="widget_rings_overview_label">)[^<]*'),
      name.contains('values-en') ? englishCatalog['Drei Werte']! : 'Drei Werte',
    ),
    _ => source,
  };
}

String _swiftWidgets(String source) {
  final changes = <(Pattern, String)>[
    ('static let isStore = false', 'static let isStore = true'),
    ('    FitnessAgeWidget()\n', ''),
    ('    LockStressWidget()\n', ''),
    (RegExp(r'default: \.bodyBattery\)(?= var \w+: HealthWidgetMetric)'), 'default: .restingHeartRate)'),
    (RegExp(r'default: \.bodyBattery\)(?= var \w+: WidgetTile)'), 'default: .steps)'),
    ('(.streak, .bodyBattery)', '(.streak, .steps)'),
    ('[.training, .calories, .bodyBattery, .week]', '[.training, .calories, .steps, .week]'),
    (
      '.init(metric: .bodyBattery, value: "72", gauge: 72,',
      '.init(metric: .restingHeartRate, value: "52 bpm", gauge: nil,',
    ),
    ('strain: "15,6"', 'strain: "74"'),
  ];
  return changes.fold(source, (result, change) => _replaced(result, change.$1, change.$2));
}

String _replaced(String source, Pattern from, String to) =>
    source.contains(from) ? source.replaceAll(from, to) : throw StateError('Nicht gefunden: $from');

/// „Mit Apple anmelden“ braucht eine Berechtigung, die der private Build nicht haben darf, Google ein eigenes Link-Schema.
String _signIn(String path, String source, StoreBrand brand) {
  final name = p.posix.joinAll(p.split(path));
  if (name == 'android/app/src/main/AndroidManifest.xml') return _playPermissions(source);
  if (name == 'ios/Runner/Runner.entitlements' && brand.appleSignIn) {
    return source.replaceFirst('<dict>', '''
<dict>
	<key>com.apple.developer.applesignin</key>
	<array>
		<string>Default</string>
	</array>''');
  }
  if (name == 'ios/Runner/Info.plist' && brand.googleIosClientId.isNotEmpty) {
    final scheme = brand.googleIosClientId.split('.').reversed.join('.');
    return source.replaceFirst('<key>CFBundleURLTypes</key>\n	<array>', '''
<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLSchemes</key>
			<array>
				<string>$scheme</string>
			</array>
		</dict>''');
  }
  return source;
}

/// Google Play erlaubt `USE_EXACT_ALARM` und Vollbild-Mitteilungen nur Apps, deren Hauptzweck ein Wecker ist. Im Store
/// erteilt die Person die Erlaubnis für Wecker deshalb selbst (`WakeAlarm.askForExactAlarms`).
String _playPermissions(String source) => source
    .replaceFirst(' android:maxSdkVersion="32" />', ' />')
    .replaceFirst('    <uses-permission android:name="android.permission.USE_EXACT_ALARM" />\n', '')
    .replaceFirst('    <uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT" />\n', '');

/// Stellen, an denen trotzdem noch ein alter Name in einem Text steht (Kommentare zählen nicht).
List<String> leftovers(String path, String source) {
  final old = RegExp(r'(?<![\w/])(?:AIronLudi|AIRONLUDI)(?!\w)|AIronQuads|Body Battery|0–21|hkrb7p794w\.(coach|gym)');
  if (path.endsWith('.dart')) return const [];
  final code = source
      .replaceAll(RegExp(r'<!--.*?-->|/\*.*?\*/', dotAll: true), '')
      .replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '');
  return [
    for (final line in code.split('\n'))
      if (old.hasMatch(line)) '$path: ${line.trim()}',
  ];
}

Iterable<String> _files(List<String> folders) sync* {
  const kinds = {'.swift', '.kt', '.kts', '.xml', '.plist', '.strings', '.entitlements', '.pbxproj', '.json', '.dart'};
  for (final folder in folders) {
    for (final entry in Directory(folder).listSync(recursive: true).whereType<File>()) {
      if (kinds.contains(p.extension(entry.path)) && !entry.path.contains('ephemeral')) yield entry.path;
    }
  }
}
