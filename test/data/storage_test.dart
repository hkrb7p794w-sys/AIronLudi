// Datenschicht: Einstellungen wie UserDefaults, sicherer Speicher, Sicherung im Format der Swift-App.
import 'dart:convert';
import 'dart:io';

import 'package:aironludi/data/backup/backup_service.dart';
import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/repositories/metrics_repository.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/coach_settings.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

CoachDatabase memory() => CoachDatabase(NativeDatabase.memory());

GymSession session() => GymSession(
  workoutKey: null,
  title: 'Push A',
  start: DateTime.utc(2026, 11, 9, 17),
  end: DateTime.utc(2026, 11, 9, 18),
  exercises: [
    LoggedExercise(
      exerciseID: 'bankdruecken',
      name: 'Bankdrücken',
      group: MuscleGroup.chest,
      sets: [LoggedSet(reps: 8, weightKg: 60)],
    ),
  ],
);

MealItem oats() => MealItem(
  name: 'Haferflocken',
  grams: 80,
  source: MealItemSource.manual,
  per100g: NutrientValues({Nutrient.kcal: 370, Nutrient.protein: 13}),
);

Future<void> seed(CoachDatabase db) async {
  final gym = session();
  await db
      .into(db.gymSessionRecords)
      .insert(
        GymSessionRecordsCompanion.insert(
          id: gym.id,
          dayKey: gym.day.iso,
          start: gym.start,
          payload: utf8.encode(jsonEncode(gym.toJson())),
          savedToHealth: const Value(true),
        ),
      );
  await db
      .into(db.mealRecords)
      .insert(
        MealRecordsCompanion.insert(
          id: newUuid(),
          dayKey: '2026-11-09',
          createdAt: DateTime.utc(2026, 11, 9, 7),
          categoryRaw: MealCategory.breakfast.rawValue,
          title: 'Porridge',
          hint: '',
          itemsPayload: utf8.encode(jsonEncode([oats().toJson()])),
        ),
      );
  await db
      .into(db.foodRecords)
      .insert(
        FoodRecordsCompanion.insert(
          key: 'name:haferflocken',
          name: 'Haferflocken',
          payload: utf8.encode(jsonEncode(oats().toJson())),
          lastUsed: DateTime.utc(2026, 11, 9),
          useCount: 3,
        ),
      );
}

