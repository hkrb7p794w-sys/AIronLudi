import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coach_core/coach_core.dart';

import '../../data/repositories/gym_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/metrics_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/settings/settings_store.dart';
import '../ai/ai_client.dart';

extension StatisticsConsent on CoachSettings {
  /// Zustimmung zur freiwilligen Statistik; `null` = keine. Die private App fragt nicht und schickt nichts.
  DateTime? get statisticsSince =>
      asksConsent && consents.has(ConsentKind.statistics) ? consents.records[ConsentKind.statistics]?.at : null;
}

/// Schickt die freiwillige Statistik ([UsageStatistics]), nur mit eigener Einwilligung und höchstens einmal im Monat.
/// Ohne Token und ohne Kennung: Der Worker soll nicht wissen, von wem sie kommt.
final class UsageStatisticsService {
  UsageStatisticsService({
    required this._ai,
    required this._store,
    required this._settings,
    required this._meals,
    required this._gym,
    required this._activities,
    required this._errors,
    required this._access,
    required this._hasAccount,
    required this._server,
    bool? isIOS,
    DateTime Function()? clock,
  }) : _isIOS = isIOS ?? Platform.isIOS,
       _clock = clock ?? DateTime.now;

  static const path = 'v1/statistics';

  /// Gerätestand, nicht in der Sicherung.
  static const lastMonthKey = 'statistics.lastMonth';

  /// Vorher wären alle Zählungen null.
  static const firstAfter = Duration(days: 7);

  final AIClient _ai;
  final SettingsStore _store;
  final CoachSettings _settings;
  final MealRepository _meals;
  final GymRepository _gym;
  final ActivityRepository _activities;
  final Iterable<ErrorLogEntry> Function() _errors;
  final AppAccess Function() _access;
  final bool Function() _hasAccount;

  /// Fester Server der Store-Ausgabe; leer = der eingestellte.
  final String _server;
  final bool _isIOS;
  final DateTime Function() _clock;
  bool _running = false;

  Future<void> runIfDue() async {
    final since = _settings.statisticsSince;
    if (_running || since == null || !_settings.isReady || _store.boolValue(SettingsKeys.demo)) return;
    final server = _server.isEmpty ? _ai.workerURL : _server;
    if (server.isEmpty) return;
    final now = _clock();
    final month = CalendarDay.fromDate(now).iso.substring(0, 7);
    if (_store.string(lastMonthKey) == month || now.difference(since) < firstAfter) return;
    _running = true;
    try {
      final answers = UsageStatistics.answers(await _facts(now));
      // Kann inzwischen widerrufen sein.
      if (_settings.statisticsSince == null) return;
      await _ai.send(
        path,
        method: 'POST',
        body: utf8.encode(jsonEncode({'answers': answers})),
        auth: AIAuth.none,
        server: server,
      );
      await _store.setString(lastMonthKey, month);
    } on AIClientError {
      // Kein Netz oder älterer Server: beim nächsten Öffnen erneut.
    } finally {
      _running = false;
    }
  }

  Future<UsageFacts> _facts(DateTime now) async {
    final today = CalendarDay.fromDate(now);
    final from = today.adding(1 - UsageStatistics.days);
    final own = [
      for (final activity in await _activities.range(from: from, to: today))
        if (ActivityMerge.isOwnRide(activity)) activity,
    ];
    final tracks = own.where(ActivityMerge.isOwnTrack).length;
    final meals = await _meals.range(from: from, to: today);
    final sessions = await _gym.sessions();
    final start = _settings.consents.records[ConsentKind.health]?.at ?? now;
    final recent = now.subtract(const Duration(days: UsageStatistics.days));
    final nutrition = _settings.nutrition;
    return UsageFacts(
      isIOS: _isIOS,
      isEnglish: L10n.isEnglish,
      hasPlus: _access().plan == AppPlan.plus,
      monthsSinceStart: now.difference(start).inDays ~/ 30,
      profile: _settings.profile,
      hasAccount: _hasAccount(),
      allowsAI: _settings.allowsAI,
      age: nutrition.age,
      isFemale: nutrition.isFemale,
      diet: nutrition.diet,
      diaryDays: {for (final meal in meals) meal.day}.length,
      gymSessions: sessions.where((session) => session.day.daysUntil(today) < UsageStatistics.days).length,
      recordings: tracks,
      indoorRides: own.length - tracks,
      errors: _errors().where((entry) => entry.time.isAfter(recent)).length,
    );
  }

  /// Summen für das Konto des Betreibers, neuester Monat zuerst.
  Future<List<UsageMonth>> months() async {
    final Object? json;
    try {
      final data = await _ai.send(path, method: 'GET', auth: AIAuth.session);
      json = jsonDecode(utf8.decode(data));
    } on FormatException {
      throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));
    }
    if (json is! Map || json['months'] is! List) throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));
    return (json['months'] as List).map(UsageMonth.fromJson).nonNulls.toList();
  }
}
