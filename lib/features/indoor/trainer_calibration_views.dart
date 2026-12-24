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
      ? 'Beim Van Rysel D100 geht das in der App OneLap FIT unter „Kalibrierung“.'
      : 'Das geht in der App des Herstellers.';
  return 'Dein Trainer bietet die Kalibrierung über Bluetooth nicht an. $where Verlasse dafür AIronQuads, dann gibt '
      'AIronLudi den Trainer frei – er lässt sich nur von einer App steuern.';
}

/// Text zu einem gescheiterten Spin-Down: was passiert ist und was man tun kann.
String spinDownFailureText(SpinDownFailure failure) => switch (failure) {
  SpinDownFailure.notSupported => 'Der Trainer kennt den Befehl nicht. Kalibriere ihn in der App des Herstellers.',
  SpinDownFailure.notPermitted =>
    'Eine andere App steuert den Trainer. Schließe sie${AppTerms.pick(' (etwa Zwift)', '')} und versuch es noch einmal.',
  SpinDownFailure.error =>
    'Der Trainer meldet einen Fehler. Tritt bis in den Zielbereich und hör erst auf, wenn die App es sagt.',
  SpinDownFailure.timeout => 'Der Trainer hat sich nicht zurückgemeldet. Versuch es noch einmal.',
  SpinDownFailure.disconnected => 'Die Verbindung zum Trainer ist abgebrochen. Versuch es noch einmal.',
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
        header: 'Kalibrieren',
        children: [
          ListTile(
            key: const ValueKey('quads:kalibrieren-hersteller'),
            leading: const Icon(Icons.tune),
            title: const Text('In der App des Herstellers'),
            subtitle: Text(manufacturerCalibrationHint(devices.pairedTrainer?.name)),
          ),
        ],
      );
    }
    final primary = Theme.of(context).colorScheme.primary;
    final running = state != null && !state.finished;
    return FormSection(
      header: 'Kalibrieren',
      footer: _calibrationFooter,
      children: [
        if (running) ...[
          _SpinDownProgress(state: state, speedKmh: devices.speedKmh),
          ListTile(
            key: const ValueKey('quads:kalibrieren-abbrechen'),
            leading: const Icon(Icons.close),
            title: const Text('Abbrechen'),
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
            title: Text(state == null ? 'Kalibrieren (Spin-Down)' : 'Erneut kalibrieren'),
            subtitle: Text(
              riding
                  ? 'Nicht während einer Fahrt'
                  : devices.spinDownRequested
                  ? 'Der Trainer bittet um eine Kalibrierung'
                  : 'Dauert etwa eine Minute',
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
      SpinDownPhase.starting => ('Startet …', 'Warte auf den Trainer.'),
      SpinDownPhase.speedUp when low != null && high != null => (
        switch (state.pace(speedKmh)) {
          SpinDownPace.faster => 'Schneller treten',
          SpinDownPace.hold => 'Tempo halten',
          SpinDownPace.slower => 'Etwas langsamer',
          null => 'Antreten',
        },
        'Ziel ${_kmh(low)}–${_kmh(high)} km/h${speedKmh == null ? '' : ' · jetzt ${_kmh(speedKmh!)} km/h'}. '
            'Hör erst auf, wenn die App es sagt.',
      ),
      SpinDownPhase.speedUp => ('Antreten', 'Tritt kräftig, bis die App sagt, dass du aufhören kannst.'),
      _ => ('Aufhören zu treten', 'Lass das Schwungrad auslaufen, ohne zu bremsen.'),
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
        title: Text(failure == null ? 'Kalibriert' : 'Kalibrierung nicht abgeschlossen'),
        subtitle: Text(switch (failure) {
          final failure? => spinDownFailureText(failure),
          null when time != null => 'Auslaufzeit ${_seconds(time)} s. Die Watt stimmen wieder.',
          null => 'Die Watt stimmen wieder.',
        }),
      ),
    );
  }
}

String _kmh(double value) => value.toStringAsFixed(1).replaceAll('.', ',');

String _seconds(Duration time) => (time.inMilliseconds / 1000).toStringAsFixed(1).replaceAll('.', ',');