void main() {
  group('Einstellungen', () {
    test('typisierte Werte bleiben nach dem Neustart erhalten', () async {
      final directory = Directory.systemTemp.createTempSync('coach-settings');
      final file = File('${directory.path}/coach.sqlite');
      var db = CoachDatabase(NativeDatabase(file));
      var store = await SettingsStore.open(db);
      await store.setString(SettingsKeys.privacy, 'voll');
      await store.setBool(SettingsKeys.showsEvidence, true);
      await store.setInt('coach.count', 3);
      await store.setDouble('coach.factor', 1.5);
      await store.setJson(SettingsKeys.companion, CompanionSettings(enabled: true, name: 'Daisy').toJson());
      await store.setString(SettingsKeys.garminLastSync, '2026-11-09');
      await db.close();

      db = CoachDatabase(NativeDatabase(file));
      store = await SettingsStore.open(db);
      expect(store.string(SettingsKeys.privacy), 'voll');
      expect(store.boolValue(SettingsKeys.showsEvidence), isTrue);
      expect(store.boolValue('coach.fehlt'), isFalse);
      expect(store.intValue('coach.count'), 3);
      expect(store.doubleValue('coach.factor'), 1.5);
      expect(store.read(SettingsKeys.companion, CompanionSettings.fromJson, CompanionSettings()).name, 'Daisy');
      // Gerätestand gehört nicht zur Sicherung.
      expect(store.backedUp.keys, isNot(contains(SettingsKeys.garminLastSync)));
      expect(store.backedUp.keys, contains(SettingsKeys.privacy));
      await store.remove(SettingsKeys.privacy);
      expect(store.string(SettingsKeys.privacy), isNull);
      await db.close();
      directory.deleteSync(recursive: true);
    });

    test('unlesbare Werte fallen auf den Standard zurück', () async {
      final db = memory();
      final store = await SettingsStore.open(db);
      await store.setValue(SettingsKeys.reminders, BackupData(utf8.encode('{kaputt')));
      expect(store.json(SettingsKeys.reminders), isNull);
      expect(store.read<int>(SettingsKeys.reminders, (json) => 1, 7), 7);
      await store.setJson(SettingsKeys.pantry, ['Linsen']);
      expect(store.read<List<String>>(SettingsKeys.pantry, (json) => (json! as List).cast<String>(), []), ['Linsen']);
      await db.close();
    });

    test('Änderungen werden gemeldet', () async {
      final db = memory();
      final store = await SettingsStore.open(db);
      final changed = <String>[];
      final subscription = store.changes.listen(changed.add);
      await store.setBool(SettingsKeys.showsEvidence, true);
      await Future<void>.delayed(Duration.zero);
      expect(changed, [SettingsKeys.showsEvidence]);
      await subscription.cancel();
      await db.close();
    });
  });

  group('Sicherer Speicher', () {
    test('leer löscht den Eintrag', () async {
      final store = InMemorySecretStore({SecretKey.garminAPIKey: 'abc'});
      expect(await store.read(SecretKey.garminAPIKey), 'abc');
      await store.write(SecretKey.garminAPIKey, '');
      expect(await store.read(SecretKey.garminAPIKey), isNull);
      await store.write(SecretKey.accountSession, 's1.x');
      expect(await store.read(SecretKey.accountSession), 's1.x');
      // Die Namen sind die Konten im Schlüsselbund der Swift-App.
      expect(SecretKey.values.map((key) => key.name), [
        'garminAPIKey',
        'garminBearerToken',
        'garminConnectToken',
        'aiAppToken',
        'accountSession',
        // Neu in der Flutter-App (kein Gegenstück in der Swift-App).
        'whoopToken',
        'anthropicApiKey',
        'intervalsApiKey',
      ]);
    });
  });

  group('Sicherung', () {
    test('erstellen, einspielen, nichts doppelt', () async {
      final source = memory();
      await seed(source);
      final settings = await SettingsStore.open(source);
      await settings.setString(SettingsKeys.privacy, 'voll');
      await settings.setString(SettingsKeys.workerURL, 'https://w.example.dev');
      await settings.setString(SettingsKeys.gymActiveSession, 'läuft');
      final backup = await BackupService(source, settings).make(now: DateTime.utc(2026, 11, 13, 12));
      expect(backup.summary, '1 Krafteinheiten, 1 Mahlzeiten, 1 eigene Lebensmittel, 2 Einstellungen');

      final target = memory();
      final targetSettings = await SettingsStore.open(target);
      final service = BackupService(target, targetSettings);
      final decoded = AppBackup.decode(backup.encoded());
      final result = await service.restore(decoded);
      expect(result.text, '1 Krafteinheiten, 1 Mahlzeiten und 1 Lebensmittel ergänzt, 2 Einstellungen übernommen.');
      expect(targetSettings.string(SettingsKeys.privacy), 'voll');
      expect(targetSettings.string(SettingsKeys.gymActiveSession), isNull);
      final gym = await target.select(target.gymSessionRecords).getSingle();
      expect(gym.savedToHealth, isTrue);
      expect(gym.dayKey, '2026-11-09');
      // Erneutes Einspielen ergänzt nichts.
      final again = await service.restore(decoded);
      expect((again.gym, again.meals, again.foods), (0, 0, 0));
      await source.close();
      await target.close();
    });

    test('fremde Sicherung: der eingerichtete Server bleibt', () async {
      final db = memory();
      final settings = await SettingsStore.open(db);
      await settings.setString(SettingsKeys.workerURL, 'https://mein.example');
      final backup = AppBackup(
        createdAt: DateTime.utc(2026, 12, 26),
        settings: const {
          SettingsKeys.workerURL: BackupString('https://fremd.example'),
          SettingsKeys.privacy: BackupString('voll'),
        },
        gym: const [],
        meals: const [],
        foods: const [],
      );
      expect((await BackupService(db, settings).restore(backup)).settings, 1);
      expect(settings.string(SettingsKeys.workerURL), 'https://mein.example');
      expect(settings.string(SettingsKeys.privacy), 'voll');
      await db.close();
    });

    test('Einspielen bricht ab: weder Einträge noch Einstellungen halb übernommen', () async {
      final db = memory();
      final settings = await SettingsStore.open(db);
      await settings.setString(SettingsKeys.privacy, 'reduziert');
      await db.customStatement(
        "CREATE TRIGGER voll BEFORE INSERT ON setting_records BEGIN SELECT RAISE(ABORT, 'voll'); END",
      );
      final backup = AppBackup(
        createdAt: DateTime.utc(2026, 12, 26),
        settings: const {SettingsKeys.privacy: BackupString('voll')},
        gym: const [],
        meals: [
          BackupMeal(
            id: 'M1',
            dayKey: '2026-12-26',
            createdAt: DateTime.utc(2026, 12, 26),
            category: 'lunch',
            title: 'Linsen',
            hint: '',
            items: utf8.encode('[]'),
          ),
        ],
        foods: const [],
      );
      await expectLater(BackupService(db, settings).restore(backup), throwsA(anything));
      expect(await db.select(db.mealRecords).get(), isEmpty);
      expect(settings.string(SettingsKeys.privacy), 'reduziert');
      await db.close();
    });

    test('Sicherung in den Ordner scheitert beim Schreiben: beide bisherigen Dateien bleiben', () async {
      final folder = Directory.systemTemp.createTempSync('sicherung');
      final backup = AppBackup(
        createdAt: DateTime.utc(2026, 12, 26),
        settings: const {},
        gym: const [],
        meals: const [],
        foods: const [],
      );
      final file = await BackupService.write(backup, folder: folder);
      await BackupService.write(backup, folder: folder);
      final blocked = Directory('${file.path}.tmp')..createSync();
      await expectLater(BackupService.write(backup, folder: folder), throwsA(isA<FileSystemException>()));
      expect(file.existsSync(), isTrue);
      expect(File('${folder.path}/${AppBackup.previousFileName}').existsSync(), isTrue);
      blocked.deleteSync();
      folder.deleteSync(recursive: true);
    });

    test('Sicherung der Swift-App wird eingespielt', () async {
      // Einstellungen der Swift-App liegen als JSON mit Zeitpunkten in Sekunden seit 2001 (Standard-`JSONEncoder`).
      final swiftSession = utf8.encode(
        '{"id":"2B5C2B4E-6D7A-4A35-9E0D-6E4F2A7B1C11","title":"Pull","start":784404000,"end":784407600,'
        '"exercises":[]}',
      );
      final backup = AppBackup(
        createdAt: DateTime.utc(2026, 11, 13),
        settings: {
          SettingsKeys.privacy: const BackupString('voll'),
          SettingsKeys.showsEvidence: const BackupBool(true),
          SettingsKeys.pantry: BackupData(utf8.encode('["Linsen"]')),
          'garmin.lastSync': const BackupString('nicht aus der Sicherung'),
        },
        gym: [
          BackupGym(
            id: '2B5C2B4E-6D7A-4A35-9E0D-6E4F2A7B1C11',
            payload: swiftSession,
            savedToHealth: false,
            uploadedToGarmin: true,
          ),
          BackupGym(id: 'kaputt', payload: utf8.encode('{}'), savedToHealth: false, uploadedToGarmin: false),
        ],
        meals: [],
        foods: [],
      );
      final db = memory();
      final settings = await SettingsStore.open(db);
      final result = await BackupService(db, settings).restore(AppBackup.decode(backup.encoded()));
      expect(result.gym, 1);
      expect(result.settings, 3);
      expect(settings.contains('garmin.lastSync'), isFalse);
      final row = await db.select(db.gymSessionRecords).getSingle();
      expect(row.uploadedToGarmin, isTrue);
      expect(row.start.isAtSameMomentAs(DateTime.utc(2025, 11, 9, 18)), isTrue);
      // Die Bytes bleiben unverändert (eine spätere Sicherung gibt sie genau so zurück).
      expect(row.payload, swiftSession);
      await db.close();
    });

    test('Was nur in der App steht, kommt mit: nachgetragene Aktivitäten, Fahrten, Teilen-Einstellungen', () async {
      final source = memory();
      final settings = await SettingsStore.open(source);
      final run = ManualActivity.make(
        sport: TrainingSport.run,
        start: DateTime(2026, 12, 20, 9),
        minutes: 45,
        effort: 6,
      );
      final ride = RideRecording(
        title: 'Feierabend',
        samples: [
          for (var second = 0; second < 90; second++)
            RideSample(time: DateTime.utc(2026, 12, 21, 18).add(Duration(seconds: second)), power: 180, distance: 8),
        ],
        route: false,
      ).activity();
      final garmin = GarminActivity(4711)..startLocal = '2026-12-19 08:00:00';
      await ActivityRepository(source).upsertAll([run, ride, garmin]);
      await settings.setString(SettingsKeys.trainerBike, 'gravel');
      await settings.setBool(SettingsKeys.socialAutoShare, true);
      await settings.setString(SettingsKeys.recipesOfferStore, 'Lidl');
      await settings.setString(SettingsKeys.backupBookmark, 'nur dieses Gerät');
      final backup = AppBackup.decode((await BackupService(source, settings).make()).encoded());
      expect(backup.summary, contains('2 eigene Aktivitäten'));

      final target = memory();
      final targetSettings = await SettingsStore.open(target);
      final service = BackupService(target, targetSettings);
      expect((await service.restore(backup)).activities, 2);
      expect((await service.restore(backup)).activities, 0);
      final restored = await ActivityRepository(target).all();
      expect({for (final activity in restored) activity.id}, {run.id, ride.id});
      expect(restored.firstWhere((activity) => activity.id == run.id).toJson(), run.toJson());
      // Einstellungen von AIronQuads bleiben bewusst auf dem Telefon (Entscheidung vom 14.12.2026).
      expect(targetSettings.contains(SettingsKeys.trainerBike), isFalse);
      expect(targetSettings.boolValue(SettingsKeys.socialAutoShare), isTrue);
      expect(targetSettings.string(SettingsKeys.recipesOfferStore), 'Lidl');
      expect(targetSettings.contains(SettingsKeys.backupBookmark), isFalse);
      await source.close();
      await target.close();
    });

    test('Nach dem Einspielen neu gelesen: Ein neues Gewicht überschreibt die eingespielten nicht', () async {
      final db = memory();
      final store = await SettingsStore.open(db);
      final settings = CoachSettings(store); // hält den leeren Stand
      final other = memory();
      final otherStore = await SettingsStore.open(other);
      CoachSettings(otherStore).logWeight(80, on: const CalendarDay(2026, 12, 1));
      await BackupService(db, store).restore(await BackupService(other, otherStore).make());
      settings
        ..reload()
        ..logWeight(79, on: const CalendarDay(2026, 12, 22));
      expect([for (final entry in settings.weights) entry.kilograms], [80, 79]);
      await db.close();
      await other.close();
    });

    test('iPhone: Ordner über das Lesezeichen, erneuertes wird gespeichert, Fehler gemerkt', () async {
      final db = memory();
      final settings = await SettingsStore.open(db);
      final access = _FolderAccess();
      final service = BackupService(db, settings, folderAccess: access);
      await settings.setString(SettingsKeys.backupFolder, 'iCloud Drive');
      await settings.setString(SettingsKeys.backupBookmark, 'alt');
      expect(await service.backupToFolder(force: true), isTrue);
      expect(access.written.single, ('alt', AppBackup.fileName, AppBackup.previousFileName));
      expect(settings.string(SettingsKeys.backupBookmark), 'neu');
      access.fails = true;
      expect(await service.backupToFolder(force: true), isFalse);
      expect(settings.string(SettingsKeys.backupLastError), 'Ordner nicht gefunden');
      await db.close();
    });

    test('Ordner: die vorige Sicherung bleibt erhalten', () async {
      final directory = Directory.systemTemp.createTempSync('coach-backup');
      final db = memory();
      final settings = await SettingsStore.open(db);
      final service = BackupService(db, settings);
      expect(await service.backupToFolder(), isFalse);
      await settings.setString(SettingsKeys.backupFolder, directory.path);
      final now = DateTime.utc(2026, 11, 13, 8);
      expect(await service.backupToFolder(now: now), isTrue);
      // Noch nicht fällig.
      expect(await service.backupToFolder(now: now.add(const Duration(hours: 1))), isFalse);
      expect(await service.backupToFolder(now: now.add(const Duration(hours: 21))), isTrue);
      expect(File('${directory.path}/${AppBackup.fileName}').existsSync(), isTrue);
      expect(File('${directory.path}/${AppBackup.previousFileName}').existsSync(), isTrue);
      expect(BackupService.shareFileName(DateTime(2026, 11, 13, 9)), 'IronLudi-Sicherung-2026-11-13.json');
      await db.close();
      directory.deleteSync(recursive: true);
    });
  });

  test('Speicher öffnet sich; misslingt das, läuft die App im Arbeitsspeicher', () async {
    final storage = await AppStorage.open(executor: NativeDatabase.memory(), secrets: InMemorySecretStore());
    expect(storage.isTemporary, isFalse);
    await storage.settings.setBool(SettingsKeys.showsEvidence, true);
    await storage.database.close();

    // Ordner, dessen „Elternordner“ eine Datei ist: auf jedem System unbeschreibbar (`/proc/…` gibt es unter Windows
    // nicht, dort ließe sich der Ordner anlegen).
    final blocker = File('${Directory.systemTemp.createTempSync('blocker').path}/datei')..writeAsStringSync('x');
    addTearDown(() => blocker.parent.deleteSync(recursive: true));
    final broken = await AppStorage.open(
      executor: NativeDatabase(File('${blocker.path}/coach.sqlite')),
      secrets: InMemorySecretStore(),
    );
    expect(broken.isTemporary, isTrue);
    await broken.settings.setBool(SettingsKeys.showsEvidence, true);
    expect(broken.settings.boolValue(SettingsKeys.showsEvidence), isTrue);
    await broken.database.close();
  });
}

final class _FolderAccess implements BackupFolderAccess {
  final written = <(String, String, String)>[];
  bool fails = false;

  @override
  Future<({String name, String bookmark})?> pick() async => null;

  @override
  Future<String?> write(
    List<int> bytes, {
    required String bookmark,
    required String name,
    required String previousName,
  }) async {
    if (fails) throw const BackupFolderError('Ordner nicht gefunden');
    AppBackup.decode(bytes);
    written.add((bookmark, name, previousName));
    return 'neu';
  }
}
