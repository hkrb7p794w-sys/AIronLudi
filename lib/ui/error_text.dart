import 'dart:async';

import 'package:coach_core/coach_core.dart';

import '../data/backup/backup_folder_access.dart';
import '../services/account/sso_sign_in.dart';
import '../services/ai/ai_client.dart';
import '../services/endurance/intervals_client.dart';
import '../services/fuel/fuel_weather_service.dart';
import '../services/garmin/garmin_connect_session.dart';
import '../services/gym/gym_book_reader.dart';
import '../services/health/health_source.dart';
import '../services/health/health_writer.dart';
import '../services/http/http_transport.dart';
import '../services/nutrition/open_food_facts_client.dart';
import '../services/routing/location_source.dart';
import '../services/routing/run_route_suggester.dart';
import '../services/routing/watch_export.dart';
import '../services/social/league_service.dart';
import '../services/store/app_store.dart';
import '../services/trainer/indoor_route_store.dart';
import '../services/whoop/whoop_service.dart';

String userErrorText(Object error, String fallback) => _knownText(error) ?? fallback;

String storedErrorText(String stored, String fallback) => _technicalText.hasMatch(stored) ? fallback : stored;

final _technicalText = RegExp('Exception|Error:|http');

String? _knownText(Object? error) => switch (error) {
  ParallelWaitError(:final Object? errors) => _parts(
    errors,
  ).whereType<AsyncError>().map((part) => _knownText(part.error)).nonNulls.firstOrNull,
  AIClientError(:final message) ||
  GarminAPIError(:final message) ||
  GarminConnectError(:final message) ||
  IntervalsError(:final message) ||
  WhoopError(:final message) ||
  SsoException(:final message) ||
  StoreException(:final message) ||
  HttpTransportException(:final message) ||
  FoodLookupError(:final message) ||
  LocationProblem(:final message) ||
  RunRouteNoStart(:final message) ||
  FuelWeatherProblem(:final message) ||
  WatchExportFailed(:final message) ||
  IndoorRouteDownloadException(:final message) ||
  LeagueInviteOtherServer(:final message) ||
  WorkoutWriterError(:final message) ||
  UserDirectoryError(:final message) ||
  BackupFailure(:final message) ||
  ImportError(:final message) ||
  GpxFormatException(:final message) ||
  ZwoFormatException(:final message) ||
  TerrainUnavailable(:final message) ||
  WatchPackageTooLarge(:final message) ||
  BackupFolderError(:final message) ||
  GymBookReadError(:final message) ||
  NoRouteFound(:final message) ||
  RoutingUnavailable(:final message) => message,
  HealthAccessDenied() || HealthNotEntitled() => '$error',
  _ => null,
};

Iterable<Object?> _parts(Object? errors) => switch (errors) {
  final Iterable<Object?> list => list,
  (final a, final b) => [a, b],
  (final a, final b, final c) => [a, b, c],
  (final a, final b, final c, final d) => [a, b, c, d],
  (final a, final b, final c, final d, final e) => [a, b, c, d, e],
  (final a, final b, final c, final d, final e, final f) => [a, b, c, d, e, f],
  (final a, final b, final c, final d, final e, final f, final g) => [a, b, c, d, e, f, g],
  (final a, final b, final c, final d, final e, final f, final g, final h) => [a, b, c, d, e, f, g, h],
  (final a, final b, final c, final d, final e, final f, final g, final h, final i) => [a, b, c, d, e, f, g, h, i],
  _ => const [],
};
