import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/heart_rate/heart_rate_monitor.dart';
import '../../services/providers.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../services/trainer/trainer_transport.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import '../settings/heart_rate_sensor_screen.dart';
import 'controller_buttons_screen.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'trainer_calibration_views.dart';

/// Texte zu den Gründen, warum Trainer oder Controller nicht verbunden sind.
extension TrainerProblemText on TrainerProblem {
  String get title => switch (this) {
    TrainerProblem.unsupported => tr('Bluetooth wird hier nicht unterstützt'),
    TrainerProblem.bluetoothOff => tr('Bluetooth ist aus'),
    TrainerProblem.permissionDenied => tr('Keine Erlaubnis für Bluetooth'),
    TrainerProblem.unreachable => tr('Gerät nicht erreichbar'),
    TrainerProblem.failed => tr('Bluetooth meldet einen Fehler'),
  };

  String get advice => switch (this) {
    TrainerProblem.unsupported => tr('Dieses Gerät hat kein Bluetooth Low Energy.'),
    TrainerProblem.bluetoothOff => tr('Schalte Bluetooth in den Einstellungen des Telefons ein.'),
    TrainerProblem.permissionDenied => tr(
      'Erlaube Bluetooth („Geräte in der Nähe“) in den Einstellungen des Telefons unter AIronLudi.',
    ),
    TrainerProblem.unreachable => tr(
      'Hat der Trainer Strom? Kurz antreten weckt ihn. Ist {0} offen, gib ihn dort frei – ein Trainer '
      'verbindet sich nur mit einer App.',
      [AppTerms.pick(tr('die Zwift-App'), tr('eine andere Trainer-App'))],
    ),
    TrainerProblem.failed => tr('Schalte Bluetooth kurz aus und wieder ein.'),
  };
}

/// Text zum Verbindungsstand.
String trainerLinkText(TrainerLinkState state) => switch (state) {
  TrainerLinkState.connected => tr('Verbunden'),
  TrainerLinkState.connecting => tr('Verbindet …'),
  TrainerLinkState.reconnecting => tr('Verbindung unterbrochen, verbindet erneut …'),
  TrainerLinkState.disconnected => tr('Nicht verbunden'),
};

String heartRateText(HeartRateMonitor monitor) => switch (monitor.beatsPerMinute) {
  final bpm? => tr('{0} bpm', [bpm]),
  null => monitor.paired == null ? tr('Nicht gekoppelt') : tr('Wartet auf Puls'),
};

/// AIronQuads › Geräte: Smart-Trainer (FTMS), Zwift Click und eigene Sensoren koppeln. Solange die Seite offen ist, sind die gekoppelten
/// Geräte verbunden – zum Prüfen vor der Fahrt (Watt, Trittfrequenz, Tasten).
class TrainerDevicesScreen extends ConsumerStatefulWidget {
  const TrainerDevicesScreen({super.key});

  @override
  ConsumerState<TrainerDevicesScreen> createState() => _TrainerDevicesScreenState();
}

class _TrainerDevicesScreenState extends ConsumerState<TrainerDevicesScreen> {
  late final TrainerDevices _devices = ref.read(trainerDevicesProvider);

  @override
  void initState() {
    super.initState();
    _devices.acquire();
  }

  @override
  void dispose() {
    _devices.stopScan();
    _devices.release();
    super.dispose();
  }

  /// Eine Fahrt läuft (auch pausiert): dann nicht kalibrieren.
  bool get _riding {
    if (!ref.read(indoorRideProvider.exists)) return false;
    final phase = ref.read(indoorRideProvider).phase;
    return phase == RidePhase.riding || phase == RidePhase.paused;
  }

