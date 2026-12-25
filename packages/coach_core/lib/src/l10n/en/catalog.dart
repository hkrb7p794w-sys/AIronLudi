import 'common.dart';
import 'settings.dart';

/// Alle englischen Texte; eine Datei je Bereich.
const englishCatalog = <String, String>{...commonEnglish, ...settingsEnglish};

/// Dieselben Texte je Datei, damit Tests doppelte Schlüssel finden.
const englishParts = [commonEnglish, settingsEnglish];
