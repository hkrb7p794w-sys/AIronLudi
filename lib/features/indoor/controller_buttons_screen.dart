import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../services/trainer/trainer_devices.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Name eines Befehls für Controller-Tasten.
String controllerActionLabel(ControllerAction? action) => switch (action) {
  ControllerAction.shiftUp => 'Schwerer',
  ControllerAction.shiftDown => 'Leichter',
  ControllerAction.pauseResume => 'Pause / Weiter',
  ControllerAction.fuelTaken => 'Verpflegung abhaken',
  ControllerAction.announce => 'Ansage wiederholen',
  null => 'Nichts',
};

/// Name einer Taste. Die Namen folgen der Stelle im Bitfeld; welche Taste welche ist, zeigt das Drücken.
String zwiftButtonLabel(ZwiftButton button) => switch (button) {
  ZwiftButton.left => 'Steuerkreuz links',
  ZwiftButton.up => 'Steuerkreuz oben',
  ZwiftButton.right => 'Steuerkreuz rechts',
  ZwiftButton.down => 'Steuerkreuz unten',
  ZwiftButton.a => 'Taste A',
  ZwiftButton.b => 'Taste B',
  ZwiftButton.y => 'Taste Y',
  ZwiftButton.z => 'Taste Z',
  ZwiftButton.shiftUpLeft => 'Schalttaste links oben',
  ZwiftButton.shiftDownLeft => 'Schalttaste links unten',
  ZwiftButton.powerUpLeft => 'Seitentaste links',
  ZwiftButton.powerLeft => 'Ein/Aus links',
  ZwiftButton.shiftUpRight => 'Schalttaste rechts oben',
  ZwiftButton.shiftDownRight => 'Schalttaste rechts unten',
  ZwiftButton.powerUpRight => 'Seitentaste rechts',
  ZwiftButton.powerRight => 'Ein/Aus rechts',
  ZwiftButton.plus => 'Taste „+“',
  ZwiftButton.minus => 'Taste „−“',
};

/// Kurzfassung einer Belegung („Kurz: Leichter · Lang: Pause / Weiter“).
String buttonBindingText(ButtonBinding binding) => switch (binding) {
  ButtonBinding(short: null, long: null) => 'Nicht belegt',
  ButtonBinding(:final short, long: null) => 'Kurz: ${controllerActionLabel(short)}',
  ButtonBinding(:final short, :final long) =>
    'Kurz: ${controllerActionLabel(short)} · Lang: ${controllerActionLabel(long)}',
};

/// AIronQuads › Geräte › Tasten belegen (Auftrag vom 14.12.2026, Punkt 4): Taste am Controller drücken, dann wählen,
/// was sie kurz gedrückt und lang gehalten bewirkt.
class ControllerButtonsScreen extends ConsumerStatefulWidget {
  const ControllerButtonsScreen({super.key});

  @override
  ConsumerState<ControllerButtonsScreen> createState() => _ControllerButtonsScreenState();
}

class _ControllerButtonsScreenState extends ConsumerState<ControllerButtonsScreen> {
  late final TrainerDevices _devices = ref.read(trainerDevicesProvider);
  StreamSubscription<ZwiftButton>? _presses;
  final _seen = <ZwiftButton>[];
  ZwiftButton? _last;

  @override
  void initState() {
    super.initState();
    _devices.acquire();
    _presses = _devices.presses.listen((button) {
      if (!mounted) return;
      setState(() {
        _last = button;
        if (!_seen.contains(button)) _seen.add(button);
      });
    });
  }

