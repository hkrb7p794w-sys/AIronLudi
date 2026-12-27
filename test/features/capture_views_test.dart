// Erfassen: Foto und Text, Schnellzugriffe, Barcode und unbekanntes Produkt.
import 'dart:async';

import 'package:aironludi/features/nutrition/capture_views.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/services/speech/dictation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/dictation_test.dart' show FakeSpeech;

/// Öffnet [page] per Knopf und merkt sich das Ergebnis.
Future<List<Object?>> host(
  WidgetTester tester,
  Widget Function() page, {
  bool sheet = false,
  SpeechEngine? speech,
}) async {
  final results = <Object?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [if (speech != null) dictationProvider.overrideWith((ref) => Dictation(engine: speech))],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              sheet
                  ? await showModalBottomSheet<Object>(context: context, builder: (_) => page())
                  : await Navigator.of(context).push<Object>(MaterialPageRoute(builder: (_) => page())),
            ),
            child: const Text('öffnen'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('öffnen'));
  await tester.pumpAndSettle();
  return results;
}

final class _FakeCamera extends MobileScannerPlatform {
  final calls = <String>[];
  Completer<void>? starting;

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    calls.add('start');
    await starting?.future;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.unavailable,
      size: Size(100, 100),
    );
  }

  @override
  Future<void> stop() async => calls.add('stop');

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async => calls.add('dispose');
}

