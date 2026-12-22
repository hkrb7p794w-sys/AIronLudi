import 'dart:io';

import 'package:aironludi/data/db/database.dart';
import 'package:aironludi/data/settings/settings_store.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Schreiben wartet, solange Hintergrundabruf oder Siri dieselbe Datei beschreiben', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final folder = Directory.systemTemp.createTempSync('gleichzeitig');
    CoachDatabase open() => CoachDatabase(
      NativeDatabase.createInBackground(
        File(p.join(folder.path, 'c.sqlite')),
        setup: CoachDatabase.configureConnection,
      ),
    );
    final (app, background) = (open(), open());
    final settings = await SettingsStore.open(app);
    final other = await SettingsStore.open(background);
    final running = background.transaction(() async {
      await other.setString('hintergrund', '1');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await settings.setString('app', '2');
    await running;
    final read = await SettingsStore.open(background);
    expect((read.string('app'), read.string('hintergrund')), ('2', '1'));
    await app.close();
    await background.close();
    folder.deleteSync(recursive: true);
  });
}
