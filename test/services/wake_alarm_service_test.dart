// Wecker zur Aufstehzeit: höchstens ein Wecker, Ersatz beim neuen, Aufräumen bei vom System gelöschten.
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/services/alarm/wake_alarm_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBridge implements WakeAlarmBridge {
  WakeAlarmState current = WakeAlarmState.authorized;
  final active = <String>{};
  bool allow = true;

  @override
  Future<WakeAlarmState> state() async => current;

  @override
  Future<List<String>> alarms() async => active.toList();

  @override
  Future<bool> schedule({required String id, required WakeTime time, required WakeRepeat repeats}) async {
    if (!allow) {
      current = WakeAlarmState.denied;
      return false;
    }
    active.add(id);
    return true;
  }

  @override
  Future<void> cancel(String id) async => active.remove(id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CoachDatabase db;
  late SettingsStore store;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
  });
  tearDown(() => db.close());

  test('neuer Wecker ersetzt den alten und bleibt gespeichert', () async {
    final bridge = _FakeBridge();
    final service = WakeAlarmService(store: store, bridge: bridge);
    await service.refreshState();
    expect(service.isSupported, isTrue);
    expect(await service.schedule(WakeTime(hour: 6, minute: 30), repeats: WakeRepeat.weekdays), isTrue);
    final first = service.stored!.id;
    expect(await service.schedule(WakeTime(hour: 7, minute: 0), repeats: WakeRepeat.once), isTrue);
    expect(bridge.active, {service.stored!.id});
    expect(bridge.active.contains(first), isFalse);
    expect(WakeAlarmService(store: store, bridge: bridge).stored?.time, WakeTime(hour: 7, minute: 0));
  });

  test('vom System gelöschter Wecker gilt nicht mehr als gestellt', () async {
    final bridge = _FakeBridge();
    final service = WakeAlarmService(store: store, bridge: bridge);
    await service.schedule(WakeTime(hour: 6, minute: 0), repeats: WakeRepeat.once);
    bridge.active.clear();
    await service.refreshState();
    expect(service.stored, isNull);
    expect(store.contains(WakeAlarmService.storedKey), isFalse);
  });

  test('ohne Erlaubnis kein Wecker, mit Hinweis', () async {
    final bridge = _FakeBridge()..allow = false;
    final service = WakeAlarmService(store: store, bridge: bridge);
    expect(await service.schedule(WakeTime(hour: 6, minute: 0), repeats: WakeRepeat.once), isFalse);
    expect(service.stored, isNull);
    expect(service.state, WakeAlarmState.denied);
    expect(service.lastError, isNotNull);
  });

  test('abgelehnter neuer Wecker lässt den bisherigen stehen', () async {
    final bridge = _FakeBridge();
    final service = WakeAlarmService(store: store, bridge: bridge);
    await service.schedule(WakeTime(hour: 6, minute: 30), repeats: WakeRepeat.weekdays);
    final first = service.stored!.id;
    bridge.allow = false;
    expect(await service.schedule(WakeTime(hour: 7, minute: 0), repeats: WakeRepeat.once), isFalse);
    expect(bridge.active, {first});
    expect(service.stored?.time, WakeTime(hour: 6, minute: 30));
    expect(service.lastError, contains('bisherige Wecker bleibt'));
  });

  test('Android: fragt vor dem ersten Wecker nach Mitteilungen; abgelehnt bleibt er aus', () async {
    final bridge = _FakeBridge()..current = WakeAlarmState.denied;
    var allowed = false;
    var asked = 0;
    final service = WakeAlarmService(
      store: store,
      bridge: bridge,
      askForNotifications: () async {
        asked++;
        if (allowed) bridge.current = WakeAlarmState.authorized;
        return allowed;
      },
    );
    await service.refreshState();
    expect(service.state, WakeAlarmState.notDetermined);
    expect(asked, 0);
    final time = WakeTime(hour: 6, minute: 0);
    expect(await service.schedule(time, repeats: WakeRepeat.once), isFalse);
    expect(asked, 1);
    expect(service.state, WakeAlarmState.denied);
    expect(service.lastError, isNotNull);
    expect(bridge.active, isEmpty);

    allowed = true;
    expect(await service.schedule(time, repeats: WakeRepeat.once), isTrue);
    expect(service.state, WakeAlarmState.authorized);
    expect(bridge.active, hasLength(1));
  });

  test(
    'Android: gestellter Wecker ohne Erlaubnis gilt als nicht erlaubt; in den Einstellungen erlaubt, Hinweis weg',
    () async {
      final bridge = _FakeBridge();
      final service = WakeAlarmService(store: store, bridge: bridge, askForNotifications: () async => true);
      await service.schedule(WakeTime(hour: 6, minute: 0), repeats: WakeRepeat.daily);
      final restarted = WakeAlarmService(store: store, bridge: bridge, askForNotifications: () async => false);
      bridge.current = WakeAlarmState.denied;
      await restarted.refreshState();
      expect(restarted.state, WakeAlarmState.denied);
      await restarted.schedule(WakeTime(hour: 7, minute: 0), repeats: WakeRepeat.daily);
      expect(restarted.lastError, isNotNull);
      bridge.current = WakeAlarmState.authorized;
      await restarted.refreshState();
      expect(restarted.lastError, isNull);
    },
  );

  test('ohne native Brücke: nicht unterstützt', () async {
    final service = WakeAlarmService(store: store);
    await service.refreshState();
    expect(service.isSupported, isFalse);
  });

  test('JSON wie in Swift', () {
    final stored = StoredWakeAlarm(id: 'A', time: WakeTime(hour: 6, minute: 45), repeats: WakeRepeat.daily);
    expect(stored.toJson(), {
      'id': 'A',
      'time': {'hour': 6, 'minute': 45},
      'repeats': 'daily',
    });
    expect(StoredWakeAlarm.fromJson(stored.toJson()), stored);
  });
}
