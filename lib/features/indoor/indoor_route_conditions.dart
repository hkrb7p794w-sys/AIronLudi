part of 'indoor_route_detail_screen.dart';

/// Wind und Steigungsgefühl.
class _ConditionsSection extends StatelessWidget {
  const _ConditionsSection({
    required this.wind,
    required this.weather,
    required this.onWind,
    required this.gradeFeel,
    required this.onGradeFeel,
  });

  final WindSetting wind;
  final Future<RideWind?>? weather;
  final ValueChanged<WindSetting> onWind;
  final int gradeFeel;
  final ValueChanged<int> onGradeFeel;

  static const _maxManualKmh = 60;

  @override
  Widget build(BuildContext context) {
    return FormSection(
      header: tr('Bedingungen'),
      footer: tr(
        'Am deutlichsten spürst du Wind und steile Anstiege mit der Schaltung „Berechnet“: Dann rechnet die App '
        'beides selbst ein, auch steiler, als der Trainer im SIM-Modus kann.',
      ),
      children: [
        FutureBuilder<RideWind?>(
          future: weather,
          builder: (context, snapshot) => MenuPickerTile<WindMode>(
            key: const ValueKey('quads:wind'),
            title: tr('Wind'),
            value: wind.mode,
            values: WindMode.values,
            label: (mode) => mode.label,
            onChanged: (mode) => onWind(wind.copyWith(mode: mode)),
            detail: switch (wind.mode) {
              WindMode.off => tr('Ohne Wind.'),
              WindMode.manual => tr('{0}. Gegenwind bremst, Rückenwind schiebt.', [wind.manual.summary]),
              WindMode.weather => switch (snapshot) {
                AsyncSnapshot(hasError: true) || AsyncSnapshot(connectionState: ConnectionState.done, data: null) => tr(
                  'Wetter gerade nicht verfügbar – es geht ohne Wind los.',
                ),
                AsyncSnapshot(:final data?) => tr('Heute um diese Uhrzeit am Start: {0}.', [data.summary]),
                _ => tr('Wetter wird geladen …'),
              },
            },
          ),
        ),
        if (wind.mode == WindMode.manual) ...[
          _SliderRow(
            title: tr('Windstärke: {0} km/h', [wind.manual.speedKmh.round()]),
            slider: Slider(
              key: const ValueKey('quads:windstaerke'),
              max: _maxManualKmh.toDouble(),
              divisions: _maxManualKmh ~/ 5,
              value: wind.manual.speedKmh.clamp(0, _maxManualKmh).toDouble(),
              label: Units.text('${wind.manual.speedKmh.round()} km/h'),
              semanticFormatterCallback: (value) => Units.isImperial
                  ? tr('Windstärke {0} Meilen pro Stunde', [Units.fromKilometers(value).round()])
                  : tr('Windstärke {0} Kilometer pro Stunde', [value.round()]),
              onChanged: (value) => onWind(
                wind.copyWith(
                  manual: RideWind(speedKmh: value.roundToDouble(), fromDegrees: wind.manual.fromDegrees),
                ),
              ),
            ),
          ),
          MenuPickerTile<int>(
            key: const ValueKey('quads:windrichtung'),
            title: tr('Richtung'),
            value: (wind.manual.fromDegrees / 45).round() % 8,
            values: const [0, 1, 2, 3, 4, 5, 6, 7],
            label: (sector) => tr('aus {0}', [tr(RideWind.directionNames[sector])]),
            onChanged: (sector) => onWind(
              wind.copyWith(
                manual: RideWind(speedKmh: wind.manual.speedKmh, fromDegrees: sector * 45.0),
              ),
            ),
          ),
        ],
        _SliderRow(
          title: tr('Steigungsgefühl: {0} %', [gradeFeel]),
          detail: switch (gradeFeel) {
            GradeFeel.standard => tr('Anstiege wie im Höhenprofil.'),
            > GradeFeel.standard => tr('Anstiege fühlen sich steiler an, bergab bleibt wie es ist.'),
            _ => tr('Anstiege fühlen sich flacher an.'),
          },
          slider: Slider(
            key: const ValueKey('quads:steigungsgefuehl'),
            min: GradeFeel.min.toDouble(),
            max: GradeFeel.max.toDouble(),
            divisions: (GradeFeel.max - GradeFeel.min) ~/ GradeFeel.step,
            value: gradeFeel.toDouble(),
            label: '$gradeFeel %',
            semanticFormatterCallback: (value) => tr('Steigungsgefühl {0} Prozent', [value.round()]),
            onChanged: (value) => onGradeFeel(value.round()),
          ),
        ),
      ],
    );
  }
}

/// Zeile mit Titel, Erklärung und Schieberegler (eine Zeile im Abschnitt, ohne Trennlinie dazwischen).
class _SliderRow extends StatelessWidget {
  const _SliderRow({required this.title, required this.slider, this.detail});

  final String title;
  final String? detail;
  final Widget slider;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(title, style: AppText.body(context)),
        ),
        if (detail case final detail?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(detail, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          ),
        slider,
      ],
    ),
  );
}