  @override
  void dispose() {
    unawaited(_presses?.cancel());
    _devices.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(trainerDevicesProvider);
    final mapping = devices.buttonMapping;
    final connected = devices.controllers.any((controller) => controller.state == TrainerLinkState.connected);
    final rows = [
      ..._seen,
      for (final button in ZwiftButton.values)
        if (mapping.customized.contains(button) && !_seen.contains(button)) button,
    ];
    final primary = Theme.of(context).colorScheme.primary;
    final last = _last;
    return Scaffold(
      appBar: AppBar(title: const Text('Tasten belegen')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer:
                'Drück am Controller die Taste, die du belegen willst – sie erscheint hier. Ohne Belegung gilt: '
                'rechts „+“ schwerer, „B“ und links „−“ leichter.',
            children: [
              Semantics(
                liveRegion: true,
                child: ListTile(
                  key: const ValueKey('quads:taste-zuletzt'),
                  leading: const Icon(Icons.gamepad_outlined),
                  title: Text(last == null ? 'Drück eine Taste am Controller' : 'Gedrückt: ${zwiftButtonLabel(last)}'),
                  subtitle: connected
                      ? null
                      : const Text('Kein Controller verbunden. Drück eine Taste, um ihn zu wecken.'),
                ),
              ),
            ],
          ),
          if (rows.isNotEmpty)
            FormSection(
              header: 'Belegung',
              children: [
                for (final button in rows)
                  ListTile(
                    key: ValueKey('quads:taste-${button.name}'),
                    selected: button == last,
                    title: Text(zwiftButtonLabel(button)),
                    subtitle: Text(buttonBindingText(mapping.of(button))),
                    trailing: const DisclosureChevron(),
                    onTap: () =>
                        Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => ButtonBindingScreen(button: button))),
                  ),
              ],
            ),
          if (!mapping.isStandard)
            FormSection(
              children: [
                ListTile(
                  key: const ValueKey('quads:tasten-vorgabe'),
                  leading: const Icon(Icons.restore),
                  title: const Text('Vorgabe wiederherstellen'),
                  textColor: primary,
                  iconColor: primary,
                  onTap: () => devices.setButtonMapping(ControllerMapping.standard),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Belegung einer Taste: kurz drücken und lang halten, je eine Auswahl mit Häkchen.
class ButtonBindingScreen extends ConsumerWidget {
  const ButtonBindingScreen({super.key, required this.button});

  final ZwiftButton button;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(trainerDevicesProvider);
    final binding = devices.buttonMapping.of(button);
    void set(ButtonBinding next) =>
        unawaited(devices.setButtonMapping(devices.buttonMapping.withBinding(button, next)));
    return Scaffold(
      appBar: AppBar(title: Text(zwiftButtonLabel(button))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          _ActionChoices(
            header: 'Kurz drücken',
            name: 'kurz',
            selected: binding.short,
            onSelect: (action) => set(ButtonBinding(short: action, long: binding.long)),
          ),
          _ActionChoices(
            header: 'Lang halten',
            footer:
                'Länger als 0,6 s halten. Mit einer Belegung hier wirkt kurzes Drücken erst beim Loslassen, damit die '
                'App kurz und lang unterscheiden kann.',
            name: 'lang',
            selected: binding.long,
            onSelect: (action) => set(ButtonBinding(short: binding.short, long: action)),
          ),
        ],
      ),
    );
  }
}

/// „Nichts“ und alle Befehle; der gewählte mit Häkchen.
class _ActionChoices extends StatelessWidget {
  const _ActionChoices({
    required this.header,
    required this.name,
    required this.selected,
    required this.onSelect,
    this.footer,
  });

  final String header;
  final String? footer;
  final String name;
  final ControllerAction? selected;
  final ValueChanged<ControllerAction?> onSelect;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return FormSection(
      header: header,
      footer: footer,
      children: [
        for (final action in <ControllerAction?>[null, ...ControllerAction.values])
          Semantics(
            selected: action == selected,
            child: ListTile(
              key: ValueKey('quads:taste-$name-${action?.name ?? 'nichts'}'),
              title: Text(controllerActionLabel(action)),
              trailing: action == selected ? Icon(Icons.check, color: primary) : null,
              onTap: () => onSelect(action),
            ),
          ),
      ],
    );
  }
}

/// Zeile unter „Controller“ in den Geräten, die zu [ControllerButtonsScreen] führt.
class ControllerButtonsTile extends StatelessWidget {
  const ControllerButtonsTile({super.key, required this.mapping});

  final ControllerMapping mapping;

  @override
  Widget build(BuildContext context) => ListTile(
    key: const ValueKey('quads:tasten'),
    leading: const Icon(Icons.tune),
    title: const Text('Tasten belegen'),
    subtitle: Text(
      mapping.isStandard ? 'Schalten wie vorgegeben' : 'Eigene Belegung',
      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
    ),
    trailing: const DisclosureChevron(),
    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ControllerButtonsScreen())),
  );
}
