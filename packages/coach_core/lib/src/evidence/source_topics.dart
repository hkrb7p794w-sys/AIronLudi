import '../l10n/l10n.dart';
import 'evidence.dart';

/// Eine Empfehlung der App mit den Studien, auf die sie sich stützt.
final class TopicSources {
  const TopicSources(this.title, this.studyIDs);

  /// Deutscher Titel; angezeigt wird [heading].
  final String title;
  final List<String> studyIDs;

  String get heading => tr(title);

  List<Study> get studies => [for (final id in studyIDs) ?(Evidence.studiesByID[id] ?? SourceTopics.extraStudies[id])];
}

/// Thema der Seite „Wissenschaftliche Quellen“.
final class SourceTopic {
  const SourceTopic(this._label, this._rulePrefixes, this._extras);

  final String _label;
  final List<String> _rulePrefixes;
  final List<TopicSources> _extras;

  String get label => tr(_label);

  bool covers(EvidenceRule rule) => _rulePrefixes.any((prefix) => rule.id == prefix || rule.id.startsWith('$prefix.'));

  List<TopicSources> get entries => [
    for (final rule in Evidence.rules)
      if (covers(rule)) TopicSources(rule.title, rule.studyIDs),
    ..._extras,
  ];

  int get studyCount => {for (final entry in entries) ...entry.studyIDs}.length;
}

/// Alle Belege der App nach Themen, für die Quellenseite der Store-Ausgabe. Die Regeln für die KI ([Evidence.rules])
/// bleiben davon unberührt; [extraStudies] belegt, was nur gerechnet wird. Angaben am 26.12.2026 in PubMed geprüft.
abstract final class SourceTopics {
  static const all = [
    SourceTopic(
      'Erholung und Schlaf',
      ['recovery', 'sleep', 'rhr', 'cycle'],
      [
        TopicSources('HRV selbst messen', ['esco2014', 'plews2017']),
        TopicSources('Training nach HRV steuern', ['javaloyes2019']),
      ],
    ),
    SourceTopic(
      'Belastung und Trainingsplan',
      ['load', 'intensity', 'plan', 'taper', 'fitness', 'activity', 'motivation'],
      [
        TopicSources('Umfang vor dem Wettkampf', ['bosquet2007', 'wang2023']),
      ],
    ),
    SourceTopic(
      'Puls, Laufen und Schwimmen',
      ['hr', 'run', 'swim'],
      [
        TopicSources('Maximale Herzfrequenz schätzen', ['tanaka2001']),
      ],
    ),
    SourceTopic('Kraft und Beweglichkeit', ['strength', 'gym', 'mobility'], []),
    SourceTopic(
      'Ernährung und Gewicht',
      ['nutrition', 'energy', 'weight', 'weightloss', 'gain'],
      [
        TopicSources('Protein im Ausdauertraining', ['williamson2023']),
        TopicSources('Tempo beim Zunehmen', ['iraki2019']),
        TopicSources('Körperfett schätzen', ['deurenberg1991']),
      ],
    ),
    SourceTopic('Verpflegung beim Training', [], [
      TopicSources('Kohlenhydrate während der Belastung', [
        'jeukendrup2014', 'burke2011', 'thomas2016', 'podlogar2022', 'morton2026', 'pfeiffer2012', //
      ]),
      TopicSources('Kohlenhydrate davor und danach', ['thomas2016', 'burke2011', 'kerksick2017']),
      TopicSources('Kohlenhydrate beim Krafttraining', ['king2022']),
      TopicSources('Den Magen an Kohlenhydrate gewöhnen', ['jeukendrup2017', 'pfeiffer2012']),
      TopicSources('Trinken und Natrium', ['sawka2007', 'barnes2019', 'mccubbin2020']),
      TopicSources('Koffein vor und während der Belastung', ['guest2021']),
      TopicSources('Protein nach dem Training', ['kerksick2017', 'moore2015']),
    ]),
  ];

  static final Map<String, Study> extraStudies = {for (final study in _extraStudies) study.id: study};

