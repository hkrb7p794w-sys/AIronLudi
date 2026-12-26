import 'account.dart';
import 'activities.dart';
import 'ai.dart';
import 'body.dart';
import 'coach.dart';
import 'common.dart';
import 'companion.dart';
import 'endurance.dart';
import 'exercise_names.dart';
import 'exercise_steps_a.dart';
import 'exercise_steps_b.dart';
import 'fuel.dart';
import 'guide_units.dart';
import 'gym.dart';
import 'health.dart';
import 'indoor.dart';
import 'mobility.dart';
import 'native.dart';
import 'nutrition.dart';
import 'onboarding.dart';
import 'plan.dart';
import 'profile.dart';
import 'recipes.dart';
import 'record.dart';
import 'reports.dart';
import 'routes.dart';
import 'services.dart';
import 'settings.dart';
import 'short.dart';
import 'sources.dart';
import 'today.dart';
import 'trainer.dart';
import 'training.dart';
import 'trophies.dart';
import 'worker.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{
  ...nativeEnglish,
  ...shortEnglish,
  ...workerEnglish,
  ...reportsEnglish,
  ...sourcesEnglish,
  ...trainerEnglish,
  ...mobilityEnglish,
  ...exerciseStepsBEnglish,
  ...exerciseStepsAEnglish,
  ...exerciseNamesEnglish,
  ...guideUnitsEnglish,
  ...aiEnglish,
  ...coachEnglish,
  ...bodyEnglish,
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
  ...trophiesEnglish,
  ...onboardingEnglish,
  ...commonEnglish,
  ...settingsEnglish,
};

/// Dieselben Texte je Datei, damit Tests doppelte Schlüssel finden.
const englishParts = [
  nativeEnglish,
  shortEnglish,
  trophiesEnglish,
  workerEnglish,
  reportsEnglish,
  sourcesEnglish,
  trainerEnglish,
  mobilityEnglish,
  exerciseStepsBEnglish,
  exerciseStepsAEnglish,
  exerciseNamesEnglish,
  guideUnitsEnglish,
  aiEnglish,
  coachEnglish,
  bodyEnglish,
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
