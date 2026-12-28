import 'package:aironludi/data/backup/backup_folder_access.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('aironludi/files');

  void answer(String code, String message) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: code, message: message),
    );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
  }

  Matcher says(String message) => throwsA(isA<BackupFolderError>().having((e) => e.message, 'message', message));

  test('Ordnerwahl gerade nicht möglich: die Meldung des Geräts erscheint', () async {
    answer('busy', 'Die Auswahl ist gerade nicht möglich.');
    await expectLater(const IosBackupFolderAccess().pick(), says('Die Auswahl ist gerade nicht möglich.'));
  });

  test('Schreibfehler: Satz mit nächstem Schritt, auch bei vollem Speicher richtig', () async {
    answer('write', 'NSCocoaErrorDomain 640');
    await expectLater(
      const IosBackupFolderAccess().write([1], bookmark: 'b', name: 'a.json', previousName: 'v.json'),
      says('Der Ordner ließ sich nicht beschreiben. Prüfe den freien Speicher oder wähle den Ordner neu.'),
    );
  });
}
