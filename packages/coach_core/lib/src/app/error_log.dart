/// Fehlerprotokoll des Geräts (Verbesserungen Punkt 4): Fehler, die sonst spurlos verschwinden (nicht abgefangene
/// Fehler, abgesicherte Schritte beim Zurückkehren), zur Fehlersuche ohne Debugger. Enthält nur, was dafür nötig ist –
/// Zeit, Ort, Art, gekürzte und geschwärzte Meldung, die ersten Zeilen des Stacks –, keine Zugangsdaten. Geht nie
/// automatisch irgendwohin; die Person kann es kopieren oder teilen.
final class ErrorLogEntry {
  const ErrorLogEntry({
    required this.time,
    required this.type,
    required this.message,
    this.context,
    this.stack = const [],
    this.version,
    this.count = 1,
  });

  /// Eintrag aus einem Fehler: Meldung und Ort geschwärzt und gekürzt, Stack auf [maxFrames] Zeilen.
  factory ErrorLogEntry.capture(
    Object error,
    StackTrace? stack, {
    required DateTime now,
    String? context,
    String? version,
  }) => ErrorLogEntry(
    time: now,
    type: _type(error),
    message: _cut(ErrorRedaction.redact(_message(error)), maxMessage),
    context: context == null ? null : _cut(ErrorRedaction.redact(context), maxContext),
    stack: frames(stack),
    version: version,
  );

  static const maxMessage = 400;
  static const maxContext = 160;
  static const maxFrames = 12;
  static const maxFrameLength = 200;

  final DateTime time;

  /// Art des Fehlers (Klassenname, z. B. `HttpTransportException`).
  final String type;
  final String message;

  /// Wo es passiert ist (z. B. „Zurückkehren: Freunde“, „Widget“).
  final String? context;
  final List<String> stack;
  final String? version;

  /// Wie oft derselbe Fehler unmittelbar hintereinander auftrat (dann nur eine Zeile).
  final int count;

  /// Gleicher Fehler am gleichen Ort (für das Zusammenfassen direkt aufeinanderfolgender Einträge).
  bool sameAs(ErrorLogEntry other) => other.type == type && other.message == message && other.context == context;

  ErrorLogEntry repeated(DateTime now) => ErrorLogEntry(
    time: now,
    type: type,
    message: message,
    context: context,
    stack: stack,
    version: version,
    count: count + 1,
  );

  /// Die ersten [maxFrames] Zeilen eines Stacks, geschwärzt und gekürzt.
  static List<String> frames(StackTrace? stack) {
    if (stack == null) return const [];
    return [
      for (final line
          in '$stack'.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).take(maxFrames))
        _cut(ErrorRedaction.redact(line), maxFrameLength),
    ];
  }

  /// Text zum Kopieren und Teilen.
  String get text {
    final buffer = StringBuffer()
      ..write(_stamp(time))
      ..write(context == null ? '' : ' · $context')
      ..write(count > 1 ? ' ($count×)' : '')
      ..write(version == null ? '' : ' · Version $version')
      ..write('\n$type: $message');
    for (final frame in stack) {
      buffer.write('\n  $frame');
    }
    return buffer.toString();
  }

  Map<String, Object?> toJson() => {
    'time': time.toUtc().toIso8601String(),
    'type': type,
    'message': message,
    'context': ?context,
    if (stack.isNotEmpty) 'stack': stack,
    'version': ?version,
    if (count > 1) 'count': count,
  };

  static ErrorLogEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final time = json['time'] is String ? DateTime.tryParse(json['time'] as String) : null;
    final type = json['type'];
    final message = json['message'];
    if (time == null || type is! String || message is! String) return null;
    final stack = json['stack'];
    final count = json['count'];
    return ErrorLogEntry(
      time: time.toLocal(),
      type: type,
      message: message,
      context: json['context'] is String ? json['context'] as String : null,
      stack: stack is List ? [for (final line in stack) '$line'] : const [],
      version: json['version'] is String ? json['version'] as String : null,
      count: count is int && count > 0 ? count : 1,
    );
  }

  static String _type(Object error) {
    final name = '${error.runtimeType}';
    // Minifizierte oder private Namen (`_Exception`) sagen wenig; dann die allgemeine Art.
    return name.startsWith('_') ? (error is Error ? 'Error' : 'Exception') : name;
  }

  static String _message(Object error) {
    final text = '$error';
    // `Exception: …` bzw. `Instance of 'X'` ohne Mehrwert kürzen.
    if (text.startsWith('Exception: ')) return text.substring('Exception: '.length);
    return text;
  }

  static String _cut(String text, int max) => text.length <= max ? text : '${text.substring(0, max - 1)}…';

  static String _stamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}

