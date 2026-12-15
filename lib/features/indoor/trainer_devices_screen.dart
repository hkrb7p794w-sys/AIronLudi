import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../services/trainer/trainer_transport.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'controller_buttons_screen.dart';
import 'indoor_providers.dart';
import 'indoor_ride_controller.dart';
import 'trainer_calibration_views.dart';

/// Texte zu den Gründen, warum Trainer oder Controller nicht verbunden sind.
extension TrainerProblemText on TrainerProblem {
  String get title => switch (this) {
    TrainerProblem.unsupported => 'Bluetooth wird hier nicht unterstützt',
    TrainerProblem.bluetoothOff => 'Bluetooth ist aus',
    TrainerProblem.permissionDenied => 'Keine Erlaubnis für Bluetooth',
    TrainerProblem.unreachable => 'Gerät nicht erreichbar',
    TrainerProblem.failed => 'Bluetooth meldet einen Fehler',
  };

  String get advice => switch (this) {
    TrainerProblem.unsupported => 'Dieses Gerät hat kein Bluetooth Low Energy.',
    TrainerProblem.bluetoothOff => 'Schalte Bluetooth in den Einstellungen des Telefons ein.',
    TrainerProblem.permissionDenied =>
      'Erlaube Bluetooth („Geräte in der Nähe“) in den Einstellungen des Telefons unter AIronLudi.',
    TrainerProblem.unreachable =>
      'Hat der Trainer Strom? Kurz antreten weckt ihn. Ist die Zwift-App offen, gib ihn dort frei – ein Trainer '
          'verbindet sich nur mit einer App.',
    TrainerProblem.failed => 'Schalte Bluetooth kurz aus und wieder ein.',
  };
}

/// Text zum Verbindungsstand.
String trainerLinkText(TrainerLinkState state) => switch (state) {
  TrainerLinkState.connected => 'Verbunden',
  TrainerLinkState.connecting => 'Verbindet …',
  TrainerLinkState.reconnecting => 'Verbindung unterbrochen, verbindet erneut …',
  TrainerLinkState.disconnected => 'Nicht verbunden',
};

