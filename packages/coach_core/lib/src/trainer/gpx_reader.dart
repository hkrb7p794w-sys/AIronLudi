/// GPX lesen für Strecken in AIronQuads.
///
/// Nach Incyclist (`services/src/routes/base/parsers/gpxFast.ts` und `gpx.ts`, MIT, © Incyclist; siehe
/// THIRD_PARTY_NOTICES.md): kein vollständiger XML-Parser, sondern ein schneller Leser nur für das, was eine Strecke
/// braucht – Name, Beschreibung und Punkte mit Breite, Länge und Höhe. Erweiterungen (Puls, Watt …) werden
/// übersprungen. Zusätzlich zu Incyclist liest er Routen (`rte`/`rtept`), wie sie manche Veranstalter anbieten.
library;

import '../app/app_terms.dart';
import '../l10n/l10n.dart';
import '../routes/geo.dart';

/// Inhalt einer GPX-Datei: Name, Beschreibung und die Punkte des ersten Tracks (sonst der ersten Route).
final class GpxTrack {
  const GpxTrack({required this.name, required this.description, required this.points});

  final String? name;
  final String? description;

  /// Punkte in Fahrtrichtung; `elevation` ist `null`, wo die Datei keine Höhe hat.
  final List<GeoPoint> points;

  bool get hasElevation => points.any((point) => point.elevation != null);
}

/// Fehler beim Lesen einer GPX-Datei.
final class GpxFormatException implements Exception {
  const GpxFormatException(this.message);

  final String message;

  @override
  String toString() => 'GpxFormatException: $message';
}

abstract final class GpxReader {
  /// Liest die Datei; wirft [GpxFormatException], wenn es keine GPX-Datei ist oder sie keine Punkte enthält.
  static GpxTrack parse(String text) {
    if (!_hasTag(text, 'gpx')) throw GpxFormatException(tr('Keine GPX-Datei'));
    final metadata = _blocks(text, 'metadata').firstOrNull;
    for (final (container, segment, point) in const [('trk', 'trkseg', 'trkpt'), ('rte', null, 'rtept')]) {
      final first = _blocks(text, container).firstOrNull;
      if (first == null) continue;
      final bodies = segment == null ? [first] : _blocks(first, segment);
      final points = [for (final body in bodies) ..._points(body, point)];
      if (points.length < 2) continue;
      final name = _leaf(metadata ?? '', 'name') ?? _leaf(_head(first, segment ?? point), 'name');
      final description = _leaf(_head(first, segment ?? point), 'desc') ?? _leaf(metadata ?? '', 'desc');
      return GpxTrack(name: _blank(name), description: _blank(description), points: points);
    }
    throw GpxFormatException(tr('Die Datei enthält keine Strecke'));
  }

  static String? _blank(String? value) => value == null || value.trim().isEmpty ? null : value.trim();

  /// Teil eines Blocks vor dem ersten Kind-Element `tag` (dort stehen Name und Beschreibung des Tracks).
  static String _head(String block, String tag) {
    final index = _find(block, tag, 0);
    return index < 0 ? block : block.substring(0, index);
  }

  static bool _hasTag(String text, String tag) => _find(text, tag, 0) >= 0;

  /// Position von `<tag` (mit optionalem Namensraum-Präfix nicht unterstützt, wie bei Incyclist), nur wenn danach
  /// Leerraum, `>` oder `/` folgt – `<trk` passt nicht auf `<trkseg`.
  static int _find(String text, String tag, int from) {
    final open = '<$tag';
    var index = text.indexOf(open, from);
    while (index >= 0) {
      final after = index + open.length;
      if (after >= text.length || _isBoundary(text.codeUnitAt(after))) return index;
      index = text.indexOf(open, index + 1);
    }
    return -1;
  }

  static bool _isBoundary(int char) =>
      char == 0x20 || char == 0x09 || char == 0x0a || char == 0x0d || char == 0x3e || char == 0x2f;

  /// Inhalte aller Blöcke `<tag …>…</tag>` der obersten Ebene.
  static List<String> _blocks(String text, String tag) {
    final blocks = <String>[];
    final close = '</$tag>';
    var index = 0;
    while (true) {
      final start = _find(text, tag, index);
      if (start < 0) break;
      final tagEnd = text.indexOf('>', start);
      if (tagEnd < 0) break;
      if (text.codeUnitAt(tagEnd - 1) == 0x2f) {
        blocks.add('');
        index = tagEnd + 1;
        continue;
      }
      final end = text.indexOf(close, tagEnd);
      if (end < 0) break;
      blocks.add(text.substring(tagEnd + 1, end));
      index = end + close.length;
    }
    return blocks;
  }

