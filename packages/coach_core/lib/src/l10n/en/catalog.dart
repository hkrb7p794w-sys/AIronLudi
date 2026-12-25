import 'activities.dart';
import 'common.dart';
import 'gym.dart';
import 'health.dart';
import 'nutrition.dart';
import 'onboarding.dart';
import 'record.dart';
import 'settings.dart';
import 'today.dart';
import 'training.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{
  ...trainingEnglish,
  ...healthEnglish,
  ...activitiesEnglish,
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
  trainingEnglish,
  healthEnglish,
  activitiesEnglish,
  nutritionEnglish,
  recordEnglish,
  gymEnglish,
  todayEnglish,
  onboardingEnglish,
  commonEnglish,
  settingsEnglish,
];
