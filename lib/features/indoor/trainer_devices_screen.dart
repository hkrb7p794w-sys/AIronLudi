import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../services/trainer/trainer_transport.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';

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

/// Rolle › Geräte: Smart-Trainer (FTMS) und Zwift Click koppeln. Solange die Seite offen ist, sind die gekoppelten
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

  void _retry() => _devices.pairedTrainer != null && _devices.trainerState == TrainerLinkState.disconnected
      ? _devices.connectPaired()
      : _devices.scan();

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(trainerDevicesProvider);
    final problem = devices.problem;
    final pairedIds = {devices.pairedTrainer?.id, devices.pairedController?.id};
    final others = devices.found.where((device) => !pairedIds.contains(device.id)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Geräte der Rolle')),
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
            paired: devices.pairedTrainer,
            state: devices.trainerState,
            detail: _trainerDetail(devices),
            onConnect: devices.connectPaired,
            onDisconnect: devices.disconnect,
            onForget: () => devices.forget(TrainerDeviceRole.trainer),
          ),
          _PairedSection(
            header: 'Controller',
            symbol: Icons.gamepad_outlined,
            paired: devices.pairedController,
            state: devices.controllerState,
            detail: devices.controllerState == TrainerLinkState.connected
                ? (devices.lastKeyAt == null ? 'Drück eine Taste zum Prüfen' : 'Taste erkannt')
                : null,
            onConnect: devices.connectPaired,
            onDisconnect: devices.disconnect,
            onForget: () => devices.forget(TrainerDeviceRole.controller),
          ),
          FormSection(
            header: 'Geräte in der Nähe',
            footer:
                'Click v2: Die rechte Hälfte reicht – „+“ schaltet schwerer, „B“ leichter. Die linke Hälfte meldet sich '
                'nur, wenn sie in der Zwift-App freigeschaltet ist (kostenloses Konto, etwa einmal am Tag).',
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
                  key: const ValueKey('rolle:suchen'),
                  leading: const Icon(Icons.bluetooth_searching),
                  title: const Text('Suchen'),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: devices.scan,
                ),
              for (final device in others)
                ListTile(
                  key: ValueKey('rolle:${device.id}'),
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

class _PairedSection extends StatelessWidget {
  const _PairedSection({
    required this.header,
    required this.symbol,
    required this.paired,
    required this.state,
    required this.detail,
    required this.onConnect,
    required this.onDisconnect,
    required this.onForget,
  });

  final String header;
  final IconData symbol;
  final PairedTrainerDevice? paired;
  final TrainerLinkState state;
  final String? detail;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final paired = this.paired;
    if (paired == null) {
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
    final status = [trainerLinkText(state), ?detail].join(' · ');
    return FormSection(
      header: header,
      children: [
        Semantics(
          liveRegion: true,
          label: '${paired.name}, $status',
          excludeSemantics: true,
          child: ListTile(leading: Icon(symbol), title: Text(paired.name), subtitle: Text(status)),
        ),
        FormSection.rowDivider(leading: true),
        if (state == TrainerLinkState.connected || state == TrainerLinkState.reconnecting)
          ListTile(
            leading: const Icon(Icons.link_off),
            title: const Text('Trennen'),
            textColor: primary,
            iconColor: primary,
            onTap: onDisconnect,
          )
        else
          ListTile(
            enabled: state == TrainerLinkState.disconnected,
            leading: const Icon(Icons.bluetooth_connected),
            title: const Text('Verbinden'),
            textColor: primary,
            iconColor: primary,
            onTap: onConnect,
          ),
        FormSection.rowDivider(leading: true),
        ListTile(
          leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
          title: Text('Vergessen', style: TextStyle(color: AppColors.of(context).alert)),
          onTap: onForget,
        ),
      ],
    );
  }
}
