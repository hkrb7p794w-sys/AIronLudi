import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';

import '../../data/repositories/meal_repository.dart';

/// Entwurf einer Mahlzeit, der im Editor geprüft und dann gespeichert wird.
final class MealDraft {
  MealDraft({
    this.record,
    required this.title,
    required this.category,
    required this.hint,
    required List<MealItem> items,
    this.date,
    this.photo,
    this.possiblyMissing = const [],
    this.recipes = const [],
    this.fromBasket = false,
  }) : id = newUuid(),
       // Eigene Kopien: ± im Editor darf weder das Rezept im Wochenplan noch einen Vorschlag verändern.
       items = [for (final item in items) item.copy()];

  final String id;

  /// Bearbeitete Mahlzeit; `null` = neue.
  final StoredMeal? record;
  String title;
  MealCategory category;
  String hint;
  List<MealItem> items;

  /// Zeitpunkt; `null` = gewählter Tag zur aktuellen Uhrzeit.
  DateTime? date;

  /// Foto der KI-Analyse (verkleinert), damit Ergänzungen dieselbe Mahlzeit sehen.
  Uint8List? photo;

  /// Oft übersehene Bestandteile laut KI („Bratöl“, „Soße“) zum Antippen.
  List<String> possiblyMissing;

  /// Eigene Rezepte unter den Positionen: Beim Speichern sinkt ihr Vorrat.
  final List<OwnRecipe> recipes;

  /// Aus „Erfassen“ zum Prüfen geöffnet: Abbrechen fragt nach, die Auswahl wäre sonst weg.
  final bool fromBasket;
}
