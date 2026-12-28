@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<String> ready(Object health) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final folder = await Directory.systemTemp.createTemp('store_ready');
  server.listen((request) {
    request.response
      ..statusCode = request.uri.path == '/v1/health' ? 200 : 404
      ..write(jsonEncode(health))
      ..close();
  });
  try {
    final store = await Directory(p.join(folder.path, 'store')).create();
    await File(p.join('store', 'ready.sh')).copy(p.join(store.path, 'ready.sh'));
    await File(p.join(store.path, 'store.json')).writeAsString(
      jsonEncode({
        'APP_NAME': 'Probe',
        'APP_ID': 'x.y',
        'TERMS_URL': 't',
        'PRIVACY_URL': 'p',
        'SSO_SERVER': 'http://127.0.0.1:${server.port}/',
      }),
    );
    final result = await Process.run(
      'bash',
      ['store/ready.sh'],
      workingDirectory: folder.path,
      environment: {'no_proxy': '127.0.0.1'},
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return result.stdout as String;
  } finally {
    await server.close(force: true);
    await folder.delete(recursive: true);
  }
}

Map<String, Object> released({required bool route}) => {
  'maps': {
    'store': {'route': route},
  },
};

void main() {
  test('store/ready.sh warnt ohne freigegebene Routenberechnung, bricht aber nicht ab', () async {
    final missing = await ready(released(route: false));
    expect(missing, contains('::warning::Keine freigegebene Routenberechnung'));
    expect(missing, contains('Bereit: Probe'));
    expect(await ready({'ok': true}), contains('::warning::Der Server hat nicht gemeldet'));
    expect(await ready(released(route: true)), 'Bereit: Probe (x.y)\n');
  });

  test('Der Store-Eintrag verspricht keine Routenplanung', () {
    expect(File(p.join('store', 'listing', 'de.md')).readAsStringSync(), isNot(contains('Routen planen')));
    expect(File(p.join('store', 'listing', 'en.md')).readAsStringSync(), isNot(contains('Plan routes')));
  });
}
