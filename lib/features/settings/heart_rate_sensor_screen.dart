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
    HeartRateProblem.unsupported => 'Bluetooth wird hier nicht unterstützt',
    HeartRateProblem.bluetoothOff => 'Bluetooth ist aus',
    HeartRateProblem.permissionDenied => 'Keine Erlaubnis für Bluetooth',
    HeartRateProblem.unreachable => 'Pulssender nicht erreichbar',
    HeartRateProblem.notBroadcasting => 'Das Gerät sendet keinen Puls',
    HeartRateProblem.failed => 'Bluetooth meldet einen Fehler',
  };

  String get advice => switch (this) {
    HeartRateProblem.unsupported => 'Dieses Gerät hat kein Bluetooth Low Energy.',
    HeartRateProblem.bluetoothOff => 'Schalte Bluetooth in den Einstellungen des Telefons ein.',
    HeartRateProblem.permissionDenied =>
      'Erlaube Bluetooth („Geräte in der Nähe“) in den Einstellungen des Telefons unter AIronLudi.',
    HeartRateProblem.unreachable =>
      'Ist der Sender eingeschaltet und in der Nähe? Brustgurt anfeuchten und anlegen bzw. an der Uhr '
          '„Herzfrequenz übertragen“ starten.',
    HeartRateProblem.notBroadcasting =>
      'Starte an der Uhr „Herzfrequenz übertragen“ und lass die Anzeige dort offen. Ältere Garmin-Uhren senden nur '
          'über ANT+; das kann das Telefon nicht empfangen.',
    HeartRateProblem.failed => 'Schalte Bluetooth kurz aus und wieder ein.',
  };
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
      appBar: AppBar(title: const Text('Pulssender')),
      body: ListView(
        children: [
          const FormSection(
            footer:
                'Brustgurt anlegen oder an der Garmin-Uhr „Herzfrequenz übertragen“ einschalten. Beim Garmin Cirqa die '
                'Taste halten, bis das Lämpchen orange blinkt (vorher in Garmin Connect erlauben). In der '
                'Live-Einheit erscheinen Puls und Zone, wenn du sie unter „Gym“ › „Puls in der Einheit“ einschaltest; '
                'verbunden wird nur, solange sie offen ist.',
            children: [],
          ),
          if (problem != null)
            FormSection(
              children: [
                ErrorNotice(
                  title: problem.title,
                  message: problem.advice,
                  onRetry: _retry,
                  busy: monitor.isScanning || monitor.state != HeartRateLinkState.disconnected,
                ),
              ],
            ),
          if (paired != null) _PairedSection(monitor: monitor, paired: paired),
          FormSection(
            header: paired == null ? 'Pulssender in der Nähe' : 'Anderen Sender koppeln',
            footer: 'Sender mit dem Standard-Dienst „Herzfrequenz“ (Bluetooth): Brustgurte, Armbänder, Uhren.',
            children: [
              if (monitor.isScanning)
                const LoadingNotice(text: 'Suche läuft …')
              else if (monitor.hasScanned && others.isEmpty && problem == null)
                EmptyNotice(
                  text:
                      'Kein Pulssender gefunden. Starte an der Uhr „Herzfrequenz übertragen“ und beende andere Apps, '
                      'die ihren Puls empfangen.',
                  action: 'Erneut suchen',
                  icon: Icons.bluetooth_searching,
                  onAction: monitor.scan,
                )
              else
                ListTile(
                  key: const ValueKey('puls:suchen'),
                  leading: const Icon(Icons.bluetooth_searching),
                  title: const Text('Suchen'),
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
                  trailing: const Text('Koppeln'),
                  onTap: () => monitor.connect(sensor),
                ),
            ],
          ),
          // HRV-Messung (Verbesserung 23): immer sichtbar, ohne gekoppelten Sender gesperrt mit Hinweis.
          FormSection(
            footer: 'Mit Brustgurt: 2 Minuten ruhig liegen, die App misst die Herzratenvariabilität für die Erholung.',
            children: [
              ListTile(
                enabled: paired != null,
                leading: const Icon(Icons.monitor_heart_outlined),
                title: const Text('HRV am Morgen messen'),
                subtitle: paired == null ? const Text('Erst einen Brustgurt koppeln') : null,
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
    if (!sensor.sendsHeartRate) return 'Garmin-Gerät – erst „Herzfrequenz übertragen“ starten, dann koppeln';
    return sensor.isConnected ? 'Mit dem Telefon verbunden' : _signal(sensor.rssi);
  }

  /// Empfang in Worten statt dBm.
  static String? _signal(int? rssi) => switch (rssi) {
    null => null,
    >= -65 => 'Empfang gut',
    >= -80 => 'Empfang mittel',
    _ => 'Empfang schwach – näher ans Telefon',
  };
}

class _PairedSection extends StatelessWidget {
  const _PairedSection({required this.monitor, required this.paired});

  final HeartRateMonitor monitor;
  final PairedHeartRateSensor paired;

  @override
  Widget build(BuildContext context) {
    final bpm = monitor.beatsPerMinute;
    final status = switch (monitor.state) {
      HeartRateLinkState.connected when bpm != null => 'Verbunden',
      HeartRateLinkState.connected => 'Verbunden – wartet auf Puls (Gurt anlegen)',
      HeartRateLinkState.connecting => 'Verbindet …',
      HeartRateLinkState.reconnecting => 'Verbindung unterbrochen, verbindet erneut …',
      HeartRateLinkState.disconnected => 'Nicht verbunden',
    };
    final connected = monitor.state == HeartRateLinkState.connected;
    final primary = Theme.of(context).colorScheme.primary;
    return FormSection(
      header: 'Gekoppelt',
      children: [
        Semantics(
          liveRegion: true,
          label: '${paired.name}, $status${bpm == null ? '' : ', Puls $bpm Schläge pro Minute'}',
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
            title: const Text('Trennen'),
            textColor: primary,
            iconColor: primary,
            onTap: monitor.disconnect,
          )
        else
          ListTile(
            enabled: monitor.state == HeartRateLinkState.disconnected,
            leading: const Icon(Icons.bluetooth_connected),
            title: const Text('Verbinden'),
            textColor: primary,
            iconColor: primary,
            onTap: monitor.connectPaired,
          ),
        FormSection.rowDivider(leading: true),
        ListTile(
          leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
          title: Text('Vergessen', style: TextStyle(color: AppColors.of(context).alert)),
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
      null =>
        'Für die Zone fehlt deine maximale Herzfrequenz: Trag sie unter Ich › Training und Fitness › Laufen › Herzfrequenz '
            'ein oder dein Alter unter Ich › Ernährung › Körperwerte.',
      (:final value, :final source) =>
        'Zonen nach Prozent deiner maximalen Herzfrequenz – $value bpm, ${source.label}. Zone 1 ab 50 %, dann je '
            '10 Prozentpunkte.',
    };
    return FormSection(header: 'Zonen', footer: text, children: const []);
  }
}
