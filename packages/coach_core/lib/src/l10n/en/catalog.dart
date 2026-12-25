import 'common.dart';
import 'gym.dart';
import 'onboarding.dart';
import 'settings.dart';
import 'today.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{
  ...gymEnglish,
  ...todayEnglish,
  ...onboardingEnglish,
  ...commonEnglish,
  ...settingsEnglish,
};

/// Dieselben Texte je Datei, damit Tests doppelte Schlüssel finden.
const englishParts = [gymEnglish, todayEnglish, onboardingEnglish, commonEnglish, settingsEnglish];
