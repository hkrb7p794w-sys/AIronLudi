import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/repositories/gym_repository.dart';
import '../../data/repositories/meal_repository.dart';
import '../../data/repositories/metrics_repository.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/settings/settings_store.dart';
import '../../ui/error_text.dart';
import '../account/account_service.dart';
import '../ai/ai_client.dart';
import 'game_service.dart';
import 'social_service.dart';

/// Neu erreichte Trophäen für den Hinweis in der App. [first]: beim allerersten Durchlauf aus dem bisherigen Training.
final class TrophyNews {
  const TrophyNews(this.trophies, {required this.first});

  final List<Trophy> trophies;
  final bool first;

  static TrophyNews? fromJson(Object? json) {
    if (json is! Map || json['ids'] is! List) return null;
    final trophies = [for (final id in json['ids'] as List) ?TrophyCatalog.byID[id]];
    return trophies.isEmpty ? null : TrophyNews(trophies, first: json['first'] == true);
  }

  Map<String, Object?> toJson() => {
    'ids': [for (final trophy in trophies) trophy.id],
    'first': first,
  };
}

/// Trophäen: rechnet sie aus dem Verlauf auf dem Gerät, merkt sich Erreichtes und zeigt es Freunden
/// (`worker/src/trophies.ts`), solange die Person das nicht abschaltet.
final class TrophyService extends ChangeNotifier {
  TrophyService({
    required this._store,
    required this._settings,
    required this._ai,
    required this._account,
    required this._social,
    required this._game,
    required this._activities,
    required this._gym,
    required this._meals,
    required this._motivation,
    required this._isDemo,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    collection = _store.read(SettingsKeys.trophies, TrophyCollection.fromJson, TrophyCollection.empty);
    _news = TrophyNews.fromJson(_store.json(SettingsKeys.trophyNews));
  }

  final SettingsStore _store;
  final CoachSettings _settings;
  final AIClient _ai;
  final AccountService _account;
  final SocialService Function() _social;
  final GameService Function() _game;
  final ActivityRepository _activities;
  final GymRepository _gym;
  final MealRepository _meals;
  final MotivationSummary Function(Set<CalendarDay> trainingDays) _motivation;
  final bool Function() _isDemo;
  final DateTime Function() _clock;

  TrophyCollection collection = TrophyCollection.empty;
  TrophyProgress progress = TrophyProgress.empty;

  /// Mindestens einmal gerechnet, seit die App läuft.
  bool isReady = false;
  List<TrophyPerson> people = [];
  String? lastError;
  TrophyNews? _news;
  Future<void>? _running;
  bool _again = false;

  bool get isAvailable => _account.isSignedIn && !_isDemo();
  bool get isVisible => !_store.boolValue(SettingsKeys.trophiesHidden);
  List<TrophyPerson> get friends => people.where((person) => !person.me).toList();
  TrophyPerson? friend(String username) => friends.where((person) => person.username == username).firstOrNull;

  /// Neue Trophäen für die Karte auf „Heute“; sie bleibt über einen Neustart hinweg, bis die Person sie gesehen hat.
  TrophyNews? get news => _news;

  void clearNews() {
    if (_news == null) return;
    _news = null;
    unawaited(_store.setJson(SettingsKeys.trophyNews, null));
    notifyListeners();
  }

  /// Tage mit Training wie bei Begleiter und Serie.
  static Set<CalendarDay> trainingDays(
    CoachSettings settings,
    List<GarminActivity> activities,
    Iterable<CalendarDay> gymDays,
  ) => {
    for (final activity in activities)
      if (activity.day case final day?
          when ScoreRules.countsAsTraining(
            activity,
            otherIsPlanned: settings
                .schedule(day)
                .slots(Weekday.of(day))
                .any((slot) => slot.sport == TrainingSport.other),
          ))
        day,
    ...gymDays,
  };

  /// Neu rechnen; läuft schon ein Durchgang, folgt danach genau einer mit dem neuesten Stand.
  Future<void> refresh() {
    if (_running case final running?) {
      _again = true;
      return running;
    }
    return _running = _loop().whenComplete(() => _running = null);
  }

  Future<void> _loop() async {
    do {
      _again = false;
      await _compute();
    } while (_again);
    await _publish();
  }

  Future<void> _compute() async {
    final today = CalendarDay.fromDate(_clock());
    final activities = await _activities.all();
    final sessions = [
      for (final session in await _gym.sessions())
        if (session.end != null) session,
    ];
    final mealDays = {for (final meal in await _meals.all()) meal.day};
    final days = trainingDays(_settings, activities, [for (final session in sessions) session.day]);
    final summary = _motivation(days);
    final wins = await _wins();
    progress = TrophyProgress.compute(
      TrophyInputs(
        today: today,
        activities: activities,
        gym: sessions,
        mobilityDays: {for (final entry in _settings.mobility.log) entry.day},
        mealDays: mealDays,
        bestStreak: DailyStreak.compute(activeDays: {...days, ...mealDays}, today: today).best,
        planWeeks: summary.streak,
        level: summary.level,
        friends: _social().friends.friends.length,
        challengesWon: wins,
      ),
    );
    await _adopt(collection.updated(progress));
    isReady = true;
    notifyListeners();
  }

  /// Gewonnene Challenges merken: Der Worker liefert nur die letzten vier Wochen.
  Future<int> _wins() async {
    final known = _store.read<Set<String>>(
      SettingsKeys.trophyWins,
      (json) => json is List ? json.whereType<String>().toSet() : null,
      const {},
    );
    final all = {
      ...known,
      for (final challenge in _game().challenges)
        if (challenge.iWon) challenge.id,
    };
    if (all.length > known.length && !_isDemo()) await _store.setJson(SettingsKeys.trophyWins, all.toList());
    return all.length;
  }

  Future<void> _adopt(TrophyCollection next, {bool announce = true}) async {
    final fresh = next.trophies.where((trophy) => !collection.has(trophy)).toList();
    final first = _store.json(SettingsKeys.trophies) == null;
    final changed = !mapEquals(next.earned, collection.earned);
    collection = next;
    if (_isDemo()) return;
    if (changed || first) await _store.setJson(SettingsKeys.trophies, next.toJson());
    if (fresh.isEmpty || !announce) return;
    final waiting = _news;
    final news = _news = TrophyNews([...fresh, ...?waiting?.trophies], first: waiting?.first ?? first);
    await _store.setJson(SettingsKeys.trophyNews, news.toJson());
  }

  static String _message(Object error) =>
      userErrorText(error, tr('Laden hat nicht geklappt. Prüfe die Verbindung und versuche es noch einmal.'));

  static Map<Object?, Object?>? _map(List<int> data) {
    try {
      return switch (jsonDecode(utf8.decode(data))) {
        final Map<Object?, Object?> map => map,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  /// Eigenen Stand beim Worker ergänzen bzw. dort entfernen. Ohne Netz still; der nächste Durchgang holt es nach.
  Future<void> _publish() async {
    if (!isAvailable) return;
    final account = _account.account?.username ?? '';
    try {
      if (!isVisible) {
        if (_store.string(SettingsKeys.trophiesPublished) == null) return;
        await _ai.send('v1/game/trophies', method: 'DELETE', auth: AIAuth.session);
        await _store.setString(SettingsKeys.trophiesPublished, null);
        return;
      }
      final body = jsonEncode({'items': collection.toJson()});
      final key = '$account ${collection.toJson()}';
      if (_store.string(SettingsKeys.trophiesPublished) == key) return;
      final answer = _map(
        await _ai.send('v1/game/trophies', method: 'PUT', body: utf8.encode(body), auth: AIAuth.session),
      );
      // Abgeschaltet, während die Anfrage lief: Der nächste Durchgang entfernt den Stand wieder.
      await _store.setString(SettingsKeys.trophiesPublished, key);
      if (!isVisible) return await _publish();
      // Neues Gerät: Was der Worker schon kennt, kommt zurück – ohne es noch einmal zu feiern.
      final merged = collection.merged(TrophyCollection.fromJson(answer?['items']));
      if (!mapEquals(merged.earned, collection.earned)) {
        await _adopt(merged, announce: false);
        await _store.setString(SettingsKeys.trophiesPublished, '$account ${collection.toJson()}');
        notifyListeners();
      }
    } on Object catch (error) {
      debugPrint('Trophäen nicht gemeldet: $error');
    }
  }

  /// Für Freunde sichtbar oder nicht; beim Abschalten verschwindet der Stand auch vom Worker.
  Future<void> setVisible(bool visible) async {
    await _store.setBool(SettingsKeys.trophiesHidden, !visible);
    notifyListeners();
    await _running;
    await _publish();
  }

  Future<void> loadFriends() async {
    if (!isAvailable) return;
    try {
      final answer = _map(await _ai.send('v1/game/trophies', method: 'GET', auth: AIAuth.session));
      final raw = answer?['people'];
      if (raw is! List) throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));
      people = [for (final item in raw) ?TrophyPerson.fromJson(item)];
      lastError = null;
    } on Object catch (error) {
      lastError = _message(error);
    }
    notifyListeners();
  }
}
