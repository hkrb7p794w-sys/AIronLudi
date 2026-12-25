import 'common.dart';
import 'gym.dart';
import 'nutrition.dart';
import 'onboarding.dart';
import 'record.dart';
import 'settings.dart';
import 'today.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{
  ...nutritionEnglish,
  ...recordEnglish,
  ...gymEnglish,
  ...todayEnglish,
  ...onboardingEnglish,
  ...commonEnglish,
  ...settingsEnglish,
};

/// Dieselben Texte je Datei, damit Tests doppelte Schlüssel finden.
const englishParts = [
  nutritionEnglish,
  recordEnglish,
  gymEnglish,
  todayEnglish,
  onboardingEnglish,
  commonEnglish,
  settingsEnglish,
];
