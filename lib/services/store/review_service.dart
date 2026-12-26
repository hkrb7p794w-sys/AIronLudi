import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:in_app_review/in_app_review.dart';

import '../../data/settings/settings_store.dart';

/// Bittet nach Erfolgen um eine Bewertung ([ReviewRule]) und öffnet auf Wunsch die Seite im Store. Ob der Dialog
/// erscheint, entscheidet der Store.
final class ReviewService {
  ReviewService({
    required this._settings,
    required this._enabled,
    DateTime? Function()? lastError,
    Future<void> Function()? ask,
    this._open,
    DateTime Function()? clock,
    String? appStoreID,
    bool? isIOS,
  }) : _lastError = lastError ?? (() => null),
       _ask = ask ?? _askStore,
       _appStoreID = appStoreID ?? const String.fromEnvironment('APP_STORE_ID'),
       _isIOS = isIOS ?? Platform.isIOS,
       _clock = clock ?? DateTime.now;

  /// Gerätestand, nicht in der Sicherung.
  static const pointsKey = 'review.successes';
  static const firstSuccessKey = 'review.firstSuccess';
  static const lastFoodDayKey = 'review.lastFoodDay';
  static const lastAskedKey = 'review.lastAsked';

  final SettingsStore _settings;
  final bool _enabled;
  final DateTime? Function() _lastError;
  final Future<void> Function() _ask;
  final Future<void> Function()? _open;
  final String _appStoreID;
  final bool _isIOS;
  final DateTime Function() _clock;

  /// Eintrag „App bewerten“: Auf dem iPhone braucht er die Nummer der App im Store, die es erst mit dem Eintrag dort gibt.
  bool get canOpenStore => _enabled && !_settings.boolValue(SettingsKeys.demo) && (!_isIOS || _appStoreID.isNotEmpty);

  /// Nach einem Erfolg aufrufen, wenn die Aufgabe abgeschlossen ist, nie mittendrin.
  Future<void> succeeded(ReviewMoment moment) async {
    if (!_enabled || _settings.boolValue(SettingsKeys.demo)) return;
    final now = _clock();
    if (moment == ReviewMoment.foodDay) {
      final last = _settings.date(lastFoodDayKey);
      if (last != null && CalendarDay.fromDate(last) == CalendarDay.fromDate(now)) return;
      await _settings.setDate(lastFoodDayKey, now);
    }
    final first = _settings.date(firstSuccessKey) ?? now;
    if (_settings.date(firstSuccessKey) == null) await _settings.setDate(firstSuccessKey, now);
    final points = (_settings.intValue(pointsKey) ?? 0) + moment.points;
    await _settings.setInt(pointsKey, points);
    if (!ReviewRule.shouldAsk(
      points: points,
      now: now,
      firstSuccess: first,
      lastAsked: _settings.date(lastAskedKey),
      lastError: _lastError(),
    )) {
      return;
    }
    await _asked(now);
    try {
      await _ask();
    } on Object {
      // Kein Store auf dem Gerät: Die Bitte entfällt.
    }
  }

  /// Seite im Store öffnen. Danach fragt die App erst nach der üblichen Pause wieder. `false`, wenn es nicht ging.
  Future<bool> openStore() async {
    try {
      await (_open?.call() ?? InAppReview.instance.openStoreListing(appStoreId: _appStoreID));
    } on Object {
      return false;
    }
    await _asked(_clock());
    return true;
  }

  Future<void> _asked(DateTime now) async {
    await _settings.setDate(lastAskedKey, now);
    await _settings.setInt(pointsKey, 0);
  }

  static Future<void> _askStore() async {
    final review = InAppReview.instance;
    if (await review.isAvailable()) await review.requestReview();
  }
}
