import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../ui/error_text.dart';
import '../account/account_service.dart';
import '../ai/ai_client.dart';

/// Zuletzt auf „Heute“ berechneter Stand (Serie, Stufe), damit „Wettkampf“ ihn ohne Neuberechnung zeigt.
final class GameSnapshot {
  const GameSnapshot({required this.streak, required this.summary});

  final DailyStreak streak;
  final MotivationSummary summary;
}

/// Eingaben für Challenges der laufenden Woche.
final class GameInputs {
  const GameInputs({required this.today, required this.minutesByDay, required this.mealDays, required this.adherence});

  final CalendarDay today;
  final Map<CalendarDay, int> minutesByDay;
  final Set<CalendarDay> mealDays;
  final WeekAdherence adherence;
}

typedef GameStand = ({GameSnapshot snapshot, GameInputs inputs});

/// Rangliste und Challenges unter Freunden (`worker/src/game.ts`). Die Werte rechnet die App mit denselben Regeln wie
/// Begleiter und Plan; der Worker begrenzt sie (Übertraining bringt keine Punkte).
final class GameService extends ChangeNotifier {
  GameService({required this._ai, required this._account, this._readStand, bool Function()? isDemo})
    : _isDemo = isDemo ?? (() => false);

  final AIClient _ai;
  final AccountService _account;
  final Future<GameStand> Function()? _readStand;
  final bool Function() _isDemo;

  List<LeaderboardEntry> leaderboard = [];
  List<Challenge> challenges = [];
  String? lastError;
  GameSnapshot? snapshot;
  String? _reportedScore;
  final _reportedProgress = <String, int>{};
  bool _knowsChallenges = false;
  Future<void>? _updating;
  bool _again = false;
  bool _disposed = false;

  String? get _user => _account.account?.id;
  bool _isCurrent(String? user) => !_disposed && _user == user;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool get isAvailable => _account.isSignedIn;
  List<Challenge> get invitations =>
      challenges.where((challenge) => challenge.status == 'invited' && !challenge.finished).toList();