  void _retry() => _devices.pairedTrainer != null && _devices.trainerState == TrainerLinkState.disconnected
      ? _devices.connectPaired()
      : _devices.scan();

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(trainerDevicesProvider);
    final problem = devices.problem;
    final controllers = devices.controllers;
    final sensors = devices.sensors;
    final pairedIds = {
      devices.pairedTrainer?.id,
      for (final controller in controllers) controller.paired.id,
      for (final sensor in sensors) sensor.paired.id,
    };
    final others = devices.found.where((device) => !pairedIds.contains(device.id)).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Geräte für AIronQuads'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr(
              'Trainer einschalten und kurz antreten. Am Zwift Click eine Taste drücken, damit er sichtbar wird. '
              'Ist {0} offen, schließe sie: Trainer und Click verbinden sich nur mit einer App.',
              [AppTerms.pick(tr('die Zwift-App'), tr('eine andere Trainer-App'))],
            ),
            children: const [],
          ),
          if (problem != null)
            FormSection(
              children: [
                ErrorNotice(
                  title: problem.title,
                  message: problem.advice,
                  onRetry: _retry,
                  busy: devices.isScanning || devices.trainerState == TrainerLinkState.connecting,
                ),
              ],
            ),
          _PairedSection(
            header: tr('Trainer'),
            symbol: Icons.pedal_bike,
            entries: [
              if (devices.pairedTrainer case final trainer?)
                (
                  paired: trainer,
                  state: devices.trainerState,
                  detail: _trainerDetail(devices),
                  onForget: () => devices.forget(TrainerDeviceRole.trainer),
                ),
            ],
            onConnect: devices.connectPaired,
            onDisconnect: devices.disconnect,
          ),
          TrainerCalibrationSection(devices: devices, riding: _riding),
          _PairedSection(
            header: tr('Controller'),
            symbol: Icons.gamepad_outlined,
            entries: [
              for (final controller in controllers)
                (
                  paired: controller.paired,
                  state: controller.state,
                  detail: controller.state == TrainerLinkState.connected
                      ? (controller.lastKeyAt == null ? tr('Drück eine Taste zum Prüfen') : tr('Taste erkannt'))
                      : null,
                  onForget: () => devices.forget(TrainerDeviceRole.controller, id: controller.paired.id),
                ),
            ],
            onConnect: devices.connectPaired,
            onDisconnect: devices.disconnect,
          ),
          if (controllers.isNotEmpty) FormSection(children: [ControllerButtonsTile(mapping: devices.buttonMapping)]),
          if (devices.hasLeftController && devices.canRestartLocked)
            FormSection(
              header: tr('Linke Hälfte'),
              footer: devices.leftKeepAlive
                  ? tr(
                      'Ist die linke Hälfte nicht in der Zwift-App freigeschaltet, startet die App sie etwa einmal pro '
                      'Minute kurz neu; ein, zwei Sekunden lang kommen ihre Tasten dann nicht an. Hast du sie in der '
                      'Zwift-App freigeschaltet, kannst du das ausschalten.',
                    )
                  : tr(
                      'Die linke Hälfte meldet sich dann nur, wenn sie in der Zwift-App freigeschaltet ist (kostenloses '
                      'Konto, etwa einmal am Tag).',
                    ),
              children: [
                SwitchListTile.adaptive(
                  key: const ValueKey('quads:links-wach'),
                  value: devices.leftKeepAlive,
                  onChanged: devices.setLeftKeepAlive,
                  title: Text(tr('Ohne Zwift-App betreiben')),
                  subtitle: Text(tr('Linke Hälfte bei Bedarf kurz neu starten')),
                ),
              ],
            ),
          if (sensors.isNotEmpty)
            _PairedSection(
              header: tr('Eigene Sensoren'),
              symbol: Icons.sensors,
              footer: tr(
                'Ihre Werte gelten für Anzeige und Aufzeichnung und gehen denen des Trainers vor. Im ERG hält der '
                'Trainer die Watt weiter nach seiner eigenen Messung; die angezeigten Watt können deshalb etwas abweichen.',
              ),
              entries: [
                for (final sensor in sensors)
                  (
                    paired: sensor.paired,
                    state: sensor.state,
                    detail: _sensorDetail(sensor),
                    onForget: () => devices.forget(sensor.role),
                  ),
              ],
              onConnect: devices.connectPaired,
              onDisconnect: devices.disconnect,
            ),
          FormSection(
            header: tr('Geräte in der Nähe'),
            footer: tr(
              'Click v2: Koppel beide Hälften, dann schalten beide – rechts „+“ schwerer und „B“ leichter, links „−“ '
              'leichter. Die rechte Hälfte reicht auch allein.\n\nEin eigener Wattmesser oder Trittfrequenzsensor '
              'erscheint hier, sobald du die Kurbel drehst.',
            ),
            children: [
              if (devices.isScanning)
                LoadingNotice(text: tr('Suche läuft …'))
              else if (devices.hasScanned && others.isEmpty && problem == null)
                EmptyNotice(
                  text: tr('Kein Trainer, Controller oder Sensor gefunden.'),
                  action: tr('Erneut suchen'),
                  icon: Icons.bluetooth_searching,
                  onAction: devices.scan,
                )
              else
                ListTile(
                  key: const ValueKey('quads:suchen'),
                  leading: const Icon(Icons.bluetooth_searching),
                  title: Text(tr('Suchen')),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: devices.scan,
                ),
              for (final device in others)
                ListTile(
                  key: ValueKey('quads:${device.id}'),
                  leading: Icon(_roleSymbol(device.role)),
                  title: Text(device.label),
                  subtitle: Text([_roleText(device.role), ?_signal(device.rssi)].join(' · ')),
                  trailing: Text(tr('Koppeln')),
                  onTap: () => devices.pair(device),
                ),
            ],
          ),
          const _HeartRateSection(),
        ],
      ),
    );
  }

  static String? _trainerDetail(TrainerDevices devices) {
    if (devices.trainerState != TrainerLinkState.connected) return null;
    final parts = [
      if (devices.trainerPower case final watts?) '$watts W',
      if (devices.trainerCadence case final cadence?) '${cadence.round()} ${tr('U/min')}',
      if (devices.hasVirtualGears) tr('Schaltung im Trainer'),
    ];
    return parts.isEmpty ? tr('Tritt kurz an zum Prüfen') : parts.join(' · ');
  }

  static String _sensorDetail(SensorStatus sensor) {
    final parts = [
      _roleText(sensor.role),
      if (sensor.power case final watts?) '$watts W',
      if (sensor.cadence case final cadence?) '${cadence.round()} ${tr('U/min')}',
    ];
    final waiting = sensor.state == TrainerLinkState.connected && parts.length == 1;
    return [...parts, if (waiting) tr('dreh die Kurbel zum Prüfen')].join(' · ');
  }

  static String _roleText(TrainerDeviceRole? role) => switch (role) {
    TrainerDeviceRole.trainer => tr('Trainer'),
    TrainerDeviceRole.powerMeter => tr('Wattmesser'),
    TrainerDeviceRole.cadenceSensor => tr('Trittfrequenz'),
    TrainerDeviceRole.controller || null => tr('Controller'),
  };

  static IconData _roleSymbol(TrainerDeviceRole? role) => switch (role) {
    TrainerDeviceRole.trainer => Icons.pedal_bike,
    TrainerDeviceRole.powerMeter || TrainerDeviceRole.cadenceSensor => Icons.sensors,
    TrainerDeviceRole.controller || null => Icons.gamepad_outlined,
  };

  static String? _signal(int? rssi) => switch (rssi) {
    null => null,
    >= -65 => tr('Empfang gut'),
    >= -80 => tr('Empfang mittel'),
    _ => tr('Empfang schwach'),
  };
}

