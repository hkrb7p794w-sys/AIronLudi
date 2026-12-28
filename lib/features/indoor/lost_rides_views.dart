import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/trainer/ride_restore.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';

/// AIronQuads: Fahrten zurückholen, die im Verlauf fehlen (Entscheidung vom 22.12.2026). Nur zu sehen, wenn es welche
/// gibt.
class LostRidesSection extends ConsumerWidget {
  const LostRidesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rides = ref.watch(lostRidesProvider).value ?? const [];
    if (rides.isEmpty) return const SizedBox.shrink();
    return FormSection(
      header: tr('Fehlende Fahrten'),
      children: [
        ListTile(
          key: const ValueKey('quads:fehlende'),
          leading: const Icon(Icons.restore),
          title: Text(
            rides.length == 1 ? tr('1 Fahrt fehlt im Verlauf') : tr('{0} Fahrten fehlen im Verlauf', [rides.length]),
          ),
          subtitle: Text(tr('Die Aufzeichnung liegt noch auf diesem Gerät. Ansehen und zurückholen.')),
          trailing: const DisclosureChevron(),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LostRidesScreen(rides: rides))),
        ),
      ],
    );
  }
}

class LostRidesScreen extends ConsumerStatefulWidget {
  const LostRidesScreen({super.key, required this.rides});

  final List<LostRide> rides;

  @override
  ConsumerState<LostRidesScreen> createState() => _LostRidesScreenState();
}

class _LostRidesScreenState extends ConsumerState<LostRidesScreen> {
  late final _chosen = {for (final ride in widget.rides) ride.id};
  bool _busy = false;
  String? _error;

  List<LostRide> get _selection => [
    for (final ride in widget.rides)
      if (_chosen.contains(ride.id)) ride,
  ];

  Future<void> _run(Future<void> Function(RideRestore restore) action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await action(ref.read(rideRestoreProvider));
      ref.invalidate(lostRidesProvider);
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(content: Text(done)));
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = userErrorText(error, tr('Das hat nicht geklappt. Bitte versuche es noch einmal.'));
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _chosen.length;
    final enabled = !_busy && count > 0;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Fehlende Fahrten'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr(
              'Zurückgeholte Fahrten stehen mit Watt, Puls und Runden wieder im Verlauf. Nur der frühere Name fehlt. '
              'Hast du eine Fahrt absichtlich gelöscht, wähle sie ab oder blende sie aus.',
            ),
            children: [
              for (final ride in widget.rides)
                CheckboxListTile(
                  key: ValueKey('quads:fehlt-${ride.id}'),
                  value: _chosen.contains(ride.id),
                  title: Text(GermanFormat.date(CalendarDay.fromDate(ride.recording.start.toLocal()))),
                  subtitle: Text(_caption(ride.recording)),
                  onChanged: _busy
                      ? null
                      : (on) => setState(() => on ?? false ? _chosen.add(ride.id) : _chosen.remove(ride.id)),
                ),
            ],
          ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page),
              child: Text(
                tr('Das hat nicht geklappt: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]),
                style: AppText.footnote(context).copyWith(color: AppColors.of(context).alert),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(LiquidSpacing.page),
            child: FilledButton(
              key: const ValueKey('quads:zurueckholen'),
              onPressed: enabled
                  ? () => _run((restore) => restore.restore(_selection), tr('Die Fahrten stehen wieder im Verlauf.'))
                  : null,
              child: Text(count == 1 ? tr('1 Fahrt zurückholen') : tr('{0} Fahrten zurückholen', [count])),
            ),
          ),
          FormSection(
            children: [
              ListTile(
                key: const ValueKey('quads:ausblenden'),
                leading: const Icon(Icons.visibility_off_outlined),
                title: Text(tr('Auswahl nicht mehr anbieten')),
                enabled: enabled,
                onTap: () =>
                    _run((restore) => restore.ignore(_selection), tr('Die Fahrten werden nicht mehr angeboten.')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _caption(RideRecording ride) {
    final start = ride.start.toLocal();
    final summary = ride.summary;
    return [
      tr('{0} Uhr', [GermanFormat.clock(start.hour, start.minute, padded: true)]),
      tr('{0} min', [(ride.timerSeconds / 60).round()]),
      Units.text('${GermanFormat.decimal(summary.distanceMeters / 1000)} km'),
      if (summary.averagePower case final watts?) GermanFormat.average('$watts W'),
    ].join(' · ');
  }
}
