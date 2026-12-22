import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  test('Endungen eines Trainingsplans', () {
    for (final name in ['Trainingsplan-ab-2026-12-21.txt', 'plan.MD', 'plan.markdown', 'antwort.json', 'ohne-endung']) {
      expect(PlanFile.isPlanFile(name), isTrue, reason: name);
    }
    for (final name in ['strecke.gpx', 'paket.zip', 'workout.zwo', 'bild.jpg']) {
      expect(PlanFile.isPlanFile(name), isFalse, reason: name);
    }
  });

  test('Text ohne BOM, Zeilenenden vereinheitlicht, kaputte Bytes ersetzt', () {
    final bytes = [...utf8.encode('\uFEFFZeile 1\r\nZeile 2\rÜbung'), 0xFF];
    expect(PlanFile.decode(bytes), 'Zeile 1\nZeile 2\nÜbung\uFFFD');
  });
}
