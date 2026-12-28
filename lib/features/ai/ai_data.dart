import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../data/storage.dart';
import '../../services/providers.dart';
import 'ai_controller.dart';

/// Lädt Tageswerte, Aktivitäten, Mahlzeiten, Krafteinheiten und Gewichte für Regeln, Chat und Analyse.
Future<AIData> loadAIData(WidgetRef ref) => loadAIDataWith(ref.read);

/// Wie [loadAIData], aber mit beliebigem `read` (z. B. `Ref.read` für die Wochenanalyse ohne Bildschirm).
Future<AIData> loadAIDataWith(T Function<T>(ProviderListenable<T> provider) read) async {
  final model = read(appModelProvider);
  final results = await (
    read(metricsRepositoryProvider).all(),
    read(activityRepositoryProvider).all(),
    read(mealRepositoryProvider).all(),
    read(gymRepositoryProvider).all(),
  ).wait;
  final metrics = [...results.$1]..sort((a, b) => a.day.compareTo(b.day));
  return (
    metrics: metrics,
    activities: results.$2,
    meals: results.$3,
    gym: [for (final record in results.$4) record.session],
    weights: model.allWeights,
  );
}
