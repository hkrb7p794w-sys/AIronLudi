import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/heart_rate/heart_rate_transport.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../health/hrv_measurement_screen.dart';

/// Texte zu den Gründen, warum kein Puls kommt (auch für die Live-Einheit).
extension HeartRateProblemText on HeartRateProblem {
  String get title => switch (this) {
    HeartRateProblem.unsupported => tr('Bluetooth wird hier nicht unterstützt'),
    HeartRateProblem.bluetoothOff => tr('Bluetooth ist aus'),
    HeartRateProblem.permissionDenied => tr('Keine Erlaubnis für Bluetooth'),
    HeartRateProblem.unreachable => tr('Pulssender nicht erreichbar'),
    HeartRateProblem.notBroadcasting => tr('Das Gerät sendet keinen Puls'),
    HeartRateProblem.failed => tr('Bluetooth meldet einen Fehler'),
  };

  String get advice => switch (this) {
    HeartRateProblem.unsupported => tr('Dieses Gerät hat kein Bluetooth Low Energy.'),
    HeartRateProblem.bluetoothOff => tr('Schalte Bluetooth in den Einstellungen des Telefons ein.'),
    HeartRateProblem.permissionDenied => tr(
      'Erlaube Bluetooth („Geräte in der Nähe“) in den Einstellungen des Telefons unter AIronLudi.',
    ),
    HeartRateProblem.unreachable => tr(
      'Ist der Sender eingeschaltet und in der Nähe? Brustgurt anfeuchten und anlegen bzw. an der Uhr '
      '„Herzfrequenz übertragen“ starten.',
    ),
    HeartRateProblem.notBroadcasting => tr(
      'Starte an der Uhr „Herzfrequenz übertragen“ und lass die Anzeige dort offen. Ältere Garmin-Uhren senden nur '
      'über ANT+; das kann das Telefon nicht empfangen. Brustgurt anfeuchten und anlegen.',
    ),
    HeartRateProblem.failed => tr('Schalte Bluetooth kurz aus und wieder ein.'),
  };

  String adviceFor(HeartRateMonitor monitor) =>
      this == HeartRateProblem.notBroadcasting && monitor.paired != null && !monitor.isGarminWatch
      ? tr(
          'Brustgurt anfeuchten und anlegen. Starte an der Uhr „Herzfrequenz übertragen“ und lass die Anzeige dort '
          'offen. Ältere Garmin-Uhren senden nur über ANT+; das kann das Telefon nicht empfangen.',
        )
      : advice;
}

String heartRateStatus(HeartRateMonitor monitor) => switch (monitor.state) {
  HeartRateLinkState.connected when monitor.beatsPerMinute != null => tr('Verbunden'),
  HeartRateLinkState.connected when !monitor.measuresWithoutPulse => tr('Verbunden – wartet auf Puls'),
  HeartRateLinkState.connected when monitor.isGarminWatch => tr('Verbunden – die Uhr misst noch keinen Puls'),
  HeartRateLinkState.connected => tr('Verbunden – wartet auf Puls (Gurt anlegen)'),
  HeartRateLinkState.connecting => tr('Verbindet …'),
  HeartRateLinkState.reconnecting when monitor.problem == HeartRateProblem.notBroadcasting => tr('Verbindet neu …'),
  HeartRateLinkState.reconnecting => tr('Verbindung unterbrochen, verbindet erneut …'),
  HeartRateLinkState.disconnected => tr('Nicht verbunden'),
};

ErrorNotice heartRateProblemNotice(
  HeartRateMonitor monitor,
  HeartRateProblem problem, {
  required VoidCallback onRetry,
  bool busy = false,
}) {
  final silent = problem == HeartRateProblem.notBroadcasting && monitor.paired != null;
  return ErrorNotice(
    title: problem.title,
    message: problem.adviceFor(monitor),
    onRetry: silent ? monitor.reconnectPaired : onRetry,
    busy: silent ? monitor.isConnecting : busy || monitor.state != HeartRateLinkState.disconnected,
  );
}

