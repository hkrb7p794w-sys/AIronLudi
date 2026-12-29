import 'dart:io';

import 'package:aironludi/app/user_providers.dart';
import 'package:aironludi/app/user_session.dart';
import 'package:aironludi/data/secure/secret_store.dart';
import 'package:aironludi/data/settings/preferences.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:aironludi/data/storage.dart';
import 'package:aironludi/data/users/user_storage.dart';
import 'package:aironludi/features/settings/backup_screen.dart';
import 'package:aironludi/features/settings/demo_section.dart';
import 'package:coach_core/coach_core.dart';
import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final class _Picker extends FilePickerPlatform {
  _Picker(this.file);

  final PlatformFile file;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [file];
}

final class _Picked extends PlatformFile {
  _Picked(this.uri);

  @override
  final Uri uri;

  @override
  String get name => 'sicherung.json';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<ProviderContainer> pump(WidgetTester tester, {bool demo = false, UserSession? session}) async {
    final container = (await tester.runAsync(() async {
      SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
      final preferences = await SharedPreferencesWithCache.create(
        cacheOptions: const SharedPreferencesWithCacheOptions(),
      );
      final storage = await AppStorage.open(executor: NativeDatabase.memory(), secrets: InMemorySecretStore());
      if (demo) await storage.settings.setBool(SettingsKeys.demo, true);
      return ProviderContainer(
        overrides: [
          preferencesProvider.overrideWithValue(preferences),
          appStorageProvider.overrideWithValue(storage),
          userSessionProvider.overrideWithValue(session),
        ],
      );
    }))!;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: BackupScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('in der Demo gesperrt: ein Satz und „Demo beenden“ statt Sichern und Einspielen', (tester) async {
    final session = UserSession(
      directory: UserDirectory.initial(),
      store: UserDirectoryStore(null),
      open: (_, _) async => throw UnimplementedError(),
      folders: (documents: null, support: null, cache: null),
    );
    await pump(tester, demo: true, session: session);

    expect(find.textContaining('In der Demo sind Sichern und Einspielen gesperrt'), findsOneWidget);
    expect(find.byType(LeaveDemoTile), findsOneWidget);
    expect(find.text('Demo beenden'), findsOneWidget);
    expect(find.text('Sicherung erstellen'), findsNothing);
    expect(find.text('Sicherung einspielen'), findsNothing);
    expect(find.text('Ordner wählen'), findsNothing);
  });

  testWidgets('lesbare, aber falsche Datei: sagt, dass es keine Sicherung ist', (tester) async {
    final folder = Directory.systemTemp.createTempSync('backup');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/sicherung.json')..writeAsStringSync('kein JSON');
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    FilePickerPlatform.instance = _Picker(_Picked(file.uri));
    await pump(tester);

    await tester.scrollUntilVisible(find.text('Sicherung einspielen'), 200);
    await tester.runAsync(() async {
      await tester.tap(find.text('Sicherung einspielen'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(find.textContaining('keine IronLudi-Sicherung'), findsOneWidget);
  });

  testWidgets('Datenbankfehler beim Sichern: Satz statt SQL', (tester) async {
    final container = await pump(tester);
    await tester.runAsync(() => container.read(databaseProvider).customStatement('DROP TABLE meal_records'));

    await tester.scrollUntilVisible(find.text('Sicherung erstellen'), 200);
    await tester.runAsync(() async {
      await tester.tap(find.text('Sicherung erstellen'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('Sicherung konnte nicht erstellt werden: Bitte versuche es noch einmal.'), findsOneWidget);
    expect(find.textContaining(RegExp('SqliteException|SELECT|meal_records')), findsNothing);
  });

  for (final (name, uri) in [
    ('fehlt', Uri.file('${Directory.systemTemp.path}/gibt-es-nicht/sicherung.json')),
    ('hat keinen lokalen Pfad', Uri.parse('content://anbieter/sicherung.json')),
  ]) {
    testWidgets('Datei $name: verständliche Meldung statt nichts', (tester) async {
      final previous = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = previous);
      FilePickerPlatform.instance = _Picker(_Picked(uri));
      await pump(tester);

      await tester.scrollUntilVisible(find.text('Sicherung einspielen'), 200);
      await tester.runAsync(() async {
        await tester.tap(find.text('Sicherung einspielen'));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('Die Datei ließ sich nicht lesen'), findsOneWidget);
    });
  }
}
