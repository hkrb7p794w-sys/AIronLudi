import 'dart:async';

import 'package:coach_core/coach_core.dart';

/// Tests lesen die deutschen Texte; das Testgerät meldet Englisch. Englische Läufe: `--dart-define=ENGLISH=true`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AppLanguage.offersEnglish = const bool.fromEnvironment('ENGLISH');
  await testMain();
}
