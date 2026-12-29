import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Sicherungsordner auf dem iPhone. iOS erlaubt einer App den Zugriff auf einen fremden Ordner (iCloud Drive, „Auf
/// meinem iPhone“) nur über ein gespeichertes Lesezeichen; ein Pfad allein gilt nicht einmal bis zum nächsten Start.
/// Native Seite: `FileBridge` in `AppDelegate.swift` (Kanal `aironludi/files`).
abstract interface class BackupFolderAccess {
  /// Ordner wählen lassen; `null` = abgebrochen.
  Future<({String name, String bookmark})?> pick();

  /// Schreibt [bytes] als [name] in den Ordner; die bisherige Datei bleibt als [previousName]. Liefert ein erneuertes
  /// Lesezeichen, wenn iOS das alte für veraltet hält.
  Future<String?> write(
    List<int> bytes, {
    required String bookmark,
    required String name,
    required String previousName,
  });
}

final class IosBackupFolderAccess implements BackupFolderAccess {
  const IosBackupFolderAccess();

  static const _channel = MethodChannel('aironludi/files');

  @override
  Future<({String name, String bookmark})?> pick() async {
    final Map<String, String>? result;
    try {
      result = await _channel.invokeMapMethod<String, String>('pickBackupFolder');
    } on PlatformException catch (error) {
      if (error.code != 'busy') rethrow;
      throw BackupFolderError(error.message ?? tr('Die Auswahl ist gerade nicht möglich.'));
    }
    final name = result?['name'];
    final bookmark = result?['bookmark'];
    return name == null || bookmark == null ? null : (name: name, bookmark: bookmark);
  }

  @override
  Future<String?> write(
    List<int> bytes, {
    required String bookmark,
    required String name,
    required String previousName,
  }) async {
    final folder = await Directory.systemTemp.createTemp('sicherung');
    try {
      final file = File(p.join(folder.path, name));
      await file.writeAsBytes(bytes, flush: true);
      return await _channel.invokeMethod<String>('writeBackup', {
        'bookmark': bookmark,
        'source': file.path,
        'name': name,
        'previousName': previousName,
      });
    } on PlatformException {
      throw BackupFolderError(
        tr('Der Ordner ließ sich nicht beschreiben. Prüfe den freien Speicher oder wähle den Ordner neu.'),
      );
    } finally {
      await folder.delete(recursive: true);
    }
  }
}

final class BackupFolderError implements Exception {
  const BackupFolderError(this.message);

  final String message;

  @override
  String toString() => message;
}