class _HeartRateSection extends ConsumerWidget {
  const _HeartRateSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final heartRate = ref.watch(heartRateMonitorProvider);
    return FormSection(
      header: tr('Puls'),
      children: [
        ListTile(
          key: const ValueKey('quads:pulssender'),
          leading: const Icon(Icons.monitor_heart_outlined),
          title: Text(tr('Pulssender')),
          subtitle: Text([?heartRate.paired?.name, heartRateText(heartRate)].join(' · ')),
          trailing: const DisclosureChevron(),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HeartRateSensorScreen())),
        ),
      ],
    );
  }
}

/// Ein gekoppeltes Gerät in [_PairedSection].
typedef _PairedEntry = ({PairedTrainerDevice paired, TrainerLinkState state, String? detail, VoidCallback onForget});

/// Gekoppelte Geräte einer Art (Trainer, bis zu zwei Controller, eigene Sensoren) mit Stand, Verbinden/Trennen und Vergessen.
class _PairedSection extends StatelessWidget {
  const _PairedSection({
    required this.header,
    required this.symbol,
    required this.entries,
    required this.onConnect,
    required this.onDisconnect,
    this.footer,
  });

  final String header;
  final IconData symbol;
  final List<_PairedEntry> entries;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return FormSection(
        header: header,
        footer: footer,
        children: [
          ListTile(
            leading: Icon(symbol),
            title: Text(tr('Nicht gekoppelt')),
            subtitle: Text(tr('Unten suchen und koppeln')),
          ),
        ],
      );
    }
    final primary = Theme.of(context).colorScheme.primary;
    final alert = AppColors.of(context).alert;
    final several = entries.length > 1;
    final linked = entries.any(
      (entry) => entry.state == TrainerLinkState.connected || entry.state == TrainerLinkState.reconnecting,
    );
    return FormSection(
      header: header,
      footer: footer,
      children: [
        for (final entry in entries)
          Semantics(
            liveRegion: true,
            label: '${entry.paired.name}, ${[trainerLinkText(entry.state), ?entry.detail].join(' · ')}',
            excludeSemantics: true,
            child: ListTile(
              leading: Icon(symbol),
              title: Text(entry.paired.name),
              subtitle: Text([trainerLinkText(entry.state), ?entry.detail].join(' · ')),
            ),
          ),
        if (linked)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: Text(tr('Trennen')),
            textColor: primary,
            iconColor: primary,
            onTap: onDisconnect,
          )
        else
          ListTile(
            enabled: entries.every((entry) => entry.state == TrainerLinkState.disconnected),
            leading: const Icon(Icons.bluetooth_connected),
            title: Text(tr('Verbinden')),
            textColor: primary,
            iconColor: primary,
            onTap: onConnect,
          ),
        for (final entry in entries)
          ListTile(
            leading: Icon(Icons.delete_outline, color: alert),
            // Bei zwei Controllern sagt die Zeile, welcher vergessen wird.
            title: Text(
              several ? tr('„{0}“ vergessen', [entry.paired.name]) : tr('Vergessen'),
              style: TextStyle(color: alert),
            ),
            onTap: entry.onForget,
          ),
      ],
    );
  }
}
