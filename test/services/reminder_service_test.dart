// Port von `ReminderAppTests` plus Planen der Mitteilungen gegen eine nachgebildete Mitteilungszentrale.
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/platform/notifications.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/reminders/reminder_service.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CoachDatabase db;
  late SettingsStore store;

  setUp(() async {
    db = CoachDatabase(NativeDatabase.memory());
    store = await SettingsStore.open(db);
  });

  tearDown(() async {
    await store.close();
    await db.close();
  });

  CoachSettings settings() {
    final settings = CoachSettings(store);
    final profile = UserProfile(
      mode: ProfileMode.personal,
      onboardingDone: true,
      sports: const [TrainingSport.run, TrainingSport.strength],
      goal: FitnessGoal.loseWeight,
    );
    // Jeden Tag eine Einheit, damit der Test unabhängig vom heutigen Wochentag ist.
    for (final weekday in Weekday.values) {
      profile.schedule = profile.schedule.withSlots(const [SessionSlot(TrainingSport.run)], weekday);
    }
    settings.profile = profile;
    return settings;
  }

  DateTime at(int hour) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, hour);
  }

  test('heute nur vor der Erinnerungszeit', () {
    final coach = settings();
    final service = ReminderService(settings: coach);
    final today = CalendarDay.today();
    expect(service.reminders(seasonSchedule: null, now: at(6)).first.day, today);
    expect(service.reminders(seasonSchedule: null, now: at(9)).first.day, today.adding(1));
    coach.reminders = coach.reminders..hour = 10;
    expect(service.reminders(seasonSchedule: null, now: at(9)).first.day, today);
  });

  test('Auslassen gilt nur diese Woche und bleibt nach dem Neustart', () async {
    final coach = settings();
    final service = ReminderService(settings: coach);
    final today = CalendarDay.today();
    service.skip(today);
    expect(coach.schedule(today).slots(Weekday.of(today)), isEmpty);
    expect(service.reminders(seasonSchedule: null, now: at(6)).any((reminder) => reminder.day == today), isFalse);
    expect(coach.schedule(today.adding(7)), coach.profile.schedule);
    await Future<void>.delayed(Duration.zero);
    expect(CoachSettings(await SettingsStore.open(db)).planAdjustments, coach.planAdjustments);
    coach.planAdjustments = coach.planAdjustments..undo(Weekday.of(today), inWeekOf: today);
    expect(coach.schedule(today), coach.profile.schedule);
  });

  test('plant Mitteilungen; während einer Krafteinheit keine für heute', () async {
    final coach = settings();
    final center = FakeNotificationCenter();
    var training = false;
    final service = ReminderService(settings: coach, center: center, suppressesToday: () => training);
    final today = CalendarDay.today();
    await service.refresh(seasonSchedule: null, now: at(6));
    expect(service.permission, NotificationPermission.allowed);
    final todayID = 'coach.reminder.${today.iso}';
    expect(center.pending[todayID]?.category, NotificationCategories.adjustable);
    expect(center.pending[todayID]?.hour, 7);
    training = true;
    await service.refresh(seasonSchedule: null, now: at(6));
    expect(center.pending.containsKey(todayID), isFalse);
    expect(center.pending.containsKey('coach.reminder.${today.adding(1).iso}'), isTrue);
  });

  test('FTP-Erinnerung: nach dem letzten Test geplant; Antippen öffnet AIronQuads', () async {
    final coach = settings();
    final center = FakeNotificationCenter();
    final service = ReminderService(settings: coach, center: center);
    final today = CalendarDay.today();
    coach.record(TestKind.ftp, 220, on: today.adding(-14));
    await service.refresh(seasonSchedule: null, now: at(6));
    final note = center.pending[FtpRetest.reminderId];
    expect(note, isNotNull);
    expect(note?.day, today.adding(28), reason: 'letzter Test vor 2 Wochen, Abstand 6');
    expect(note?.hour, FtpRetest.hour);

    // Abgeschaltet: keine Mitteilung mehr.
    coach.reminders = coach.reminders..ftpRetest = false;
    await service.refresh(seasonSchedule: null, now: at(6));
    expect(center.pending.containsKey(FtpRetest.reminderId), isFalse);

    service.handle(const NotificationAnswer(action: '', info: {'kind': FtpRetest.reminderKind}));
    expect(service.pendingFtpTest, isTrue);
  });

  test('Erster FTP-Test: nur für Radfahrende, tägliches Öffnen schiebt nichts hinaus', () async {
    final coach = settings();
    final center = FakeNotificationCenter();
    final service = ReminderService(settings: coach, center: center);
    await service.refresh(seasonSchedule: null, now: DateTime(2026, 12, 16, 9));
    expect(center.pending.containsKey(FtpRetest.reminderId), isFalse);
    coach.profile = coach.profile.copy()..sports = const [TrainingSport.run, TrainingSport.bike];
    for (final day in [16, 17, 18, 19]) {
      await service.refresh(seasonSchedule: null, now: DateTime(2026, 12, day, 9));
      expect(center.pending[FtpRetest.reminderId]?.day, CalendarDay(2026, 12, 19));
    }
    await service.refresh(seasonSchedule: null, now: DateTime(2026, 12, 19, 19));
    expect(center.pending[FtpRetest.reminderId]?.day, CalendarDay(2026, 12, 26));
  });

  test('ohne Erlaubnis nichts geplant; Antworten aus Mitteilungen', () async {
    final coach = settings();
    final center = FakeNotificationCenter(granted: false);
    final service = ReminderService(settings: coach, center: center);
    await service.refresh(seasonSchedule: null, now: at(6));
    expect(service.permission, NotificationPermission.denied);
    expect(center.pending, isEmpty);

    final today = CalendarDay.today();
    service.handle(NotificationAnswer(action: '', info: {'day': today.iso}));
    expect(service.pendingDay, today);
    service.handle(NotificationAnswer(action: NotificationCategories.skipAction, info: {'day': today.iso}));
    expect(coach.schedule(today).slots(Weekday.of(today)), isEmpty);
    expect(center.removedDelivered, ['coach.reminder.${today.iso}']);
    service.handle(
      NotificationAnswer(action: '', info: {'day': today.iso, 'kind': ScheduledNoteKind.weekPlanning.rawValue}),
    );
    expect(service.showsWeekPlanning, isTrue);

    // Erinnerung an ein Event in AIronQuads: Wartebereich des Squads öffnen (nur mit gültigem Server und Code).
    service.handle(
      const NotificationAnswer(
        action: '',
        info: {'kind': SquadEvent.reminderKind, 'code': 'ABC234', 'worker': 'https://worker.test'},
      ),
    );
    expect(service.pendingSquad?.code, 'ABC234');
    expect(service.pendingSquad?.workerURL, 'https://worker.test');
    service
      ..pendingSquad = null
      ..handle(const NotificationAnswer(action: '', info: {'kind': SquadEvent.reminderKind, 'code': 'ABC10I'}));
    expect(service.pendingSquad, isNull);
  });

  test('Mahlzeiten auf dem Sperrbildschirm: keine Mitteilung für Mahlzeiten', () {
    final coach = settings();
    coach.reminders = coach.reminders.copy()
      ..meals.lunch = MealReminderSlot(enabled: true, hour: 12, minute: 30)
      ..morningReport = false;
    var lockScreen = false;
    final service = ReminderService(settings: coach, mealsOnLockScreen: () => lockScreen);
    bool hasMeal() =>
        service.notes(seasonSchedule: null, now: at(9)).any((note) => note.kind == ScheduledNoteKind.meal);
    expect(hasMeal(), isTrue);
    lockScreen = true;
    expect(hasMeal(), isFalse);
  });

  test('Daueranzeige an: Mitteilungen für Mahlzeiten kommen auf Android trotzdem, auf dem iPhone nicht', () async {
    final coach = settings();
    coach.reminders = coach.reminders.copy()..meals.lunch = MealReminderSlot(enabled: true, hour: 12, minute: 30);
    await store.setBool(SettingsKeys.mealsLiveActivity, true);
    await store.setBool(SettingsKeys.mealsLiveReminders, true);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final (platform, notifies) in [(TargetPlatform.android, true), (TargetPlatform.iOS, false)]) {
      debugDefaultTargetPlatformOverride = platform;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          coachSettingsProvider.overrideWith((_) => CoachSettings(store)),
        ],
      );
      addTearDown(container.dispose);
      final notes = container.read(reminderServiceProvider).notes(seasonSchedule: null, now: DateTime(2026, 12, 16, 9));
      expect(notes.any((note) => note.kind == ScheduledNoteKind.meal), notifies, reason: '$platform');
    }
  });
}
