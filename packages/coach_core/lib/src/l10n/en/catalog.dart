import 'account.dart';
import 'activities.dart';
import 'ai.dart';
import 'coach.dart';
import 'common.dart';
import 'companion.dart';
import 'endurance.dart';
import 'fuel.dart';
import 'guide_units.dart';
import 'gym.dart';
import 'health.dart';
import 'indoor.dart';
import 'nutrition.dart';
import 'onboarding.dart';
import 'plan.dart';
import 'profile.dart';
import 'recipes.dart';
import 'record.dart';
import 'routes.dart';
import 'services.dart';
import 'settings.dart';
import 'today.dart';
import 'training.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{
  ...guideUnitsEnglish,
  ...aiEnglish,
  ...coachEnglish,
  ...companionEnglish,
  ...profileEnglish,
  ...servicesEnglish,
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
  guideUnitsEnglish,
  aiEnglish,
  coachEnglish,
  companionEnglish,
  profileEnglish,
  servicesEnglish,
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