  static List<T>? _list<T extends Object>(List<int> data, String key, T? Function(Object? json) read) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(data));
    } on FormatException {
      return null;
    }
    if (json is! Map || json[key] is! List) return null;
    final items = <T?>[for (final item in json[key] as List) read(item)];
    return items.contains(null) ? null : items.nonNulls.toList();
  }

  static Never _unexpected() => throw AIClientError.network(tr('Unerwartete Antwort des Workers.'));

  static String _message(Object error) =>
      userErrorText(error, tr('Laden hat nicht geklappt. Prüfe die Verbindung und versuche es noch einmal.'));

  Future<void> refresh() async {
    if (_disposed || !isAvailable) return;
    final user = _user;
    try {
      final board = await _ai.send('v1/game/leaderboard', method: 'GET', auth: AIAuth.session);
      if (!_isCurrent(user)) return;
      leaderboard = _list(board, 'entries', LeaderboardEntry.fromJson) ?? _unexpected();
      await _loadChallenges(user);
      if (!_isCurrent(user)) return;
      lastError = null;
      notifyListeners();
    } on Object catch (error) {
      _fail(user, error);
    }
  }

  Future<void> _loadChallenges(String? user) async {
    final list = await _ai.send('v1/game/challenges', method: 'GET', auth: AIAuth.session);
    if (!_isCurrent(user)) return;
    challenges = _list(list, 'challenges', Challenge.fromJson) ?? _unexpected();
    _knowsChallenges = true;
    notifyListeners();
  }

  void _fail(String? user, Object error) {
    if (!_isCurrent(user)) return;
    lastError = _message(error);
    notifyListeners();
  }

  Future<void> update() {
    if (_updating case final running?) {
      _again = true;
      return running;
    }
    return _updating = _updateUntilCurrent().whenComplete(() => _updating = null);
  }

  Future<void> _updateUntilCurrent() async {
    do {
      _again = false;
      await _updateOnce();
    } while (_again && !_disposed);
  }

  Future<void> _updateOnce() async {
    final readStand = _readStand;
    if (_disposed || !isAvailable || readStand == null) return;
    final user = _user;
    try {
      final (snapshot: current, :inputs) = await readStand();
      if (!_isCurrent(user)) return;
      snapshot = current;
      notifyListeners();
      if (!_isDemo()) await report(summary: current.summary, streak: current.streak, inputs: inputs);
    } on Object catch (error) {
      _fail(user, error);
    }
  }

  Future<void> report({
    required MotivationSummary summary,
    required DailyStreak streak,
    required GameInputs inputs,
  }) async {
    if (_disposed || !isAvailable) return;
    final user = _user;
    try {
      if (!_knowsChallenges) await _loadChallenges(user);
      if (!_isCurrent(user)) return;
      final score = _score(summary, streak, inputs.today);
      final progress = _progress(inputs);
      if (score != _reportedScore) {
        await _put('v1/game/score', score);
        _reportedScore = score;
      }
      for (final MapEntry(key: id, :value) in progress.entries) {
        if (_reportedProgress[id] == value) continue;
        if (!_isCurrent(user)) return;
        await _put('v1/game/challenges/$id/progress', jsonEncode({'value': value}));
        _reportedProgress[id] = value;
      }
      if (lastError == null || !_isCurrent(user)) return;
      lastError = null;
      notifyListeners();
    } on Object catch (error) {
      _knowsChallenges = false;
      _fail(user, error);
    }
  }

  Future<void> _put(String path, String body) =>
      _ai.send(path, method: 'PUT', body: utf8.encode(body), auth: AIAuth.session);

  static String _score(MotivationSummary summary, DailyStreak streak, CalendarDay today) => jsonEncode({
    'week': PlanAdjustments.monday(today).iso,
    'weekPoints': summary.weekPoints,
    'totalPoints': summary.totalPoints,
    'streak': summary.streak,
    'dayStreak': streak.current,
    'level': summary.level,
  });

  Map<String, int> _progress(GameInputs inputs) {
    final monday = PlanAdjustments.monday(inputs.today);
    return {
      for (final challenge in challenges)
        if (challenge.status == 'joined' && !challenge.finished)
          if ((challenge.kind, challenge.monday) case (final metric?, final week?) when week == monday)
            challenge.id: metric.value(
              monday: week,
              today: inputs.today,
              minutesByDay: inputs.minutesByDay,
              mealDays: inputs.mealDays,
              adherence: inputs.adherence,
            ),
    };
  }

  Future<void> create({
    required ChallengeMetric metric,
    required CalendarDay week,
    required String title,
    required List<String> invite,
  }) async {
    final user = _user;
    final body = {'metric': metric.rawValue, 'week': week.iso, 'title': title, 'invite': invite};
    final data = await _ai.send(
      'v1/game/challenges',
      method: 'POST',
      body: utf8.encode(jsonEncode(body)),
      auth: AIAuth.session,
    );
    final created = switch (_decode(data)) {
      {'challenge': final Object? raw} => Challenge.fromJson(raw),
      _ => null,
    };
    if (created == null) _unexpected();
    if (!_isCurrent(user)) return;
    challenges = [created, ...challenges];
    notifyListeners();
    unawaited(update().then((_) => refresh()));
  }

  static Object? _decode(List<int> data) {
    try {
      return jsonDecode(utf8.decode(data));
    } on FormatException {
      return null;
    }
  }

  Future<void> join(Challenge challenge) async {
    final user = _user;
    try {
      await _ai.send(
        'v1/game/challenges/${challenge.id}/join',
        method: 'POST',
        body: utf8.encode('{}'),
        auth: AIAuth.session,
      );
      _reportedProgress.remove(challenge.id);
      await _loadChallenges(user);
      await update();
      await refresh();
    } on Object catch (error) {
      _fail(user, error);
    }
  }

  Future<void> leave(Challenge challenge) async {
    final user = _user;
    try {
      await _ai.send('v1/game/challenges/${challenge.id}', method: 'DELETE', auth: AIAuth.session);
      if (!_isCurrent(user)) return;
      _reportedProgress.remove(challenge.id);
      challenges = challenges.where((other) => other.id != challenge.id).toList();
      notifyListeners();
    } on Object catch (error) {
      _fail(user, error);
    }
  }
}
