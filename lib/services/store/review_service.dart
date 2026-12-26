import 'package:coach_core/coach_core.dart';
import 'package:in_app_review/in_app_review.dart';

import '../../data/settings/settings_store.dart';

/// Bittet nach einer beendeten Einheit um eine Bewertung ([ReviewRule]). Ob der Dialog erscheint, entscheidet der Store.
final class ReviewService {
  ReviewService({
    required this._settings,
    required this._enabled,
    Future<void> Function()? ask,
    DateTime Function()? clock,
  }) : _ask = ask ?? _askStore,
       _clock = clock ?? DateTime.now;

  /// Gerätestand, nicht in der Sicherung.
  static const successesKey = 'review.successes';
  static const lastAskedKey = 'review.lastAsked';

  final SettingsStore _settings;
  final bool _enabled;
  final Future<void> Function() _ask;
  final DateTime Function() _clock;

  Future<void> workoutFinished() async {
    if (!_enabled || _settings.boolValue(SettingsKeys.demo)) return;
    final successes = (_settings.intValue(successesKey) ?? 0) + 1;
    await _settings.setInt(successesKey, successes);
    final now = _clock();
    if (!ReviewRule.shouldAsk(successes: successes, now: now, lastAsked: _settings.date(lastAskedKey))) return;
    await _settings.setDate(lastAskedKey, now);
    try {
      await _ask();
    } on Object {
      // Kein Store auf dem Gerät: Die Bitte entfällt.
    }
  }

  static Future<void> _askStore() async {
    final review = InAppReview.instance;
    if (await review.isAvailable()) await review.requestReview();
  }
}
