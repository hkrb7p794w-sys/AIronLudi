import 'account.dart';
import 'activities.dart';
import 'common.dart';
import 'endurance.dart';
import 'fuel.dart';
import 'gym.dart';
import 'health.dart';
import 'indoor.dart';
import 'nutrition.dart';
import 'onboarding.dart';
import 'plan.dart';
import 'recipes.dart';
import 'record.dart';
import 'routes.dart';
import 'settings.dart';
import 'today.dart';
import 'training.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{
  ...accountEnglish,
  ...indoorEnglish,
  ...routesEnglish,
  ...recipesEnglish,
  ...fuelEnglish,
  ...enduranceEnglish,
  ...planEnglish,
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
  accountEnglish,
  indoorEnglish,
  routesEnglish,
  recipesEnglish,
  fuelEnglish,
  enduranceEnglish,
  planEnglish,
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
