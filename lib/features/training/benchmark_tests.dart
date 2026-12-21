part of 'discipline_pages.dart';

/// Testeingaben der Disziplinen, auch aus der Aktualität der Benchmarks (Almere) erreichbar (Wunsch vom 21.12.2026).
abstract final class BenchmarkTests {
  /// CSS-Test (Schwimmen): 400 m und 200 m maximal.
  static TestEntrySection css(CoachSettings settings) {
    return TestEntrySection(
      title: 'CSS-Test eintragen',
      fields: const [
        (label: '400 m maximal', placeholder: 'z. B. 8:40'),
        (label: '200 m maximal', placeholder: 'z. B. 4:20'),
      ],
      footer: 'Einschwimmen 400 m, 400 m maximal, 5–10 min locker, 200 m maximal. CSS = (Zeit 400 − Zeit 200) ÷ 2.',
      evaluate: (values) {
        final (t400, t200) = (TimeText.seconds(values[0]), TimeText.seconds(values[1]));
        if (t400 == null || t200 == null) return null;
        final css = SwimPaces.css(time400: t400, time200: t200);
        if (css == null) return null;
        return (
          preview: 'CSS ${PlanTokens.mmss(css)} /100 m',
          apply: () => settings.record(TestKind.css, css.toDouble()),
        );
      },
    );
  }

  /// FTP-Test (Rad) in Zwift.
  static TestEntrySection ftp(CoachSettings settings) {
    return TestEntrySection(
      title: 'FTP eintragen',
      fields: const [(label: 'FTP in Watt', placeholder: 'z. B. 185')],
      footer: 'Zwift ›FTP Ramp Test Lite‹ – gleicher Test wie bisher, damit die Werte vergleichbar bleiben.',
      evaluate: (values) {
        final watts = int.tryParse(values.first);
        if (watts == null || watts < 80 || watts > 500) return null;
        return (preview: '$watts W', apply: () => settings.record(TestKind.ftp, watts.toDouble()));
      },
    );
  }

  /// Rad-Schnitt für die 94 km im Renntempo.
  static TestEntrySection bikeSpeed(CoachSettings settings) {
    final season = settings.season;
    return TestEntrySection(
      title: 'Rad-Schnitt für Almere',
      fields: [(label: 'km/h auf 94 km', placeholder: GermanFormat.decimal(season.raceBikeSpeedKmh))],
      footer: 'Benchmark aus einer langen Ausfahrt im Renntempo; fließt in die Zielzeit ein.',
      evaluate: (values) {
        final speed = double.tryParse(values.first.replaceAll(',', '.'));
        if (speed == null || speed < 15 || speed > 50) return null;
        return (
          preview: '${GermanFormat.decimal(speed)} km/h',
          apply: () => settings.record(TestKind.bikeSpeed, speed),
        );
      },
    );
  }

  /// 30-min-Lauftest für die Schwellenpace.
  static TestEntrySection threshold(CoachSettings settings) {
    return TestEntrySection(
      title: '30-min-Test eintragen',
      fields: const [(label: 'Ø-Pace letzte 20 min', placeholder: 'z. B. 4:50')],
      footer:
          '15 min einlaufen, 30 min so schnell wie gleichmäßig möglich; die Ø-Pace der letzten 20 min ist die neue '
          'Schwelle. Die Ø-Herzfrequenz derselben 20 min ist die Schwellen-HF (unter Herzfrequenz eintragen).',
      evaluate: (values) {
        final pace = TimeText.seconds(values.first);
        if (pace == null || pace < 150 || pace > 480) return null;
        return (
          preview: '${PlanTokens.mmss(pace)} /km',
          apply: () => settings.record(TestKind.threshold, pace.toDouble()),
        );
      },
    );
  }

  /// Renn-Laufpace aus einem Koppellauf.
  static TestEntrySection racePace(CoachSettings settings) {
    return TestEntrySection(
      title: 'Renn-Laufpace (nach dem Rad)',
      fields: const [(label: 'Pace /km', placeholder: 'z. B. 5:42')],
      footer: 'Benchmark aus einem Koppellauf im Renntempo; fließt in die Zielzeit Almere ein.',
      evaluate: (values) {
        final pace = TimeText.seconds(values.first);
        if (pace == null || pace < 150 || pace > 600) return null;
        return (
          preview: '${PlanTokens.mmss(pace)} /km',
          apply: () => settings.record(TestKind.racePace, pace.toDouble()),
        );
      },
    );
  }
}

/// Was für einen Benchmark zu tun ist: Ablauf des Tests und gleich das Eintragen (aus „Aktualität der Benchmarks“).
class BenchmarkTestScreen extends ConsumerWidget {
  const BenchmarkTestScreen({super.key, required this.label});

  /// „Schwimmen“, „Rad“ oder „Lauf“ (`RaceFreshness.label`).
  final String label;

  static const _steps = <String, List<String>>{
    'Schwimmen': [
      'Im Becken 400 m locker einschwimmen.',
      '400 m so schnell wie möglich, aber gleichmäßig – Zeit merken.',
      '5–10 min locker schwimmen.',
      '200 m maximal – Zeit merken.',
      'Beide Zeiten unten eintragen; die App rechnet daraus deine CSS.',
    ],
    'Rad': [
      'FTP: Training › AIronQuads › FTP-Test (Rampe oder 20 Minuten) – das Ergebnis übernimmt die App selbst. '
          'Alternativ in Zwift „FTP Ramp Test Lite“ fahren und die FTP unten eintragen.',
      'Rad-Schnitt: bei einer langen Ausfahrt (2–3 h) einen Block im geplanten Renntempo fahren und den Schnitt in '
          'km/h unten eintragen.',
      'Einer von beiden reicht, damit der Benchmark wieder aktuell ist.',
    ],
    'Lauf': [
      '30-min-Test: 15 min einlaufen, dann 30 min so schnell wie gleichmäßig möglich.',
      'Die Ø-Pace der letzten 20 min unten als Schwelle eintragen.',
      'Oder Koppellauf: direkt nach dem Rad 20–30 min im geplanten Renntempo laufen und die Pace als Renn-Laufpace '
          'eintragen.',
      'Einer von beiden reicht, damit der Benchmark wieder aktuell ist.',
    ],
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final steps = _steps[label] ?? const <String>[];
    return Scaffold(
      appBar: AppBar(title: Text('Test $label')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: 'So gehst du vor',
            footer:
                'Ein Test gilt ${RaceEstimate.maxAgeDays} Tage; danach ist er wieder fällig. Am besten ausgeruht, nicht '
                'nach einem harten Tag.',
            children: [
              for (final (index, step) in steps.indexed)
                ListTile(
                  leading: CircleAvatar(radius: 14, child: Text('${index + 1}', style: AppText.footnote(context))),
                  title: Text(step),
                ),
            ],
          ),
          ...switch (label) {
            'Schwimmen' => [BenchmarkTests.css(settings)],
            'Rad' => [BenchmarkTests.ftp(settings), BenchmarkTests.bikeSpeed(settings)],
            _ => [BenchmarkTests.threshold(settings), BenchmarkTests.racePace(settings)],
          },
        ],
      ),
    );
  }
}
