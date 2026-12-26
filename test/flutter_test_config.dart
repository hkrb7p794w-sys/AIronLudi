import 'dart:async';

import 'package:aironludi/app/language.dart';
import 'package:coach_core/coach_core.dart';

/// Tests lesen die deutschen Texte; das Testgerät meldet Englisch (USA). Englische Läufe: `--dart-define=ENGLISH=true`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguage.offersEnglish = const bool.fromEnvironment('ENGLISH');
  readsDeviceCountry = false;
  await testMain();
}