/// „Ich“ › Training und Fitness › Pulssender: Brustgurt oder Uhr per Bluetooth koppeln (Verbesserung 15). Solange die
/// Seite offen ist, verbindet sie den gekoppelten Sender und zeigt den Puls – zum Prüfen vor der Einheit.
class HeartRateSensorScreen extends ConsumerStatefulWidget {
  const HeartRateSensorScreen({super.key});

  @override
  ConsumerState<HeartRateSensorScreen> createState() => _HeartRateSensorScreenState();
}

class _HeartRateSensorScreenState extends ConsumerState<HeartRateSensorScreen> {
  late final HeartRateMonitor _monitor = ref.read(heartRateMonitorProvider);

  @override
  void initState() {
    super.initState();
    _monitor.acquire();
  }

  @override
  void dispose() {
    _monitor.stopScan();
    _monitor.release();
    super.dispose();
  }

  void _retry() => _monitor.paired != null && _monitor.state == HeartRateLinkState.disconnected
      ? _monitor.connectPaired()
      : _monitor.scan();

  @override
  Widget build(BuildContext context) {
    final monitor = ref.watch(heartRateMonitorProvider);
    final paired = monitor.paired;
    final problem = monitor.problem;
    final others = monitor.found.where((sensor) => sensor.id != paired?.id).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Pulssender'))),
      body: ListView(
        children: [
          FormSection(
            footer: tr(
              'Brustgurt anlegen oder an der Garmin-Uhr „Herzfrequenz übertragen“ einschalten. Beim Garmin Cirqa die '
              'Taste halten, bis das Lämpchen orange blinkt (vorher in Garmin Connect erlauben). In der '
              'Live-Einheit erscheinen Puls und Zone, wenn du sie unter „Gym“ › „Puls in der Einheit“ einschaltest; '
              'verbunden wird nur, solange sie offen ist.',
            ),
            children: [],
          ),
          if (problem != null)
            FormSection(
              children: [heartRateProblemNotice(monitor, problem, onRetry: _retry, busy: monitor.isScanning)],
            ),
          if (paired != null) _PairedSection(monitor: monitor, paired: paired),
          FormSection(
            header: paired == null ? tr('Pulssender in der Nähe') : tr('Anderen Sender koppeln'),
            footer: tr('Sender mit dem Standard-Dienst „Herzfrequenz“ (Bluetooth): Brustgurte, Armbänder, Uhren.'),
            children: [
              if (monitor.isScanning)
                LoadingNotice(text: tr('Suche läuft …'))
              else if (monitor.hasScanned && others.isEmpty && problem == null)
                EmptyNotice(
                  text: tr(
                    'Kein Pulssender gefunden. Starte an der Uhr „Herzfrequenz übertragen“ und beende andere Apps, '
                    'die ihren Puls empfangen.',
                  ),
                  action: tr('Erneut suchen'),
                  icon: Icons.bluetooth_searching,
                  onAction: monitor.scan,
                )
              else
                ListTile(
                  key: const ValueKey('puls:suchen'),
                  leading: const Icon(Icons.bluetooth_searching),
                  title: Text(tr('Suchen')),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: monitor.scan,
                ),
              for (final sensor in others)
                ListTile(
                  key: ValueKey('puls:${sensor.id}'),
                  leading: const Icon(Icons.monitor_heart_outlined),
                  title: Text(_name(sensor)),
                  subtitle: switch (_detail(sensor)) {
                    final signal? => Text(signal),
                    null => null,
                  },
                  trailing: Text(tr('Koppeln')),
                  onTap: () => monitor.connect(sensor),
                ),
            ],
          ),
          // HRV-Messung (Verbesserung 23): immer sichtbar, ohne gekoppelten Sender gesperrt mit Hinweis.
          FormSection(
            footer: tr(
              'Mit Brustgurt: 2 Minuten ruhig liegen, die App misst die Herzratenvariabilität für die Erholung.',
            ),
            children: [
              ListTile(
                enabled: paired != null,
                leading: const Icon(Icons.monitor_heart_outlined),
                title: Text(tr('HRV am Morgen messen')),
                subtitle: paired == null ? Text(tr('Erst einen Brustgurt koppeln')) : null,
                trailing: paired == null ? null : const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HrvMeasurementScreen())),
              ),
            ],
          ),
          const _ZoneInfo(),
        ],
      ),
    );
  }

  static String _name(FoundHeartRateSensor sensor) {
    final name = sensor.name?.trim();
    return name == null || name.isEmpty ? PairedHeartRateSensor.unnamed : name;
  }

  static String? _detail(FoundHeartRateSensor sensor) {
    if (!sensor.sendsHeartRate) return tr('Garmin-Gerät – erst „Herzfrequenz übertragen“ starten, dann koppeln');
    return sensor.isConnected ? tr('Mit dem Telefon verbunden') : _signal(sensor.rssi);
  }

  /// Empfang in Worten statt dBm.
  static String? _signal(int? rssi) => switch (rssi) {
    null => null,
    >= -65 => tr('Empfang gut'),
    >= -80 => tr('Empfang mittel'),
    _ => tr('Empfang schwach – näher ans Telefon'),
  };
}