/// AIronQuads › Geräte: Smart-Trainer (FTMS) und Zwift Click koppeln. Solange die Seite offen ist, sind die gekoppelten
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
    final pairedIds = {devices.pairedTrainer?.id, for (final controller in controllers) controller.paired.id};
    final others = devices.found.where((device) => !pairedIds.contains(device.id)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Geräte für AIronQuads')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const FormSection(
            footer:
                'Trainer einschalten und kurz antreten. Am Zwift Click eine Taste drücken, damit er sichtbar wird. '
                'Ist die Zwift-App offen, schließe sie: Trainer und Click verbinden sich nur mit einer App.',
            children: [],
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
            header: 'Trainer',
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
            header: 'Controller',
            symbol: Icons.gamepad_outlined,
            entries: [
              for (final controller in controllers)
                (
                  paired: controller.paired,
                  state: controller.state,
                  detail: controller.state == TrainerLinkState.connected
                      ? (controller.lastKeyAt == null ? 'Drück eine Taste zum Prüfen' : 'Taste erkannt')
                      : null,
                  onForget: () => devices.forget(TrainerDeviceRole.controller, id: controller.paired.id),
                ),
            ],
            onConnect: devices.connectPaired,
            onDisconnect: devices.disconnect,
          ),
          if (controllers.isNotEmpty) FormSection(children: [ControllerButtonsTile(mapping: devices.buttonMapping)]),
          if (devices.hasLeftController)
            FormSection(
              header: 'Linke Hälfte',
              footer: devices.leftKeepAlive
                  ? 'Die App verbindet die linke Hälfte etwa jede Minute kurz neu, damit sie ohne die Zwift-App Tasten '
                        'meldet. Dabei setzt sie je Minute ein bis zwei Sekunden aus. Wenn du die linke Hälfte in der '
                        'Zwift-App freigeschaltet hast, brauchst du das nicht.'
                  : 'Die linke Hälfte meldet sich sonst nur, wenn sie in der Zwift-App freigeschaltet ist (kostenloses '
                        'Konto, etwa einmal am Tag).',
              children: [
                SwitchListTile.adaptive(
                  key: const ValueKey('quads:links-wach'),
                  value: devices.leftKeepAlive,
                  onChanged: devices.setLeftKeepAlive,
                  title: const Text('Ohne Zwift-App betreiben'),
                  subtitle: const Text('Linke Hälfte regelmäßig kurz neu verbinden'),
                ),
              ],
            ),
          FormSection(
            header: 'Geräte in der Nähe',
            footer:
                'Click v2: Koppel beide Hälften, dann schalten beide – rechts „+“ schwerer und „B“ leichter, links „−“ '
                'leichter. Die rechte Hälfte reicht auch allein. Die linke meldet sich sonst nur, wenn sie in der '
                'Zwift-App freigeschaltet ist (kostenloses Konto, etwa einmal am Tag) – oder stell oben „Ohne Zwift-App '
                'betreiben“ an.',
            children: [
              if (devices.isScanning)
                const LoadingNotice(text: 'Suche läuft …')
              else if (devices.hasScanned && others.isEmpty && problem == null)
                EmptyNotice(
                  text: 'Kein Trainer und kein Controller gefunden.',
                  action: 'Erneut suchen',
                  icon: Icons.bluetooth_searching,
                  onAction: devices.scan,
                )
              else
                ListTile(
                  key: const ValueKey('quads:suchen'),
                  leading: const Icon(Icons.bluetooth_searching),
                  title: const Text('Suchen'),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: devices.scan,
                ),
              for (final device in others)
                ListTile(
                  key: ValueKey('quads:${device.id}'),
                  leading: Icon(device.role == TrainerDeviceRole.trainer ? Icons.pedal_bike : Icons.gamepad_outlined),
                  title: Text(device.label),
                  subtitle: Text(
                    [
                      device.role == TrainerDeviceRole.trainer ? 'Trainer' : 'Controller',
                      ?_signal(device.rssi),
                    ].join(' · '),
                  ),
                  trailing: const Text('Koppeln'),
                  onTap: () => devices.pair(device),
                ),
            ],
          ),
        ],
      ),
    );
  }

  static String? _trainerDetail(TrainerDevices devices) {
    if (devices.trainerState != TrainerLinkState.connected) return null;
    final parts = [
      if (devices.power case final watts?) '$watts W',
      if (devices.cadence case final cadence?) '${cadence.round()} U/min',
      if (devices.hasVirtualGears) 'Schaltung im Trainer',
    ];
    return parts.isEmpty ? 'Tritt kurz an zum Prüfen' : parts.join(' · ');
  }

  static String? _signal(int? rssi) => switch (rssi) {
    null => null,
    >= -65 => 'Empfang gut',
    >= -80 => 'Empfang mittel',
    _ => 'Empfang schwach',
  };
}

/// Ein gekoppeltes Gerät in [_PairedSection].
typedef _PairedEntry = ({PairedTrainerDevice paired, TrainerLinkState state, String? detail, VoidCallback onForget});

/// Gekoppelte Geräte einer Art (Trainer bzw. bis zu zwei Controller) mit Stand, Verbinden/Trennen und Vergessen.
class _PairedSection extends StatelessWidget {
  const _PairedSection({
    required this.header,
    required this.symbol,
    required this.entries,
    required this.onConnect,
    required this.onDisconnect,
  });

  final String header;
  final IconData symbol;
  final List<_PairedEntry> entries;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return FormSection(
        header: header,
        children: [
          ListTile(
            leading: Icon(symbol),
            title: const Text('Nicht gekoppelt'),
            subtitle: const Text('Unten suchen und koppeln'),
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
            title: const Text('Trennen'),
            textColor: primary,
            iconColor: primary,
            onTap: onDisconnect,
          )
        else
          ListTile(
            enabled: entries.every((entry) => entry.state == TrainerLinkState.disconnected),
            leading: const Icon(Icons.bluetooth_connected),
            title: const Text('Verbinden'),
            textColor: primary,
            iconColor: primary,
            onTap: onConnect,
          ),
        for (final entry in entries)
          ListTile(
            leading: Icon(Icons.delete_outline, color: alert),
            // Bei zwei Controllern sagt die Zeile, welcher vergessen wird.
            title: Text(several ? '„${entry.paired.name}“ vergessen' : 'Vergessen', style: TextStyle(color: alert)),
            onTap: entry.onForget,
          ),
      ],
    );
  }
}
