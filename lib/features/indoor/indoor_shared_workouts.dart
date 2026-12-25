import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import '../account/account_views.dart';
import 'indoor_providers.dart';
import 'indoor_workout_views.dart';
import 'workout_library_screen.dart';

/// Geteilte Workouts (eigene und die der Freunde); `null` ohne Konto.
final sharedWorkoutsProvider = FutureProvider.autoDispose<List<SharedWorkout>?>((ref) async {
  final service = ref.watch(sharedWorkoutServiceProvider);
  if (!service.isAvailable) return null;
  return service.list();
});

/// Was ist passiert, was kann ich tun.
String sharedWorkoutError(Object error) => switch (error) {
  AINetworkError(:final message) => tr('{0}. Prüfe die Verbindung und versuche es noch einmal.', [message]),
  AIClientError(:final message) => message,
  _ => tr('Geteilte Workouts sind gerade nicht erreichbar. Prüfe die Verbindung und versuche es noch einmal.'),
};

/// Eigene Workouts › Von Freunden: ansehen und bei sich speichern.
class SharedWorkoutsSection extends ConsumerWidget {
  const SharedWorkoutsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shared = ref.watch(sharedWorkoutsProvider);
    final saved = ref.watch(customWorkoutsProvider);
    final ftp = ref.watch(indoorFtpProvider) ?? 200;
    return FormSection(
      header: tr('Von Freunden'),
      footer: tr('Eigene Workouts teilst du beim Bearbeiten mit „Mit Freunden teilen“.'),
      children: switch (shared) {
        AsyncData(value: null) => [
          EmptyNotice(
            text: tr('Mit einem Konto siehst du Workouts deiner Freunde und teilst deine.'),
            action: tr('Anmelden'),
            icon: Icons.group_outlined,
            onAction: () => presentAccountAuth(context, AccountAuthMode.login),
          ),
        ],
        AsyncData(:final value?) => switch (SharedWorkout.missing(value, saved)) {
          final missing when missing.isEmpty => [
            EmptyNotice(
              text: tr('Keine neuen Workouts von Freunden.'),
              action: tr('Neu laden'),
              icon: Icons.refresh,
              onAction: () => ref.invalidate(sharedWorkoutsProvider),
            ),
          ],
          final missing => [
            for (final item in missing)
              ListTile(
                key: ValueKey('quads:freunde-workout:${item.workout.id}'),
                leading: const Icon(Icons.group_outlined),
                title: Text(item.workout.title),
                subtitle: Text(
                  '${item.mine ? tr('von dir') : tr('von {0}', [item.byName])} · ${customWorkoutCaption(item.workout, ftp: ftp)}',
                ),
                trailing: const DisclosureChevron(),
                onTap: () => unawaited(
                  showWorkoutPreview(
                    context,
                    item.workout,
                    note: item.mine ? null : tr('Geteilt von {0}', [item.byName]),
                    canRide: false,
                  ),
                ),
              ),
          ],
        },
        AsyncError(:final error) => [
          ErrorNotice(
            title: tr('Workouts von Freunden nicht geladen'),
            message: sharedWorkoutError(error),
            onRetry: () => ref.invalidate(sharedWorkoutsProvider),
          ),
        ],
        _ => [const LoadingNotice()],
      },
    );
  }
}

/// Beim Bearbeiten: Schalter „Mit Freunden teilen“. Ohne Konto oder ohne Liste vom Server mit dem, was zu tun ist.
class ShareWorkoutTile extends ConsumerStatefulWidget {
  const ShareWorkoutTile({super.key, required this.workout});

  /// Gespeicherter Stand (geteilt wird, was gesichert ist).
  final CustomWorkout workout;

  @override
  ConsumerState<ShareWorkoutTile> createState() => _ShareWorkoutTileState();
}

class _ShareWorkoutTileState extends ConsumerState<ShareWorkoutTile> {
  var _busy = false;

  Future<void> _set(bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(sharedWorkoutServiceProvider);
    setState(() => _busy = true);
    try {
      await (on ? service.share(widget.workout) : service.unshare(widget.workout.id));
      if (!mounted) return;
      ref.invalidate(sharedWorkoutsProvider);
      await ref.read(sharedWorkoutsProvider.future);
    } on Object catch (error) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('${on ? tr('Nicht geteilt') : tr('Teilen nicht beendet')}. ${sharedWorkoutError(error)}'),
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(sharedWorkoutsProvider);
    final list = shared.value;
    final available = shared.hasValue && list != null;
    return SwitchListTile.adaptive(
      key: const ValueKey('quads:workout-teilen'),
      value: isWorkoutShared(list, widget.workout.id),
      onChanged: available && !_busy ? (on) => unawaited(_set(on)) : null,
      secondary: const Icon(Icons.group_outlined),
      title: Text(tr('Mit Freunden teilen')),
      subtitle: Text(
        available
            ? tr('Freunde sehen Name und Abschnitte, nicht deine FTP.')
            : shared.hasError
            ? sharedWorkoutError(shared.error!)
            : shared.isLoading
            ? tr('Wird geladen …')
            : tr('Dafür brauchst du ein Konto (Ich › Konto).'),
      ),
    );
  }
}

bool isWorkoutShared(List<SharedWorkout>? shared, String id) =>
    shared?.any((item) => item.mine && item.id == SharedWorkout.serverId(id)) ?? false;
