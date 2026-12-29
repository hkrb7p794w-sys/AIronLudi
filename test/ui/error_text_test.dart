import 'dart:io';

import 'package:aironludi/data/backup/backup_folder_access.dart';
import 'package:aironludi/services/account/sso_sign_in.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:aironludi/services/endurance/intervals_client.dart';
import 'package:aironludi/services/fuel/fuel_weather_service.dart';
import 'package:aironludi/services/garmin/garmin_connect_session.dart';
import 'package:aironludi/services/gym/gym_book_reader.dart';
import 'package:aironludi/services/health/health_source.dart';
import 'package:aironludi/services/health/health_writer.dart';
import 'package:aironludi/services/http/http_transport.dart';
import 'package:aironludi/services/nutrition/open_food_facts_client.dart';
import 'package:aironludi/services/routing/location_source.dart';
import 'package:aironludi/services/routing/run_route_suggester.dart';
import 'package:aironludi/services/routing/watch_export.dart';
import 'package:aironludi/services/social/league_service.dart';
import 'package:aironludi/services/store/app_store.dart';
import 'package:aironludi/services/trainer/indoor_route_store.dart';
import 'package:aironludi/services/whoop/whoop_service.dart';
import 'package:aironludi/ui/error_text.dart';
import 'package:coach_core/coach_core.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/common.dart';

const _fallback = 'Ersatztext';

void main() {
  test('Rohe Ausnahmen ergeben den Ersatztext', () {
    for (final error in [
      SqliteException(extendedResultCode: 1, message: 'no such table', causingStatement: 'SELECT * FROM meals'),
      const SocketException('Failed host lookup: coach-ai.example.dev'),
      const FileSystemException('Cannot open', '/data/user/0/privat.txt'),
      StateError('kaputt'),
      SqliteException(
        extendedResultCode: 19,
        message: 'UNIQUE constraint failed',
        causingStatement: 'INSERT INTO meals VALUES (?)',
        parametersToStatement: ['Privatwert'],
      ),
    ]) {
      expect(userErrorText(error, _fallback), _fallback, reason: '${error.runtimeType}');
    }
  });

  test('bekannte Fehler behalten ihren Text', () {
    final known = <Object, String>{
      AIClientError.signedOut: AIClientError.signedOut.message,
      const AIClientError.http(503, 'Die KI ist überlastet.'): 'Die KI ist überlastet.',
      const AIClientError.network('Keine Verbindung.'): 'Netzwerkfehler: Keine Verbindung.',
      const AIClientError.disabled('KI aus.'): 'KI aus.',
      GarminAPIError.rateLimited: GarminAPIError.rateLimited.message,
      GarminConnectError.needsLogin: GarminConnectError.needsLogin.message,
      const IntervalsError('A'): 'A',
      const WhoopError('B'): 'B',
      const SsoException('C'): 'C',
      const StoreException('D'): 'D',
      const HttpTransportException('E'): 'E',
      FoodLookupError.notFound: FoodLookupError.notFound.message,
      const LocationProblem('F'): 'F',
      const RunRouteNoStart('G'): 'G',
      const FuelWeatherProblem('H'): 'H',
      const WatchExportFailed('I'): 'I',
      const IndoorRouteDownloadException('J'): 'J',
      const LeagueInviteOtherServer(): const LeagueInviteOtherServer().message,
      WorkoutWriterError.unavailable: WorkoutWriterError.unavailable.message,
      const UserDirectoryError('K'): 'K',
      const BackupUnreadable(): const BackupUnreadable().message,
      ImportError.noBlock: ImportError.noBlock.message,
      const GpxFormatException('L'): 'L',
      const ZwoFormatException('M'): 'M',
      const TerrainUnavailable('N'): 'N',
      const WatchPackageTooLarge('O'): 'O',
      const BackupFolderError('Ordner weg.'): 'Ordner weg.',
      const GymBookOpenError('/data/privat.sqlite'): 'Die Datei ließ sich nicht öffnen. Ist es ein GymBook-Backup?',
      const GymBookQueryError('no such table: ZEXERCISE'): 'Die Datei enthält kein GymBook-Protokoll.',
      const RoutingUnavailable('Router gestört.'): 'Router gestört.',
      const NoRouteFound('Kein Weg gefunden.'): 'Kein Weg gefunden.',
      const AIClientError.http(429, 'Das KI-Kontingent ist gerade ausgeschöpft.'):
          'Das KI-Kontingent ist gerade ausgeschöpft.',
      const HealthAccessDenied(): '${const HealthAccessDenied()}',
      const HealthNotEntitled(): '${const HealthNotEntitled()}',
    };
    for (final MapEntry(key: error, value: text) in known.entries) {
      expect(userErrorText(error, _fallback), text, reason: '${error.runtimeType}');
    }
  });

  test('ParallelWaitError: bekannter Fehler darin zählt, sonst der Ersatztext', () async {
    Future<Object> caught(Future<Object?> waiting) async {
      try {
        await waiting;
      } on Object catch (error) {
        return error;
      }
      fail('kein Fehler');
    }

    Future<int> ok() async => 1;
    Future<int> broken(Object error) async => throw error;

    final record = await caught((ok(), broken(const WhoopError('WHOOP weg'))).wait);
    expect(userErrorText(record, _fallback), 'WHOOP weg');
    final four = await caught((ok(), ok(), ok(), broken(const IntervalsError('spät'))).wait);
    expect(userErrorText(four, _fallback), 'spät');
    final list = await caught([broken(StateError('roh')), broken(const SsoException('Anmeldung'))].wait);
    expect(userErrorText(list, _fallback), 'Anmeldung');
    final raw = await caught((broken(StateError('roh')), ok()).wait);
    expect(userErrorText(raw, _fallback), _fallback);
  });

  test('Netzwerkfehler ohne Zeitüberschreitung nennt weder Rohtext noch Adresse', () async {
    final transport = DioTransport(dio: Dio()..httpClientAdapter = _FailingAdapter());
    await expectLater(
      transport.send(HttpRequest(method: 'GET', url: Uri.parse('https://coach-ai.example.dev'))),
      throwsA(isA<HttpTransportException>().having((e) => e.message, 'message', 'Unbekannter Netzwerkfehler.')),
    );
  });

  test('früher gespeicherter Rohtext wird durch den allgemeinen Satz ersetzt', () {
    for (final raw in [
      'SqliteException(1): no such table',
      'PlatformException(write, …)',
      'FormatError: unexpected',
      'ClientException: http://example.com',
    ]) {
      expect(storedErrorText(raw, 'Satz.'), 'Satz.', reason: raw);
    }
    expect(storedErrorText('Keine Verbindung zum Server.', 'Satz.'), 'Keine Verbindung zum Server.');
  });
}

final class _FailingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<List<int>>? requestStream, Future<void>? cancelFuture) =>
      throw const SocketException('Connection reset, host = coach-ai.example.dev');

  @override
  void close({bool force = false}) {}
}
