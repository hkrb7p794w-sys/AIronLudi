/// Hinweis, wenn die letzte Datensicherung zu alt ist (Funktionswunsch vom 22.12.2026). Alle Daten liegen nur auf dem
/// Gerät; ohne Sicherung sind sie mit dem Gerät weg.
library;

import '../l10n/l10n.dart';

final class BackupReminder {
  const BackupReminder({required this.last, required this.automatic});

  /// Letzte Sicherung; `null` = noch keine.
  final DateTime? last;

  /// Ein Ordner für die tägliche Sicherung ist gewählt.
  final bool automatic;

  /// Mit Ordner sichert die App täglich: Nach einer Woche stimmt etwas nicht.
  static const automaticLimit = Duration(days: 7);

  /// Von Hand genügt eine Sicherung im Monat.
  static const manualLimit = Duration(days: 30);

  /// Ohne jede Sicherung: erst nach zwei Wochen Nutzung erinnern.
  static const grace = Duration(days: 14);

  /// „Später“ verschiebt den Hinweis um so viel.
  static const snooze = Duration(days: 14);

  /// Hinweis oder `null`. [since]: seit wann die App ohne Sicherung läuft, [snoozedAt]: zuletzt „Später“ gewählt.
  static BackupReminder? check({
    required DateTime now,
    required DateTime since,
    DateTime? lastAutomatic,
    DateTime? lastManual,
    DateTime? snoozedAt,
    bool automatic = false,
  }) {
    if (snoozedAt != null && !snoozedAt.isAfter(now) && now.difference(snoozedAt) < snooze) return null;
    final last = switch ((lastAutomatic, lastManual)) {
      (final a?, final b?) => a.isAfter(b) ? a : b,
      (final a, final b) => a ?? b,
    };
    final limit = last == null ? grace : (automatic ? automaticLimit : manualLimit);
    if (now.difference(last ?? since) < limit) return null;
    return BackupReminder(last: last, automatic: automatic);
  }

  String title(DateTime now) {
    final date = last;
    if (date == null) return tr('Noch keine Datensicherung');
    return tr('Letzte Sicherung vor {0} Tagen', [now.difference(date).inDays]);
  }

  String get text => automatic
      ? tr('Die tägliche Sicherung klappt gerade nicht. Prüfe den Ordner.')
      : tr('Deine Daten liegen nur auf diesem Gerät. Wähle einen Ordner, dann sichert AIronLudi täglich.');
}
