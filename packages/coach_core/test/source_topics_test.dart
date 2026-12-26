import 'package:coach_core/coach_core.dart';
import 'package:test/test.dart';

void main() {
  test('Jede Regel steht in genau einem Thema, jede Studie kommt vor', () {
    for (final rule in Evidence.rules) {
      expect(SourceTopics.all.where((topic) => topic.covers(rule)), hasLength(1), reason: rule.id);
    }
    final shown = {
      for (final topic in SourceTopics.all)
        for (final entry in topic.entries) ...entry.studyIDs,
    };
    expect(shown, {...Evidence.studiesByID.keys, ...SourceTopics.extraStudies.keys});
  });

  test('Jeder Eintrag hat bekannte Studien mit gültigem Link und eine englische Überschrift', () {
    for (final topic in SourceTopics.all) {
      for (final entry in topic.entries) {
        expect(entry.studies, hasLength(entry.studyIDs.length), reason: entry.title);
        expect(entry.studies, isNotEmpty, reason: entry.title);
        expect(englishCatalog, contains(entry.title));
        for (final study in entry.studies) {
          expect(study.url.scheme, 'https');
          expect(study.url.host, study.doi == null ? 'pubmed.ncbi.nlm.nih.gov' : 'doi.org', reason: study.id);
        }
      }
    }
    expect(SourceTopics.extraStudies.keys.toSet().intersection(Evidence.studiesByID.keys.toSet()), isEmpty);
  });
}
