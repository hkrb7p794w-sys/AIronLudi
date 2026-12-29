import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/day_change.dart';
import '../../services/providers.dart';
import '../../ui/platform_names.dart';
import '../../ui/state_views.dart';
import '../settings/data_sources_screen.dart';

String get _sources =>
    AppTerms.pick(tr('von Garmin, WHOOP oder aus {0}', [healthStoreName]), tr('aus {0}', [healthStoreName]));

String get healthSourcesText => tr(
  'Noch keine Werte: Sie kommen {0}, wenn deine Uhr dort hineinschreibt; ohne Uhr kannst du Trainings aufzeichnen oder '
  'nachtragen und die HRV mit einem Pulsgurt messen.',
  [_sources],
);

String get nightSourcesText => tr('Werte der Nacht kommen {0}, wenn deine Uhr dort hineinschreibt.', [_sources]);

String get sleepSourcesText => tr(
  'Noch keine Schlafdaten von drei Nächten: Sie kommen {0}, wenn deine Uhr dort hineinschreibt; ohne Uhr kannst du nur '
  'Trainings aufzeichnen oder nachtragen und die HRV mit einem Pulsgurt messen.',
  [_sources],
);

String get trainingSourcesText => tr(
  'Noch keine Trainings für die Kurve: Sie kommen {0}, wenn deine Uhr dort hineinschreibt; ohne Uhr kannst du sie '
  'aufzeichnen, auch mit Pulsgurt, oder nachtragen.',
  [_sources],
);

String noValuesText({required int days}) => tr('Seit {0} Tagen keine Werte.', [days]);

class ConnectSourceNotice extends StatelessWidget {
  const ConnectSourceNotice({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => EmptyNotice(
    text: text,
    action: tr('Quelle verbinden'),
    icon: Icons.link,
    onAction: () =>
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DataSourcesScreen()))),
  );
}

class ReportedTodayNote extends ConsumerWidget {
  const ReportedTodayNote({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(currentDayProvider);
    final isReported = ref.watch(coachSettingsProvider.select((settings) => settings.morningChecks.on(today) != null));
    if (!isReported) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.edit_note),
      title: Text(tr('Deine Angabe von heute steht auf „Heute“ und im Morgenbericht.')),
    );
  }
}

class MissingValuesNotice extends ConsumerWidget {
  const MissingValuesNotice({
    super.key,
    required this.loaded,
    required this.unconnected,
    required this.connected,
    required this.onFetch,
  });

  final bool loaded;
  final String unconnected;
  final String connected;
  final Future<void> Function() onFetch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:hasSource, :syncing, :error) = ref.watch(
      appModelProvider.select(
        (model) => (hasSource: model.connectedSources.isNotEmpty, syncing: model.isSyncing, error: model.lastError),
      ),
    );
    if (!loaded) return ListTile(title: Text(tr('Werte werden geladen …')));
    if (!hasSource) return ConnectSourceNotice(text: unconnected);
    void fetch() => unawaited(onFetch());
    if (error != null) {
      return ErrorNotice(title: tr('Abruf hat nicht geklappt'), message: error, onRetry: fetch, busy: syncing);
    }
    return EmptyNotice(
      text: connected,
      action: syncing ? tr('Wird abgerufen …') : tr('Erneut abrufen'),
      icon: Icons.refresh,
      onAction: fetch,
    );
  }
}
