import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/settings/settings_store.dart';
import '../../platform/notifications.dart';
import '../../services/squads/squad_service.dart';
import '../../ui/error_text.dart';
import 'indoor_ride_controller.dart';

/// Squad, in dem du gerade bist (je Benutzer): Wartebereich mit gemeinsamem Start und während der Fahrt der Abgleich
/// mit allen anderen (eigener Stand hin, ihre Stände zurück). Dazu die offenen Events aller mit Konto und für jedes
/// Event, bei dem du dabei bist, eine Erinnerung vor dem Start.
class SquadController extends ChangeNotifier {
  SquadController({
    required this.service,
    required this.settings,
    this.notifications,
    bool Function()? remindsOfEvents,
    this.tick = const Duration(seconds: 1),
    DateTime Function()? clock,
  }) : _remindsOfEvents = remindsOfEvents ?? (() => true),
       _clock = clock ?? DateTime.now;

  final SquadService service;
  final SettingsStore settings;

  /// Mitteilungen des Geräts für die Erinnerung an Events; `null` ohne (Tests, Erlaubnis nie erteilt).
  final NotificationCenterBridge? notifications;

  /// Schalter „Event in AIronQuads“ (Ich › Mitteilungen).
  final bool Function() _remindsOfEvents;

  /// Kommt vor einem Event eine Erinnerung?
  bool get remindsOfEvents => notifications != null && _remindsOfEvents();

  /// Takt des Wartebereichs (Countdown); der Worker wird jeden dritten Takt gefragt, während der Fahrt jeden zweiten.
  final Duration tick;
  final DateTime Function() _clock;

  List<Squad> openSquads = const [];

  /// Offene Events aller mit Konto (nach Startzeit).
  List<Squad> events = const [];

  /// Liste mindestens einmal geladen; [listError]: Fehler beim letzten Laden.
  bool listLoaded = false;
  String? listError;
  DateTime? _listAt;
  Squad? _squad;
  IndoorRoute? _route;
  SquadWorkout? _workout;
  String? error;
  bool busy = false;
  DateTime? _startAt;
  Timer? _timer;
  var _ticks = 0;
  var _inFlight = false;
  var _visit = 0;
  IndoorRideController? _ride;
  SquadRiderState Function()? _read;
  var _disposed = false;

  Squad? get squad => _squad;

  /// Strecke des Squads, wie alle sie fahren.
  IndoorRoute? get route => _route;

  /// Workout des Squads; jede Person fährt es nach ihrer eigenen FTP.
  SquadWorkout? get workout => _workout;

  bool get isAvailable => service.isAvailable;

  String? get me => service.username;

  bool get shareWkg => settings.boolValue(SettingsKeys.squadShareWkg);

  /// Fährst du gerade im Squad (Stand wird gemeldet)?
  bool get isRiding => _read != null;

  /// Startzeit in Ortszeit (Uhr des Geräts, Abstand vom Worker); `null` ohne Start.
  DateTime? get startAt => _startAt;

  /// Startzeit eines Squads aus der Liste in Ortszeit; `null` ohne Start.
  DateTime? startOf(Squad squad) => switch ((squad.startsIn, _listAt)) {
    (final seconds?, final at?) => at.add(Duration(seconds: seconds)),
    _ => null,
  };

  DateTime now() => _clock();

  /// Sekunden bis zum gemeinsamen Start (negativ: läuft seit); `null` ohne Start.
  int? get countdown => switch (_startAt) {
    final start? => (start.difference(_clock()).inMilliseconds / 1000).ceil(),
    null => null,
  };

  /// Alle anderen, die dabei sind.
  List<SquadMember> get others => [
    for (final member in _squad?.joined ?? const <SquadMember>[])
      if (member.username != me) member,
  ];

  Uri? get shareURL => switch (_squad) {
    final squad? => SquadLink.shareURL(workerURL: service.workerURL, code: squad.code),
    null => null,
  };

  Future<void> setShareWkg(bool value) async {
    await settings.setBool(SettingsKeys.squadShareWkg, value);
    notifyListeners();
  }

  static String _syncMessage(Object error) => userErrorText(error, tr('Der Abgleich hat nicht geklappt.'));

