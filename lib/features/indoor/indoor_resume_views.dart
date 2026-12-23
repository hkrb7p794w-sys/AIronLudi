import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_pacing_views.dart';
import 'indoor_providers.dart';
import 'indoor_route_views.dart';

/// Voraussichtliche Fahrzeit in Sekunden bei 75 % der eigenen FTP (ohne FTP 200 W) mit Gewicht und Radtyp.
final rideTimeProvider = Provider<int Function(GradeProfile profile)>((ref) {
  final ftp = ref.watch(indoorFtpProvider) ?? 200;
  final setup = ref.watch(indoorSetupProvider);
  return (profile) => profile.seconds(ftp: ftp, setup: setup);
});

/// Zeit für die Zeile einer Strecke, z. B. „≈ 2:35 h“.
String rideTimeLabel(int seconds) => '≈ ${pacingDuration(seconds)}';

/// Eckdaten einer gespeicherten Strecke mit Fahrzeit, z. B. „90,2 km · 1100 hm · ≈ 3:05 h“.
String savedRouteFacts(SavedIndoorRoute saved, int Function(GradeProfile profile) time) => [
  routeFacts(length: saved.length, gain: saved.elevationGain, isLoop: saved.isLoop),
  rideTimeLabel(time(saved.grades)),
].join(' · ');

/// Dasselbe für eine geteilte Strecke; hier sind nur Länge und Höhenmeter bekannt.
String sharedRouteFacts(SharedRoute shared, int Function(GradeProfile profile) time) => [
  routeFacts(length: shared.length, gain: shared.elevationGain, isLoop: shared.isLoop),
  rideTimeLabel(time(GradeProfile.approximate(length: shared.length, gain: shared.elevationGain))),
].join(' · ');

String _km(double meters) => GermanFormat.decimal(meters / 1000);

/// Rest einer angefangenen Strecke, z. B. „noch 36,2 km · ≈ 1:12 h“.
String _restLabel(RouteProgress progress, int Function(GradeProfile profile) time) =>
    ['noch ${_km(progress.remaining)} km', if (progress.rest case final rest?) rideTimeLabel(time(rest))].join(' · ');

/// AIronQuads › Weiterfahren (Wunsch vom 23.12.2026): angefangene Strecken mit Stand, zuletzt gefahrene zuerst. Fehlt
/// ganz, wenn keine angefangen ist.
class IndoorResumeSection extends ConsumerWidget {
  const IndoorResumeSection({super.key, required this.onOpen});

  /// Öffnet die Vorschau der Strecke, „Weiterfahren“ ist dort schon gewählt.
  final ValueChanged<SavedIndoorRoute> onOpen;

  /// Höchstens so viele Strecken; ältere stehen weiter unter „Strecken“.
  static const shown = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(routeProgressProvider);
    if (progress.isEmpty) return const SizedBox.shrink();
    final time = ref.watch(rideTimeProvider);
    final open = [
      for (final route in ref.watch(indoorRoutesProvider).value ?? const <SavedIndoorRoute>[])
        if (progress[route.id] case final stand?) (route: route, stand: stand),
    ]..sort((a, b) => b.stand.date.compareTo(a.stand.date));
    if (open.isEmpty) return const SizedBox.shrink();
    return FormSection(
      header: 'Weiterfahren',
      children: [
        for (final (:route, :stand) in open.take(shown))
          ListTile(
            key: ValueKey('quads:weiter:${route.id}'),
            leading: const Icon(Icons.flag_circle_outlined),
            title: Text(route.title),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: LiquidSpacing.xs,
              children: [
                Text('Bei km ${_km(stand.meters)} von ${_km(stand.length)} · ${_restLabel(stand, time)}'),
                LiquidProgressBar(value: stand.share, semanticsLabel: 'Gefahren'),
              ],
            ),
            trailing: const DisclosureChevron(),
            onTap: () => onOpen(route),
          ),
      ],
    );
  }
}

/// Vorschau einer angefangenen Strecke: von vorn oder ab dem gemerkten Kilometer.
class IndoorResumeChoice extends ConsumerWidget {
  const IndoorResumeChoice({
    super.key,
    required this.progress,
    required this.goal,
    required this.onGoal,
    required this.onForget,
  });

  final RouteProgress progress;
  final RideGoal goal;
  final ValueChanged<RideGoal> onGoal;

  /// Stand löschen.
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final km = _km(progress.meters);
    final resuming = goal == progress.goal;
    return FormSection(
      header: 'Weiterfahren',
      footer: 'Gemerkt wird, wie weit du vom Anfang an gekommen bist. Am Ende der Strecke verschwindet der Stand.',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SegmentedButton<bool>(
            key: const ValueKey('quads:weiter-wahl'),
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: [
              const ButtonSegment(value: false, label: Text('Von vorn')),
              ButtonSegment(value: true, label: Text('Ab km $km')),
            ],
            // Eine eigene Wahl unter „Wie weit?“ ist weder das eine noch das andere.
            selected: {if (resuming) true else if (goal.start <= 0) false},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              onGoal(selection.first ? progress.goal : const RideGoal.whole());
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Text(
            'Zuletzt bei km $km aufgehört, ${_restLabel(progress, ref.watch(rideTimeProvider))}.',
            key: const ValueKey('quads:weiter-text'),
            style: AppText.body(context),
          ),
        ),
        ListTile(
          key: const ValueKey('quads:weiter-loeschen'),
          leading: const Icon(Icons.restart_alt),
          title: const Text('Stand löschen'),
          onTap: onForget,
        ),
      ],
    );
  }
}
