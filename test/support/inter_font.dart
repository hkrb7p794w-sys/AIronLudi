import 'dart:io';

import 'package:flutter/services.dart';

/// Lädt Inter als Ersatz der Prüfschrift. Deren Blöcke verfälschen Messungen: Bei `textContrastGuideline` kann der
/// weichgezeichnete Blockrand auf einem Verlauf als „Hintergrund“ zählen.
Future<void> loadInter() async {
  final weights = [
    for (final w in [400, 500, 600, 700]) File('test/screenshots/fonts/Inter-$w.ttf').readAsBytesSync(),
  ];
  for (final family in ['Roboto', 'Inter', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final bytes in weights) {
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}
