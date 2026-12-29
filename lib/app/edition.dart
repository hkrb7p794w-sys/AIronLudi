import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ausgabe dieses Builds (`--dart-define=EDITION=store`); ohne Angabe die private App.
final AppEdition buildEdition = AppEdition.build;

/// Ausgabe für Dienste und Screens; in Tests überschreibbar.
final editionProvider = Provider<AppEdition>((ref) => buildEdition);

final storeTestProvider = Provider<bool>((ref) => AppEdition.isStoreTest);