  // dart format off
  static const _extraStudies = [
    Study(id: 'esco2014', citation: 'Esco & Flatt 2014', title: 'Ultra-short-term heart rate variability indexes at rest and post-exercise in athletes: evaluating the agreement with accepted recommendations.', journal: 'J Sports Sci Med', doi: null, pmid: '25177179', kind: StudyKind.study),
    Study(id: 'plews2017', citation: 'Plews et al. 2017', title: 'Comparison of Heart-Rate-Variability Recording With Smartphone Photoplethysmography, Polar H7 Chest Strap, and Electrocardiography.', journal: 'Int J Sports Physiol Perform', doi: '10.1123/ijspp.2016-0668', pmid: '28290720', kind: StudyKind.study),
    Study(id: 'javaloyes2019', citation: 'Javaloyes et al. 2019', title: 'Training Prescription Guided by Heart-Rate Variability in Cycling.', journal: 'Int J Sports Physiol Perform', doi: '10.1123/ijspp.2018-0122', pmid: '29809080', kind: StudyKind.study),
    Study(id: 'bosquet2007', citation: 'Bosquet et al. 2007', title: 'Effects of tapering on performance: a meta-analysis.', journal: 'Med Sci Sports Exerc', doi: '10.1249/mss.0b013e31806010e0', pmid: '17762369', kind: StudyKind.metaAnalysis),
    Study(id: 'tanaka2001', citation: 'Tanaka et al. 2001', title: 'Age-predicted maximal heart rate revisited.', journal: 'J Am Coll Cardiol', doi: '10.1016/s0735-1097(00)01054-8', pmid: '11153730', kind: StudyKind.metaAnalysis),
    Study(id: 'williamson2023', citation: 'Williamson et al. 2023', title: 'Protein Requirements Are Increased in Endurance-Trained Athletes but Similar between Females and Males during Postexercise Recovery.', journal: 'Med Sci Sports Exerc', doi: '10.1249/MSS.0000000000003219', pmid: '37710376', kind: StudyKind.study),
    Study(id: 'iraki2019', citation: 'Iraki et al. 2019', title: 'Nutrition Recommendations for Bodybuilders in the Off-Season: A Narrative Review.', journal: 'Sports (Basel)', doi: '10.3390/sports7070154', pmid: '31247944', kind: StudyKind.review),
    Study(id: 'deurenberg1991', citation: 'Deurenberg et al. 1991', title: 'Body mass index as a measure of body fatness: age- and sex-specific prediction formulas.', journal: 'Br J Nutr', doi: '10.1079/bjn19910073', pmid: '2043597', kind: StudyKind.study),
    Study(id: 'jeukendrup2014', citation: 'Jeukendrup 2014', title: 'A step towards personalized sports nutrition: carbohydrate intake during exercise.', journal: 'Sports Med', doi: '10.1007/s40279-014-0148-z', pmid: '24791914', kind: StudyKind.review),
    Study(id: 'burke2011', citation: 'Burke et al. 2011', title: 'Carbohydrates for training and competition.', journal: 'J Sports Sci', doi: '10.1080/02640414.2011.585473', pmid: '21660838', kind: StudyKind.review),
    Study(id: 'podlogar2022', citation: 'Podlogar et al. 2022', title: 'Increased exogenous but unaltered endogenous carbohydrate oxidation with combined fructose-maltodextrin ingested at 120 g/h versus 90 g/h at different ratios.', journal: 'Eur J Appl Physiol', doi: '10.1007/s00421-022-05019-w', pmid: '35951130', kind: StudyKind.study),
    Study(id: 'morton2026', citation: 'Morton et al. 2026', title: 'From Metabolism to Medals: Contemporary Perspectives and Revisiting Carbohydrate Guidelines for Fueling Endurance Athletes during Exercise.', journal: 'J Nutr', doi: '10.1016/j.tjnut.2026.101442', pmid: '41759826', kind: StudyKind.review),
    Study(id: 'pfeiffer2012', citation: 'Pfeiffer et al. 2012', title: 'Nutritional intake and gastrointestinal problems during competitive endurance events.', journal: 'Med Sci Sports Exerc', doi: '10.1249/MSS.0b013e31822dc809', pmid: '21775906', kind: StudyKind.cohort),
    Study(id: 'kerksick2017', citation: 'Kerksick et al. 2017 (ISSN)', title: 'International society of sports nutrition position stand: nutrient timing.', journal: 'J Int Soc Sports Nutr', doi: '10.1186/s12970-017-0189-4', pmid: '28919842', kind: StudyKind.consensus),
    Study(id: 'king2022', citation: 'King et al. 2022', title: 'The Ergogenic Effects of Acute Carbohydrate Feeding on Resistance Exercise Performance: A Systematic Review and Meta-analysis.', journal: 'Sports Med', doi: '10.1007/s40279-022-01716-w', pmid: '35809162', kind: StudyKind.metaAnalysis),
    Study(id: 'jeukendrup2017', citation: 'Jeukendrup 2017', title: 'Training the Gut for Athletes.', journal: 'Sports Med', doi: '10.1007/s40279-017-0690-6', pmid: '28332114', kind: StudyKind.review),
    Study(id: 'sawka2007', citation: 'Sawka et al. 2007 (ACSM)', title: 'American College of Sports Medicine position stand. Exercise and fluid replacement.', journal: 'Med Sci Sports Exerc', doi: '10.1249/mss.0b013e31802ca597', pmid: '17277604', kind: StudyKind.consensus),
    Study(id: 'barnes2019', citation: 'Barnes et al. 2019', title: 'Normative data for sweating rate, sweat sodium concentration, and sweat sodium loss in athletes: An update and analysis by sport.', journal: 'J Sports Sci', doi: '10.1080/02640414.2019.1633159', pmid: '31230518', kind: StudyKind.study),
    Study(id: 'mccubbin2020', citation: 'McCubbin et al. 2020 (SDA)', title: 'Sports Dietitians Australia Position Statement: Nutrition for Exercise in Hot Environments.', journal: 'Int J Sport Nutr Exerc Metab', doi: '10.1123/ijsnem.2019-0300', pmid: '31891914', kind: StudyKind.consensus),
    Study(id: 'guest2021', citation: 'Guest et al. 2021 (ISSN)', title: 'International society of sports nutrition position stand: caffeine and exercise performance.', journal: 'J Int Soc Sports Nutr', doi: '10.1186/s12970-020-00383-4', pmid: '33388079', kind: StudyKind.consensus),
    Study(id: 'moore2015', citation: 'Moore et al. 2015', title: 'Protein ingestion to stimulate myofibrillar protein synthesis requires greater relative protein intakes in healthy older versus younger men.', journal: 'J Gerontol A Biol Sci Med Sci', doi: '10.1093/gerona/glu103', pmid: '25056502', kind: StudyKind.study),
  ];
  // dart format on
}