class _PairedSection extends StatelessWidget {
  const _PairedSection({required this.monitor, required this.paired});

  final HeartRateMonitor monitor;
  final PairedHeartRateSensor paired;

  @override
  Widget build(BuildContext context) {
    final bpm = monitor.beatsPerMinute;
    final status = heartRateStatus(monitor);
    final connected = monitor.state == HeartRateLinkState.connected;
    final primary = Theme.of(context).colorScheme.primary;
    return FormSection(
      header: tr('Gekoppelt'),
      children: [
        Semantics(
          liveRegion: true,
          label: '${paired.name}, $status${bpm == null ? '' : tr(', Puls {0} Schläge pro Minute', [bpm])}',
          excludeSemantics: true,
          child: ListTile(
            leading: const Icon(Icons.monitor_heart_outlined),
            title: Text(paired.name),
            subtitle: Text(status),
            trailing: bpm == null
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('$bpm', style: LiquidText.kpi(context, size: 28)),
                      const SizedBox(width: 4),
                      Text('bpm', style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
                    ],
                  ),
          ),
        ),
        FormSection.rowDivider(leading: true),
        if (connected || monitor.state == HeartRateLinkState.reconnecting)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: Text(tr('Trennen')),
            textColor: primary,
            iconColor: primary,
            onTap: monitor.disconnect,
          )
        else
          ListTile(
            enabled: monitor.state == HeartRateLinkState.disconnected,
            leading: const Icon(Icons.bluetooth_connected),
            title: Text(tr('Verbinden')),
            textColor: primary,
            iconColor: primary,
            onTap: monitor.connectPaired,
          ),
        FormSection.rowDivider(leading: true),
        ListTile(
          leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
          title: Text(tr('Vergessen'), style: TextStyle(color: AppColors.of(context).alert)),
          onTap: monitor.forget,
        ),
      ],
    );
  }
}

/// Woher die Zonen in der Live-Einheit kommen.
class _ZoneInfo extends ConsumerWidget {
  const _ZoneInfo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final max = ref.watch(maxHeartRateProvider).value;
    final text = switch (max) {
      null => tr(
        'Für die Zone fehlt deine maximale Herzfrequenz: Trag sie unter Ich › Training und Fitness › Laufen › Herzfrequenz '
        'ein oder dein Alter unter Ich › Ernährung › Körperwerte.',
      ),
      (:final value, :final source) => tr(
        'Zonen nach Prozent deiner maximalen Herzfrequenz – {0} bpm, {1}. Zone 1 ab 50 %, dann je '
        '10 Prozentpunkte.',
        [value, source.label],
      ),
    };
    return FormSection(header: tr('Zonen'), footer: text, children: const []);
  }
}
