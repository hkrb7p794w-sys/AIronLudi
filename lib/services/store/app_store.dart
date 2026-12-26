import 'package:coach_core/coach_core.dart' show L10n, tr;
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

/// Laufzeit des Abos; [productID] ist die Kennung in App Store Connect und in der Play Console.
enum PlanPeriod {
  yearly('plus_yearly', 'Jährlich', 'pro Jahr'),
  monthly('plus_monthly', 'Monatlich', 'pro Monat');

  const PlanPeriod(this.productID, this._title, this._per);

  final String productID;
  final String _title;
  String get title => tr(_title);

  /// „49,99 € pro Jahr“.
  final String _per;
  String get per => tr(_per);

  static PlanPeriod? byID(String id) => values.where((period) => period.productID == id).firstOrNull;
}

/// Angebot des Stores. Preise kommen immer von dort, nie aus dem Code: Sie hängen von Land und Währung ab.
@immutable
final class PlanOffer {
  const PlanOffer({
    required this.period,
    required this.price,
    required this.amount,
    required this.currency,
    this.trialDays = 0,
  });

  final PlanPeriod period;

  /// Preis, wie der Store ihn schreibt, z. B. „49,99 €“.
  final String price;
  final double amount;

  /// ISO-Kürzel, z. B. „EUR“.
  final String currency;

  /// Kostenlose Tage, die diese Person noch bekommt; 0 = keine (mehr).
  final int trialDays;

  /// [price] ohne Umbruch zwischen Zahl und Währung.
  String get priceText => price.replaceAll(' ', '\u00a0');

  /// Umgerechnet je Monat, nur beim Jahresabo.
  String? get perMonth => period == PlanPeriod.yearly
      ? NumberFormat.simpleCurrency(locale: L10n.locale, name: currency).format(amount / 12)
      : null;
}

/// Was der Store zu einem laufenden Kauf meldet.
enum StoreEvent { purchased, pending, cancelled, failed }

final class StoreException implements Exception {
  const StoreException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Kennung eines laufenden Kaufs, mit der der Worker selbst beim Store nachfragt.
typedef PurchaseProof = ({String store, String purchase});

/// App Store bzw. Google Play. Hinter einer Schnittstelle, damit Tests ohne Store laufen.
abstract interface class AppStore {
  Stream<StoreEvent> get events;

  /// Angebote, Jahresabo zuerst; [StoreException], wenn der Store nicht antwortet.
  Future<List<PlanOffer>> offers();

  /// Öffnet das Kaufblatt des Stores; das Ergebnis kommt über [events].
  Future<void> buy(PlanPeriod period);

  /// Läuft das Abo? `null`: Der Store hat nicht geantwortet, dann gilt der letzte Stand.
  Future<bool?> isActive();

  /// Laufender Kauf für die Prüfung im Worker; `null` ohne Abo oder ohne Antwort des Stores.
  Future<PurchaseProof?> proof();

  /// Käufe dieses Store-Kontos neu abgleichen (iOS fragt dabei nach der Anmeldung).
  Future<bool?> restore();

  /// Abo-Verwaltung des Stores: Laufzeit wechseln, kündigen.
  Future<void> manage();
}

/// Adressen von AGB und Datenschutz (`--dart-define=…` im Store-Build).
@immutable
final class LegalLinks {
  const LegalLinks({this.terms = '', this.privacy = ''});

  static const fromBuild = LegalLinks(
    terms: String.fromEnvironment('TERMS_URL'),
    privacy: String.fromEnvironment('PRIVACY_URL'),
  );

  final String terms;
  final String privacy;

  /// Impressum und Hilfe liegen beim Worker neben der Datenschutzerklärung (`worker/src/legal.ts`).
  String get imprint => _beside('imprint');
  String get support => _beside('support');

  /// Gesundheitsdaten nach dem Recht von Washington und Nevada, nur für Geräte aus den USA gezeigt.
  String get healthPrivacy => _beside('health-privacy');

  String _beside(String page) =>
      privacy.endsWith('/privacy') ? '${privacy.substring(0, privacy.length - 'privacy'.length)}$page' : '';
}
