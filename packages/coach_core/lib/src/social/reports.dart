import '../l10n/l10n.dart';
import 'social.dart';

/// Was sich melden lässt (Worker `reports.ts`); der Name ist zugleich die Art in der Schnittstelle.
enum ReportKind {
  post('Beitrag'),
  comment('Kommentar'),
  route('Strecke'),
  event('Event'),
  person('Person');

  const ReportKind(this._title);

  final String _title;
  String get title => tr(_title);
}

/// Warum gemeldet wird.
enum ReportReason {
  insult('Beleidigung oder Hass'),
  harmful('Gefährlich oder anstößig'),
  spam('Werbung oder Spam'),
  privacy('Verrät Persönliches'),
  other('Etwas anderes');

  const ReportReason(this._title);

  final String _title;
  String get title => tr(_title);
}

/// Eine offene Meldung in der Liste des Betreibers; wer gemeldet hat, steht nicht darin.
final class ContentReport {
  const ContentReport({
    required this.kind,
    required this.id,
    required this.excerpt,
    required this.count,
    required this.reasons,
    required this.author,
  });

  final ReportKind kind;
  final String id;

  /// Text zum Zeitpunkt der Meldung; leer, wenn der Inhalt keinen hat.
  final String excerpt;
  final int count;
  final List<ReportReason> reasons;
  final SocialPerson author;

  static ContentReport? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = ReportKind.values.asNameMap()[json['kind']];
    final author = SocialPerson.fromJson(json['author']);
    final (id, excerpt, count, reasons) = (json['id'], json['excerpt'], json['count'], json['reasons']);
    if (kind == null || author == null || id is! String || excerpt is! String || count is! num || reasons is! List) {
      return null;
    }
    return ContentReport(
      kind: kind,
      id: id,
      excerpt: excerpt,
      count: count.toInt(),
      reasons: [for (final reason in reasons) ReportReason.values.asNameMap()[reason] ?? ReportReason.other],
      author: author,
    );
  }
}