  static String _message(Object error) =>
      userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.'));

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _set(Squad squad) {
    if (_squad?.code != squad.code) _visit += 1;
    if (squad.route != null || _squad?.code != squad.code) {
      _route = squad.decodeRoute() ?? (_squad?.code == squad.code ? _route : null);
    }
    // Start und Liste liefern das Workout nicht mit: dann bleibt das bekannte.
    _workout = squad.workout ?? (_squad?.code == squad.code ? _workout : null);
    _squad = squad;
    _startAt = switch (squad.startsIn) {
      final seconds? => _clock().add(Duration(seconds: seconds)),
      null => null,
    };
  }

  Future<bool> _run(Future<void> Function() action) async {
    busy = true;
    error = null;
    _notify();
    try {
      await action();
      return true;
    } on Object catch (failure) {
      error = _message(failure);
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Offene Squads, Einladungen und offene Events; danach stimmen die Erinnerungen wieder mit der Liste überein.
  Future<void> refreshList() async {
    if (!isAvailable) return;
    try {
      final list = await service.list();
      openSquads = list.squads;
      events = list.events;
      _listAt = _clock();
      listLoaded = true;
      listError = null;
      unawaited(_syncReminders(prune: true));
    } on Object catch (failure) {
      listError = _message(failure);
    }
    _notify();
  }

  /// Schalter für die Erinnerung geändert: geplante entfernen bzw. für die Events, bei denen du dabei bist, neu planen.
  Future<void> remindersChanged() => _remindsOfEvents() ? refreshList() : _syncReminders();

  /// Neuer Squad mit der Strecke, wie sie gefahren wird (nach „Wie weit?“), mit einem Workout oder mit beidem; mit
  /// [startAt] als Event mit fester Startzeit, mit [isPublic] offen für alle mit Konto.
  Future<bool> create({
    IndoorRoute? route,
    RideLimit limit = (meters: null, seconds: null),
    SquadWorkout? workout,
    List<String> invite = const [],
    DateTime? startAt,
    bool isPublic = false,
  }) => _run(() async {
    final startsIn = switch (startAt) {
      final start? => (start.difference(_clock()).inMilliseconds / 1000).round(),
      null => null,
    };
    _set(
      await service.create(
        route: route,
        limit: limit,
        workout: workout,
        invite: invite,
        startsIn: startsIn,
        isPublic: isPublic,
      ),
    );
    unawaited(_syncReminders(ask: startsIn != null));
  });

  /// Squad zum Code laden (vor dem Beitreten).
  Future<bool> open(String code) => _run(() async => _set(await service.open(SquadCode.normalize(code))));

  Future<bool> join() async {
    final code = _squad?.code;
    if (code == null) return false;
    return _run(() async {
      _set(await service.join(code));
      unawaited(_syncReminders(ask: _squad?.isPlanned ?? false));
    });
  }

  Future<bool> invite(List<String> usernames) async {
    final code = _squad?.code;
    if (code == null || usernames.isEmpty) return false;
    return _run(() async => _set(await service.invite(code, usernames)));
  }

  /// Gemeinsamer Start in zehn Sekunden (nur wer den Squad erstellt hat).
  Future<bool> startTogether() async {
    final code = _squad?.code;
    if (code == null) return false;
    return _run(() async => _set(await service.start(code)));
  }

  /// Verlassen bzw. beenden (wer ihn erstellt hat); danach ohne Squad.
  Future<bool> leave() async {
    final squad = _squad;
    if (squad == null) return true;
    final done = await _run(() async {
      if (squad.isHost) {
        await service.end(squad.code);
      } else if (squad.status == SquadStatus.joined) {
        await service.leave(squad.code);
      }
    });
    if (done) {
      close();
      unawaited(notifications?.removePending(['${SquadEvent.reminderPrefix}${squad.code}']));
      unawaited(refreshList());
    }
    return done;
  }

  /// Erinnerung zehn Minuten vor jedem Event, bei dem du dabei bist (Antippen öffnet den Wartebereich). [ask]: nach
  /// der Erlaubnis fragen (beim Planen und Beitreten); [prune]: Erinnerungen für Events entfernen, die nicht mehr in
  /// der Liste stehen (nur nach dem Laden der ganzen Liste).
  Future<void> _syncReminders({bool ask = false, bool prune = false}) async {
    final center = notifications;
    if (center == null) return;
    final enabled = _remindsOfEvents();
    final now = _clock();
    final wanted = <String, LocalNotification>{};
    for (final squad in enabled ? [...openSquads, ...events, ?_squad] : const <Squad>[]) {
      final seconds = squad.startsIn;
      if (!squad.isPlanned || squad.status != SquadStatus.joined || seconds == null) continue;
      final start = now.add(Duration(seconds: seconds));
      final at = SquadEvent.reminderAt(start, now: now);
      if (at == null) continue;
      final id = '${SquadEvent.reminderPrefix}${squad.code}';
      wanted[id] = LocalNotification(
        id: id,
        title: tr('„{0}“ startet um {1}', [squad.title, GermanFormat.clock(start.hour, start.minute)]),
        body: tr('Trainer verbinden und den Wartebereich öffnen: Bei null fahren alle gemeinsam los.'),
        day: CalendarDay.fromDate(at),
        hour: at.hour,
        minute: at.minute,
        second: at.second,
        info: {'kind': SquadEvent.reminderKind, 'code': squad.code, 'worker': service.workerURL},
      );
    }
    try {
      if (ask && wanted.isNotEmpty) await center.permission(requestIfNeeded: true);
      final pending = await center.pendingIdentifiers();
      if (prune || !enabled) {
        final stale = [
          for (final id in pending)
            if (id.startsWith(SquadEvent.reminderPrefix) && !wanted.containsKey(id)) id,
        ];
        if (stale.isNotEmpty) await center.removePending(stale);
      }
      for (final note in wanted.values) {
        if (!pending.contains(note.id)) await center.add(note);
      }
    } on Object {
      // Ohne Mitteilung: Das Event steht trotzdem in der Liste.
    }
  }

  /// Squad schließen, ohne den Worker zu fragen (nach dem Verlassen oder wenn er nicht mehr existiert).
  void close() {
    final code = _squad?.code;
    _visit += 1;
    detach();
    _timer?.cancel();
    _timer = null;
    _squad = null;
    _route = null;
    _workout = null;
    _startAt = null;
    openSquads = [
      for (final squad in openSquads)
        if (squad.code != code) squad,
    ];
    events = [
      for (final squad in events)
        if (squad.code != code) squad,
    ];
    _notify();
  }

  /// Wartebereich offen: Countdown im Sekundentakt, Mitglieder und Start alle drei Sekunden.
  void watchLobby() {
    if (_read != null) return;
    _timer?.cancel();
    _ticks = 0;
    _timer = Timer.periodic(tick, (_) {
      _ticks++;
      if (_ticks % 3 == 0) unawaited(_pollLobby());
      if (_startAt != null) _notify();
    });
  }

  void stopLobby() {
    if (_read != null) return;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _pollLobby() async {
    final code = _squad?.code;
    if (code == null || _inFlight || busy) return;
    _inFlight = true;
    final visit = _visit;
    try {
      final squad = await service.open(code);
      if (visit != _visit) return;
      _set(squad);
      error = null;
    } on Object catch (failure) {
      if (visit != _visit) return;
      error = _syncMessage(failure);
    } finally {
      _inFlight = false;
    }
    _notify();
  }

  /// Fahrt im Squad: alle zwei Takte den eigenen Stand melden und die der anderen übernehmen, bis die Fahrt
  /// zurückgesetzt wird.
  void attach(IndoorRideController ride, SquadRiderState Function() read) {
    _timer?.cancel();
    _ride = ride;
    _read = read;
    _ticks = 0;
    _timer = Timer.periodic(tick, (_) {
      _ticks++;
      if (_ticks.isEven) unawaited(_report());
    });
    unawaited(_report());
  }

  void detach() {
    if (_read == null) return;
    _read = null;
    _ride = null;
    _timer?.cancel();
    _timer = null;
    _notify();
  }

  Future<void> _report() async {
    final (code, read, ride) = (_squad?.code, _read, _ride);
    if (code == null || read == null || ride == null) return;
    if (ride.phase == RidePhase.ready) {
      detach();
      return;
    }
    if (_inFlight) return;
    _inFlight = true;
    try {
      final update = await service.report(code, read());
      final squad = _squad;
      if (squad != null && squad.code == code) {
        _squad = squad.copyWith(startsIn: () => update.startsIn, members: update.members);
      }
      error = null;
    } on Object catch (failure) {
      error = _syncMessage(failure);
    } finally {
      _inFlight = false;
    }
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