/// Schwärzt in Fehlertexten, was nicht ins Protokoll gehört: Tokens, Schlüssel, Passwörter, E-Mail-Adressen,
/// Abfrageparameter von Adressen und die eigene Worker-Adresse.
abstract final class ErrorRedaction {
  static const mask = '•••';

  static final _rules = <(RegExp, String Function(Match))>[
    (RegExp(r'Causing statement[^:]*:[\s\S]*'), (_) => 'Causing statement: $mask'),
    // JWT und ähnliche Tokens mit Punkten.
    (RegExp(r'eyJ[\w-]+\.[\w-]+\.[\w-]*'), (_) => mask),
    (RegExp(r'Bearer\s+\S+', caseSensitive: false), (_) => 'Bearer $mask'),
    // JSON-Felder mit Geheimnissen.
    (
      RegExp(
        r'"(\w*(?:token|secret|password|passwort|apikey|api_key|key|code|state)\w*)"\s*:\s*"[^"]*"',
        caseSensitive: false,
      ),
      (match) => '"${match[1]}": "$mask"',
    ),
    // Abfrageparameter (alles nach „?“ einer Adresse).
    (RegExp(r'(https?://[^\s?#"]+)\?[^\s"]*'), (match) => '${match[1]}?$mask'),
    // Schlüssel=Wert außerhalb von Adressen.
    (
      RegExp(
        r'\b(\w*(?:token|secret|password|passwort|apikey|api_key|key|code|state))=([^&\s"]+)',
        caseSensitive: false,
      ),
      (match) => '${match[1]}=$mask',
    ),
    // Eigene Worker-Adresse (Unterdomain mit Kontoname).
    (RegExp(r'[\w-]+(?:\.[\w-]+)*\.workers\.dev'), (_) => '$mask.workers.dev'),
    (RegExp(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)+'), (_) => '$mask@$mask'),
    // Lange undurchsichtige Zeichenketten (Schlüssel, Base64).
    (RegExp(r'[A-Za-z0-9_+/=-]{32,}'), (_) => mask),
  ];

  static String redact(String text) {
    var result = text;
    for (final (pattern, replace) in _rules) {
      result = result.replaceAllMapped(pattern, replace);
    }
    return result;
  }
}

/// Grenzen und Fortschreiben des Protokolls: höchstens [maxEntries] Einträge und etwa [maxBytes] als JSON, die
/// ältesten fallen weg; derselbe Fehler direkt hintereinander zählt hoch statt eine neue Zeile anzulegen.
abstract final class ErrorLog {
  static const maxEntries = 200;
  static const maxBytes = 256 * 1024;

  /// [entries] ist chronologisch (ältester zuerst); liefert die neue Liste.
  static List<ErrorLogEntry> append(List<ErrorLogEntry> entries, ErrorLogEntry entry) {
    final result = [...entries];
    if (result.isNotEmpty && result.last.sameAs(entry)) {
      result[result.length - 1] = result.last.repeated(entry.time);
    } else {
      result.add(entry);
    }
    return limit(result);
  }

  static List<ErrorLogEntry> limit(List<ErrorLogEntry> entries) {
    var result = entries.length > maxEntries ? entries.sublist(entries.length - maxEntries) : entries;
    var bytes = _size(result);
    while (bytes > maxBytes && result.length > 1) {
      bytes -= _size([result.first]);
      result = result.sublist(1);
    }
    return result;
  }

  /// Alle Einträge als Text, neueste zuerst (zum Kopieren und Teilen).
  static String text(List<ErrorLogEntry> entries, {String? header}) =>
      [?header, for (final entry in entries.reversed) entry.text].join('\n\n');

  static int _size(List<ErrorLogEntry> entries) =>
      entries.fold(0, (sum, entry) => sum + entry.text.length + entry.stack.length * 4 + 64);
}
