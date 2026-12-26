/// Wozu die App eine Einwilligung (Art. 9 DSGVO) oder Bestätigung braucht. Jede steht für sich und lässt sich einzeln
/// widerrufen.
enum ConsentKind {
  /// Körper, Training, Ernährung und Schlaf in der App verarbeiten; ohne sie geht nichts.
  health(version: 1),

  /// Angaben an einen KI-Anbieter schicken; ohne sie läuft die App ohne KI.
  ai(version: 1),

  /// Freiwillige, anonyme Statistik (`UsageStatistics`); ohne sie ändert sich an der App nichts.
  statistics(version: 1),

  /// Nutzungsbedingungen (`worker/src/legal.ts`), nur in der Store-Ausgabe. Bei wesentlichen Änderungen erhöhen.
  terms(version: 1),

  /// „Wichtige Hinweise“ zu Gesundheit, Training, Allergien, Verkehr und KI, in beiden Ausgaben.
  notices(version: 1);

  const ConsentKind({required this.version});

  /// Stand des Textes. Ändert sich, was mit den Daten geschieht, eins höher: Dann fragt die App erneut.
  final int version;
}

final class ConsentRecord {
  const ConsentRecord({required this.version, required this.at});

  final int version;
  final DateTime at;
}

/// Erteilte Einwilligungen mit Textstand und Zeitpunkt als Nachweis.
final class Consents {
  const Consents([this.records = const {}]);

  factory Consents.fromJson(Object? json) {
    if (json is! Map) return const Consents();
    final records = <ConsentKind, ConsentRecord>{};
    for (final kind in ConsentKind.values) {
      if (json[kind.name] case {'version': final int version, 'at': final String at}) {
        final date = DateTime.tryParse(at);
        if (date != null) records[kind] = ConsentRecord(version: version, at: date);
      }
    }
    return Consents(records);
  }

  final Map<ConsentKind, ConsentRecord> records;

  /// Eine Zustimmung zu einem älteren Text zählt nicht mehr.
  bool has(ConsentKind kind) => (records[kind]?.version ?? 0) >= kind.version;

  Consents granting(ConsentKind kind, DateTime at) =>
      Consents({...records, kind: ConsentRecord(version: kind.version, at: at.toUtc())});

  Consents revoking(ConsentKind kind) => Consents({...records}..remove(kind));

  Map<String, Object?> toJson() => {
    for (final MapEntry(:key, :value) in records.entries)
      key.name: {'version': value.version, 'at': value.at.toIso8601String()},
  };
}
