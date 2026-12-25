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
  ControllerAction.shiftUp => tr('Schwerer'),
  ControllerAction.shiftDown => tr('Leichter'),
  ControllerAction.pauseResume => tr('Pause / Weiter'),
  ControllerAction.fuelTaken => tr('Verpflegung abhaken'),
  ControllerAction.announce => tr('Ansage wiederholen'),
  null => tr('Nichts'),
};

/// Name einer Taste. Die Namen folgen der Stelle im Bitfeld; welche Taste welche ist, zeigt das Drücken.
String zwiftButtonLabel(ZwiftButton button) => switch (button) {
  ZwiftButton.left => tr('Steuerkreuz links'),
  ZwiftButton.up => tr('Steuerkreuz oben'),
  ZwiftButton.right => tr('Steuerkreuz rechts'),
  ZwiftButton.down => tr('Steuerkreuz unten'),
  ZwiftButton.a => tr('Taste A'),
  ZwiftButton.b => tr('Taste B'),
  ZwiftButton.y => tr('Taste Y'),
  ZwiftButton.z => tr('Taste Z'),
  ZwiftButton.shiftUpLeft => tr('Schalttaste links oben'),
  ZwiftButton.shiftDownLeft => tr('Schalttaste links unten'),
  ZwiftButton.powerUpLeft => tr('Seitentaste links'),
  ZwiftButton.powerLeft => tr('Ein/Aus links'),
  ZwiftButton.shiftUpRight => tr('Schalttaste rechts oben'),
  ZwiftButton.shiftDownRight => tr('Schalttaste rechts unten'),
  ZwiftButton.powerUpRight => tr('Seitentaste rechts'),
  ZwiftButton.powerRight => tr('Ein/Aus rechts'),
  ZwiftButton.plus => tr('Taste „+“'),
  ZwiftButton.minus => tr('Taste „−“'),
};

/// Kurzfassung einer Belegung („Kurz: Leichter · Lang: Pause / Weiter“).
String buttonBindingText(ButtonBinding binding) => switch (binding) {
  ButtonBinding(short: null, long: null) => tr('Nicht belegt'),
  ButtonBinding(:final short, long: null) => tr('Kurz: {0}', [controllerActionLabel(short)]),
  ButtonBinding(:final short, :final long) => tr('Kurz: {0} · Lang: {1}', [
    controllerActionLabel(short),
    controllerActionLabel(long),
  ]),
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
      appBar: AppBar(title: Text(tr('Tasten belegen'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr(
              'Drück am Controller die Taste, die du belegen willst – sie erscheint hier. Ohne Belegung gilt: '
              'rechts „+“ schwerer, „B“ und links „−“ leichter.',
            ),
            children: [
              Semantics(
                liveRegion: true,
                child: ListTile(
                  key: const ValueKey('quads:taste-zuletzt'),
                  leading: const Icon(Icons.gamepad_outlined),
                  title: Text(
                    last == null ? tr('Drück eine Taste am Controller') : tr('Gedrückt: {0}', [zwiftButtonLabel(last)]),
                  ),
                  subtitle: connected
                      ? null
                      : Text(tr('Kein Controller verbunden. Drück eine Taste, um ihn zu wecken.')),
                ),
              ),
            ],
          ),
          if (rows.isNotEmpty)
            FormSection(
              header: tr('Belegung'),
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
                  title: Text(tr('Vorgabe wiederherstellen')),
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
            header: tr('Kurz drücken'),
            name: 'kurz',
            selected: binding.short,
            onSelect: (action) => set(ButtonBinding(short: action, long: binding.long)),
          ),
          _ActionChoices(
            header: tr('Lang halten'),
            footer: tr(
              'Länger als 0,6 s halten. Mit einer Belegung hier wirkt kurzes Drücken erst beim Loslassen, damit die '
              'App kurz und lang unterscheiden kann.',
            ),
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
    title: Text(tr('Tasten belegen')),
    subtitle: Text(
      mapping.isStandard ? tr('Schalten wie vorgegeben') : tr('Eigene Belegung'),
      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
    ),
    trailing: const DisclosureChevron(),
    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ControllerButtonsScreen())),
  );
}