  static List<GeoPoint> _points(String body, String tag) {
    final points = <GeoPoint>[];
    final close = '</$tag>';
    var index = 0;
    while (true) {
      final start = _find(body, tag, index);
      if (start < 0) break;
      final tagEnd = body.indexOf('>', start);
      if (tagEnd < 0) break;
      final attributes = _attributes(body.substring(start + tag.length + 1, tagEnd));
      String? inner;
      if (body.codeUnitAt(tagEnd - 1) == 0x2f) {
        index = tagEnd + 1;
      } else {
        final end = body.indexOf(close, tagEnd);
        if (end < 0) break;
        inner = body.substring(tagEnd + 1, end);
        index = end + close.length;
      }
      final latitude = double.tryParse(attributes['lat'] ?? '');
      final longitude = double.tryParse(attributes['lon'] ?? '');
      if (latitude == null || longitude == null) continue;
      final elevation = inner == null ? null : double.tryParse(_leaf(inner, 'ele') ?? '');
      final point = GeoPoint(
        latitude,
        longitude,
        elevation: elevation != null && elevation.isFinite ? elevation : null,
      );
      if (point.isValid) points.add(point);
    }
    return points;
  }

  /// Attribute `name="wert"` bzw. `name='wert'` eines Start-Tags, ohne regulären Ausdruck (läuft je Punkt).
  static Map<String, String> _attributes(String text) {
    final attributes = <String, String>{};
    var index = 0;
    while (index < text.length) {
      final equals = text.indexOf('=', index);
      if (equals < 0) break;
      final name = text.substring(index, equals).trim();
      var valueStart = equals + 1;
      while (valueStart < text.length && _isSpace(text.codeUnitAt(valueStart))) {
        valueStart += 1;
      }
      if (valueStart >= text.length) break;
      final quote = text[valueStart];
      if (quote != '"' && quote != "'") break;
      final valueEnd = text.indexOf(quote, valueStart + 1);
      if (valueEnd < 0) break;
      attributes[name] = text.substring(valueStart + 1, valueEnd);
      index = valueEnd + 1;
    }
    return attributes;
  }

  static bool _isSpace(int char) => char == 0x20 || char == 0x09 || char == 0x0a || char == 0x0d;

  /// Text des ersten Elements `tag` (CDATA wörtlich, sonst mit aufgelösten Standard-Entitäten).
  static String? _leaf(String block, String tag) {
    final start = _find(block, tag, 0);
    if (start < 0) return null;
    final tagEnd = block.indexOf('>', start);
    if (tagEnd < 0) return null;
    if (block.codeUnitAt(tagEnd - 1) == 0x2f) return '';
    final end = block.indexOf('</$tag>', tagEnd);
    if (end < 0) return null;
    final raw = block.substring(tagEnd + 1, end).trim();
    if (raw.startsWith('<![CDATA[') && raw.endsWith(']]>')) return raw.substring(9, raw.length - 3);
    return raw
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
  }
}

/// Schreibt eine Strecke als GPX 1.1 (Name, Beschreibung, Punkte mit Höhe) – so speichert AIronQuads Strecken, deren
/// Höhen aus dem Geländemodell oder dem Routenplaner stammen.
abstract final class GpxWriter {
  static String xml({required String name, String? description, required List<GeoPoint> points}) {
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<gpx version="1.1" creator="${AppTerms.appName}" xmlns="http://www.topografix.com/GPX/1/1">')
      ..writeln('  <metadata>')
      ..writeln('    <name>${_escape(name)}</name>');
    if (description case final description? when description.trim().isNotEmpty) {
      buffer.writeln('    <desc>${_escape(description)}</desc>');
    }
    buffer
      ..writeln('  </metadata>')
      ..writeln('  <trk>')
      ..writeln('    <name>${_escape(name)}</name>')
      ..writeln('    <trkseg>');
    for (final point in points) {
      final position = 'lat="${point.latitude.toStringAsFixed(6)}" lon="${point.longitude.toStringAsFixed(6)}"';
      if (point.elevation case final elevation?) {
        buffer.writeln('      <trkpt $position><ele>${elevation.toStringAsFixed(1)}</ele></trkpt>');
      } else {
        buffer.writeln('      <trkpt $position/>');
      }
    }
    buffer
      ..writeln('    </trkseg>')
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return buffer.toString();
  }

  static String _escape(String text) =>
      text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
}
