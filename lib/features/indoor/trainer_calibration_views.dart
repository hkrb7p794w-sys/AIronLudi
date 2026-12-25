import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Wann und wie kalibriert wird (Fußnote unter „Kalibrieren“).
const _calibrationFooter =
    'Vor der ersten Fahrt, etwa alle zwei Wochen und nach einem Transport. Fahr dich vorher 10 Minuten warm: Der '
    'Trainer misst, wie lange das warme Schwungrad ausläuft, und rechnet die Watt danach.';

/// Hinweis, wenn der Trainer die Kalibrierung über Bluetooth nicht anbietet. Beim Van Rysel D100 sagt Decathlon,
/// wo es geht (Entscheidung vom 14.12.2026).
String manufacturerCalibrationHint(String? trainerName) {
  final name = (trainerName ?? '').toUpperCase();
  final where = name.contains('D100') || name.contains('VAN RYSEL')
      ? tr('Beim Van Rysel D100 geht das in der App OneLap FIT unter „Kalibrierung“.')
      : tr('Das geht in der App des Herstellers.');
  return tr(
    'Dein Trainer bietet die Kalibrierung über Bluetooth nicht an. {0} Verlasse dafür AIronQuads, dann gibt '
    'AIronLudi den Trainer frei – er lässt sich nur von einer App steuern.',
    [where],
  );
}

/// Text zu einem gescheiterten Spin-Down: was passiert ist und was man tun kann.
String spinDownFailureText(SpinDownFailure failure) => switch (failure) {
  SpinDownFailure.notSupported => tr('Der Trainer kennt den Befehl nicht. Kalibriere ihn in der App des Herstellers.'),
  SpinDownFailure.notPermitted => tr(
    'Eine andere App steuert den Trainer. Schließe sie{0} und versuch es noch einmal.',
    [AppTerms.pick(tr(' (etwa Zwift)'), '')],
  ),
  SpinDownFailure.error => tr(
    'Der Trainer meldet einen Fehler. Tritt bis in den Zielbereich und hör erst auf, wenn die App es sagt.',
  ),
  SpinDownFailure.timeout => tr('Der Trainer hat sich nicht zurückgemeldet. Versuch es noch einmal.'),
  SpinDownFailure.disconnected => tr('Die Verbindung zum Trainer ist abgebrochen. Versuch es noch einmal.'),
};

/// AIronQuads › Geräte › Kalibrieren: Spin-Down über FTMS, wenn der Trainer es anbietet, sonst der Weg über die App
/// des Herstellers. Nicht während einer Fahrt ([riding]): Der Trainer hält dann keine Watt.
class TrainerCalibrationSection extends StatelessWidget {
  const TrainerCalibrationSection({super.key, required this.devices, required this.riding});

  final TrainerDevices devices;
  final bool riding;

  @override
  Widget build(BuildContext context) {
    if (devices.trainerState != TrainerLinkState.connected) return const SizedBox.shrink();
    final state = devices.spinDown;
    if (!devices.canSpinDown && state == null) {
      return FormSection(
        header: tr('Kalibrieren'),
        children: [
          ListTile(
            key: const ValueKey('quads:kalibrieren-hersteller'),
            leading: const Icon(Icons.tune),
            title: Text(tr('In der App des Herstellers')),
            subtitle: Text(manufacturerCalibrationHint(devices.pairedTrainer?.name)),
          ),
        ],
      );
    }
    final primary = Theme.of(context).colorScheme.primary;
    final running = state != null && !state.finished;
    return FormSection(
      header: tr('Kalibrieren'),
      footer: tr(_calibrationFooter),
      children: [
        if (running) ...[
          _SpinDownProgress(state: state, speedKmh: devices.speedKmh),
          ListTile(
            key: const ValueKey('quads:kalibrieren-abbrechen'),
            leading: const Icon(Icons.close),
            title: Text(tr('Abbrechen')),
            textColor: primary,
            iconColor: primary,
            onTap: devices.cancelSpinDown,
          ),
        ] else ...[
          if (state != null) _SpinDownResult(state: state),
          ListTile(
            key: const ValueKey('quads:kalibrieren'),
            enabled: !riding,
            leading: const Icon(Icons.tune),
            title: Text(state == null ? tr('Kalibrieren (Spin-Down)') : tr('Erneut kalibrieren')),
            subtitle: Text(
              riding
                  ? tr('Nicht während einer Fahrt')
                  : devices.spinDownRequested
                  ? tr('Der Trainer bittet um eine Kalibrierung')
                  : tr('Dauert etwa eine Minute'),
            ),
            textColor: primary,
            iconColor: primary,
            onTap: devices.startSpinDown,
          ),
        ],
      ],
    );
  }
}

/// Was gerade zu tun ist: antreten (mit Tempo gegen den Zielbereich), aufhören und auslaufen lassen.
class _SpinDownProgress extends StatelessWidget {
  const _SpinDownProgress({required this.state, required this.speedKmh});

  final SpinDownState state;
  final double? speedKmh;

  @override
  Widget build(BuildContext context) {
    final low = state.targetLowKmh;
    final high = state.targetHighKmh;
    final (title, detail) = switch (state.phase) {
      SpinDownPhase.starting => (tr('Startet …'), tr('Warte auf den Trainer.')),
      SpinDownPhase.speedUp when low != null && high != null => (
        switch (state.pace(speedKmh)) {
          SpinDownPace.faster => tr('Schneller treten'),
          SpinDownPace.hold => tr('Tempo halten'),
          SpinDownPace.slower => tr('Etwas langsamer'),
          null => tr('Antreten'),
        },
        tr(
          'Ziel {0}–{1} km/h{2}. '
          'Hör erst auf, wenn die App es sagt.',
          [
            _kmh(low),
            _kmh(high),
            speedKmh == null ? '' : tr(' · jetzt {0} km/h', [_kmh(speedKmh!)]),
          ],
        ),
      ),
      SpinDownPhase.speedUp => (tr('Antreten'), tr('Tritt kräftig, bis die App sagt, dass du aufhören kannst.')),
      _ => (tr('Aufhören zu treten'), tr('Lass das Schwungrad auslaufen, ohne zu bremsen.')),
    };
    return Semantics(
      liveRegion: true,
      label: '$title. $detail',
      excludeSemantics: true,
      child: ListTile(
        key: const ValueKey('quads:kalibrieren-stand'),
        leading: const ExcludeSemantics(
          child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
        title: Text(title, style: AppText.headline(context)),
        subtitle: Text(detail),
      ),
    );
  }
}

/// Ausgang der letzten Kalibrierung.
class _SpinDownResult extends StatelessWidget {
  const _SpinDownResult({required this.state});

  final SpinDownState state;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final failure = state.failure;
    final time = state.spinDownTime;
    return Semantics(
      liveRegion: true,
      child: ListTile(
        key: const ValueKey('quads:kalibrieren-ergebnis'),
        leading: failure == null
            ? Icon(Icons.check_circle_outline, color: colors.good)
            : Icon(Icons.warning_amber_rounded, color: colors.caution),
        title: Text(failure == null ? tr('Kalibriert') : tr('Kalibrierung nicht abgeschlossen')),
        subtitle: Text(switch (failure) {
          final failure? => spinDownFailureText(failure),
          null when time != null => tr('Auslaufzeit {0} s. Die Watt stimmen wieder.', [_seconds(time)]),
          null => tr('Die Watt stimmen wieder.'),
        }),
      ),
    );
  }
}

String _kmh(double value) => value.toStringAsFixed(1).replaceAll('.', ',');

String _seconds(Duration time) => (time.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',');
