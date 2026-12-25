import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => L10n.language = AppLanguage.english);
  tearDown(() => L10n.language = AppLanguage.german);

  const from = CalendarDay(2026, 12, 1);
  const to = CalendarDay(2026, 12, 14);
  final input = CoachExportInput(
    profile: UserProfile(),
    schedule: WeekSchedule(),
    routines: const [],
    custom: const [],
    equipment: const {},
    metrics: const [],
    activities: const [],
    gym: const [],
    meals: const [],
    weights: const [],
  );
  final categories = ExportCategory.values.toSet();

  test('Prompts lesen sich englisch, Platzhalter sind gefüllt', () {
    for (final template in PromptLibrary.builtIn) {
      expect(template.label, isNot(matches(RegExp('[äöüß]'))));
      final text = PromptLibrary.filled(template, profile: UserProfile(), from: from, to: to);
      expect(text, isNot(anyOf(contains('{'), contains('Analysiere'), contains('Bewerte'))));
    }
    expect(PromptLibrary.rules, contains('Answer in English'));
  });

  test('Eigene Prompts bleiben, wie sie geschrieben sind', () {
    final own = PromptTemplate(title: 'Schlaf', text: 'Schlaf', categories: const [], days: 7);
    expect(own.label, 'Schlaf');
    expect(own.shownText, 'Schlaf');
  });

  test('Daten für die KI sind in beiden Sprachen gleich', () {
    final english = (
      DataExport.markdown(input, from: from, to: to, categories: categories),
      DataExport.json(input, from: from, to: to, categories: categories),
      DataExport.csv(input, from: from, to: to, categories: categories),
    );
    L10n.language = AppLanguage.german;
    expect(english.$1, DataExport.markdown(input, from: from, to: to, categories: categories));
    expect(english.$2, DataExport.json(input, from: from, to: to, categories: categories));
    expect(english.$3, DataExport.csv(input, from: from, to: to, categories: categories));
  });

  test('Mit Antwortformat bittet der Export um englische Antworten', () {
    final english = DataExport.markdown(input, from: from, to: to, categories: categories, withImportFormat: true);
    expect(english, startsWith(CoachExport.replyInEnglish));
    expect(CoachExport.markdown(input, from: from, to: to), startsWith(CoachExport.replyInEnglish));
    L10n.language = AppLanguage.german;
    final german = DataExport.markdown(input, from: from, to: to, categories: categories, withImportFormat: true);
    expect(english, '${CoachExport.replyInEnglish}\n\n$german');
  });

  test('Fehler beim Einlesen auf Englisch', () {
    expect(ImportError.invalidJSON.message, startsWith('The ironludi block'));
    expect(BikeWorkoutImport.problem(const []), isNull);
  });
}
