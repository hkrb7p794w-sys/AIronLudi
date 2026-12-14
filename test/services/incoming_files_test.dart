import 'package:aironludi/services/files/incoming_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('aironludi/files');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('take: Pfad und Name von der nativen Seite, Unbrauchbares fällt weg', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'take');
      return [
        {'path': '/tmp/incoming/a/strecke.gpx', 'name': 'strecke.gpx'},
        {'path': '/tmp/incoming/b/x', 'name': ''},
        {'path': '', 'name': 'leer.gpx'},
        {'name': 'ohne-pfad.gpx'},
        'kaputt',
      ];
    });
    final files = ChannelIncomingFiles();
    addTearDown(files.dispose);
    expect(await files.take(), [
      (path: '/tmp/incoming/a/strecke.gpx', name: 'strecke.gpx'),
      (path: '/tmp/incoming/b/x', name: 'strecke.gpx'),
    ]);
  });

  test('ohne native Gegenseite oder bei Fehlern: keine Dateien', () async {
    final files = ChannelIncomingFiles();
    addTearDown(files.dispose);
    expect(await files.take(), isEmpty);
    messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: 'io'));
    expect(await files.take(), isEmpty);
  });

  test('„arrived“ von der nativen Seite meldet neue Dateien', () async {
    final files = ChannelIncomingFiles();
    addTearDown(files.dispose);
    var arrivals = 0;
    final subscription = files.arrivals.listen((_) => arrivals++);
    addTearDown(subscription.cancel);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('arrived')),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(arrivals, 1);
  });
}
