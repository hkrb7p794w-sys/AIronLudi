import 'dart:async';

import 'package:flutter/services.dart';

/// Datei, die die App von außen bekommen hat („Öffnen in“, „Teilen › AIronLudi“): Kopie im Temp-Ordner der App und
/// der Name, den sie beim Absender hatte.
typedef IncomingFile = ({String path, String name});

/// Dateien von außen über den Kanal `aironludi/files` (iOS: `FileBridge` in `AppDelegate.swift`, Android:
/// `IncomingFiles.kt`). Die native Seite kopiert jede Datei in den Temp-Ordner und hält sie bereit, bis Dart sie mit
/// [take] abholt – so geht auch nichts verloren, was vor dem Start von Dart ankommt. [arrivals] meldet neue Dateien,
/// während die App läuft. Ohne native Gegenseite (Tests) kommen keine Dateien.
abstract interface class IncomingFiles {
  Stream<void> get arrivals;

  /// Wartende Dateien abholen; danach gehören die Kopien Dart (nach dem Lesen löschen).
  Future<List<IncomingFile>> take();
}

final class ChannelIncomingFiles implements IncomingFiles {
  ChannelIncomingFiles({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('aironludi/files') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'arrived' && !_arrivals.isClosed) _arrivals.add(null);
    });
  }

  final MethodChannel _channel;
  final _arrivals = StreamController<void>.broadcast();

  @override
  Stream<void> get arrivals => _arrivals.stream;

  @override
  Future<List<IncomingFile>> take() async {
    final List<Object?> items;
    try {
      items = await _channel.invokeListMethod<Object?>('take') ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
    return [
      for (final item in items)
        if (item case {'path': final String path, 'name': final String name} when path.isNotEmpty)
          (path: path, name: name.isEmpty ? 'strecke.gpx' : name),
    ];
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_arrivals.close());
  }
}

/// Für Tests: Dateien von Hand bereitlegen und [arrive] melden.
final class FakeIncomingFiles implements IncomingFiles {
  final _arrivals = StreamController<void>.broadcast();
  final waiting = <IncomingFile>[];

  /// Wie oft [take] gefragt wurde.
  var takes = 0;

  @override
  Stream<void> get arrivals => _arrivals.stream;

  void arrive(IncomingFile file) {
    waiting.add(file);
    _arrivals.add(null);
  }

  @override
  Future<List<IncomingFile>> take() async {
    takes++;
    final files = [...waiting];
    waiting.clear();
    return files;
  }
}
