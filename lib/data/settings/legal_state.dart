import 'package:coach_core/coach_core.dart';

import 'coach_settings.dart';

/// Was vor der ersten Nutzung nötig ist; der Router lässt ohne beides keinen anderen Bildschirm zu.
extension LegalState on CoachSettings {
  /// Nutzungsbedingungen gibt es nur in der Store-Ausgabe.
  bool get acceptedTerms => !asksConsent || consents.has(ConsentKind.terms);

  /// „Wichtige Hinweise“, in beiden Ausgaben und für jeden Benutzer einmal je Textstand.
  bool get knowsNotices => consents.has(ConsentKind.notices);
}
