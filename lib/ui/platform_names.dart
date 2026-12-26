import 'dart:io';

import 'package:coach_core/coach_core.dart' show ActivitySource, tr;

/// Name des Gesundheitsspeichers des Telefons: Health Connect unter Android, Apple Health auf dem iPhone. Texte
/// nennen so nie eine Plattform, die das Gerät gar nicht hat.
String get healthStoreName =>
    healthStoreNameOverride ?? (Platform.isAndroid ? tr('Health Connect') : tr('Apple Health'));

/// Herkunft einer Aktivität zum Anzeigen, mit dem Namen des Gesundheitsspeichers dieses Telefons.
String activitySourceName(ActivitySource source) => source == ActivitySource.health ? healthStoreName : source.label;

/// Für Tests.
String? healthStoreNameOverride;