void main() {
  final photo = img.encodePng(img.Image(width: 2, height: 2));

  testWidgets('Analysieren erst mit Text oder Foto; Foto und Text gehen zusammen zurück', (tester) async {
    final results = await host(tester, () => CaptureScreen(pickPhoto: (_) async => photo));
    final analyze = find.widgetWithText(TextButton, 'Analysieren');
    expect(tester.widget<TextButton>(analyze).onPressed, isNull);
    await tester.tap(find.text('Foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto ausgewählt'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'ohne Soße');
    await tester.pump();
    await tester.tap(analyze);
    await tester.pumpAndSettle();
    final result = results.single! as CaptureAnalyze;
    expect((result.text, result.photo), ('ohne Soße', photo));
  });

  testWidgets('Barcode von Hand: Suchen erst mit gültiger Prüfziffer', (tester) async {
    final results = await host(tester, () => const BarcodeEntryScreen(showsScanner: false));
    expect(find.text('Kamera-Scan nicht verfügbar'), findsOneWidget);
    final search = find.widgetWithText(FilledButton, 'Suchen');
    await tester.enterText(find.byType(TextField), '4006381333932');
    await tester.pump();
    expect(tester.widget<FilledButton>(search).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '4006381333931');
    await tester.pump();
    await tester.tap(search);
    await tester.pumpAndSettle();
    expect(results, ['4006381333931']);
  });

  testWidgets('unbekanntes Produkt: Tabelle fotografieren oder selbst eintragen', (tester) async {
    var results = await host(
      tester,
      () => MissingBarcodeSheet(barcode: '4006381333931', pickPhoto: (_) async => photo),
      sheet: true,
    );
    expect(find.textContaining('4006381333931 ist bei Open Food Facts nicht bekannt'), findsOneWidget);
    await tester.tap(find.text('Foto der Tabelle wählen'));
    await tester.pumpAndSettle();
    expect(results, [photo]);

    results = await host(tester, () => const MissingBarcodeSheet(barcode: '4006381333931'), sheet: true);
    await tester.tap(find.text('Werte selbst eintragen'));
    await tester.pumpAndSettle();
    expect(results, [MissingBarcodeSheet.create]);
  });

  testWidgets('gewähltes Foto als Karte, „Entfernen“ nimmt es weg', (tester) async {
    await host(tester, () => CaptureScreen(pickPhoto: (_) async => photo));
    await tester.tap(find.text('Kamera'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectedPhotoCard), findsOneWidget);
    expect(find.textContaining('bis dahin gesichert'), findsOneWidget);
    await tester.tap(find.text('Entfernen'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectedPhotoCard), findsNothing);
  });

  testWidgets('Auswertung fehlgeschlagen: erneut versuchen, später automatisch, verwerfen', (tester) async {
    final results = await host(
      tester,
      () => AnalysisFailureSheet(message: 'Die KI ist gerade überlastet.', temporary: true, photo: photo),
      sheet: true,
    );
    expect(find.text('Auswertung fehlgeschlagen'), findsOneWidget);
    expect(find.textContaining('Dein Foto ist gespeichert'), findsOneWidget);
    await tester.tap(find.text('Später automatisch eintragen'));
    await tester.pumpAndSettle();
    expect(results.single, AnalysisFailureChoice.autoLog);

    // Nicht vorübergehend (KI erkennt nichts): nur erneut versuchen oder verwerfen.
    await tester.pumpWidget(const SizedBox());
    final again = await host(
      tester,
      () => const AnalysisFailureSheet(message: 'Die KI hat keine Lebensmittel erkannt.', temporary: false, text: 'x'),
      sheet: true,
    );
    expect(find.text('Später automatisch eintragen'), findsNothing);
    expect(find.textContaining('Deine Beschreibung ist gespeichert'), findsOneWidget);
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(again.single, AnalysisFailureChoice.retry);
  });

  Future<void> detect(WidgetTester tester, String code, BarcodeFormat format) async {
    tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
      BarcodeCapture(
        barcodes: [Barcode(rawValue: code, format: format)],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Scan: UPC-E wird zu UPC-A, UPC-A steht in den Formaten, Ungültiges zeigt einen Hinweis', (tester) async {
    final results = await host(tester, () => const BarcodeEntryScreen());
    final formats = tester.widget<MobileScanner>(find.byType(MobileScanner)).controller!.formats;
    expect(formats, contains(BarcodeFormat.upcA));
    await detect(tester, '4006381333932', BarcodeFormat.ean13);
    expect(find.textContaining('Code nicht lesbar'), findsOneWidget);
    expect(results, isEmpty);
    await detect(tester, '04963406', BarcodeFormat.upcE);
    expect(results, ['049000006346']);
  });

  testWidgets('getippt: acht Ziffern als UPC-E, Ungültiges zeigt einen Hinweis', (tester) async {
    final results = await host(tester, () => const BarcodeEntryScreen(showsScanner: false));
    await tester.enterText(find.byType(TextField), '04963407');
    await tester.pump(const Duration(milliseconds: 1600));
    expect(find.textContaining('Kein gültiger Barcode'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '04963406');
    await tester.pump();
    expect(find.textContaining('Kein gültiger Barcode'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Suchen'));
    await tester.pumpAndSettle();
    expect(results, ['049000006346']);
  });

  testWidgets('Scanner-Controller bleibt über Neuaufbau gleich und wird mit der Seite entsorgt', (tester) async {
    await host(tester, () => const BarcodeEntryScreen());
    MobileScannerController current() => tester.widget<MobileScanner>(find.byType(MobileScanner)).controller!;
    final first = current();
    await tester.enterText(find.byType(TextField), '123');
    await tester.pump();
    expect(current(), same(first));
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(() => first.addListener(() {}), throwsFlutterError);
  });

  testWidgets('Seite schließen beendet das Mikrofon', (tester) async {
    final speech = FakeSpeech();
    await host(tester, () => const CaptureScreen(), speech: speech);
    await tester.tap(find.text('Sprechen'));
    await tester.pumpAndSettle();
    expect(speech.stopped, 0);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(speech.stopped, 1);
  });

  testWidgets('getippt: 13 Stellen melden sofort, 8 bis 12 erst nach einer Tippause', (tester) async {
    await host(tester, () => const BarcodeEntryScreen(showsScanner: false));
    final hint = find.textContaining('Kein gültiger Barcode');
    await tester.enterText(find.byType(TextField), '400638133');
    await tester.pump();
    expect(hint, findsNothing);
    await tester.pump(const Duration(milliseconds: 1400));
    expect(hint, findsNothing);
    await tester.pump(const Duration(milliseconds: 200));
    expect(hint, findsOneWidget);
    await tester.enterText(find.byType(TextField), '4006381333');
    await tester.pump();
    expect(hint, findsNothing);
    await tester.enterText(find.byType(TextField), '4006381333932');
    await tester.pump();
    expect(hint, findsOneWidget);
  });

  testWidgets('App-Wechsel hält die Kamera an und startet sie wieder, Schließen gibt sie frei', (tester) async {
    final original = MobileScannerPlatform.instance;
    final camera = _FakeCamera();
    MobileScannerPlatform.instance = camera;
    addTearDown(() => MobileScannerPlatform.instance = original);
    await host(tester, () => const BarcodeEntryScreen());
    Future<void> lifecycle(AppLifecycleState state) async {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pumpAndSettle();
    }

    await lifecycle(AppLifecycleState.inactive);
    camera.starting = Completer<void>();
    await lifecycle(AppLifecycleState.resumed);
    await lifecycle(AppLifecycleState.inactive);
    await lifecycle(AppLifecycleState.resumed);
    camera.starting!.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(camera.calls, ['start', 'stop', 'start', 'dispose']);
  });
}
