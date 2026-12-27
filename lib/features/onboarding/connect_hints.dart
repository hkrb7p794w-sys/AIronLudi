import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/platform_names.dart';

class ConnectHints extends ConsumerWidget {
  const ConnectHints({super.key, required this.providers});

  final Iterable<DataProvider> providers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(appModelProvider);
    return FormSection(
      header: tr('Verbinden'),
      children: [
        for (final provider in providers)
          if (switch (provider) {
                DataProvider.garmin when ref.watch(editionProvider).hasGarminAccess && !model.garmin.isConfigured => tr(
                  'Garmin: nach dem Start unter Ich › Training und Fitness › Garmin-Konto anmelden.',
                ),
                DataProvider.appleHealth => tr(
                  '{0}: Der Import wird eingeschaltet; das Gerät fragt gleich nach den Daten.',
                  [healthStoreName],
                ),
                DataProvider.whoop when !model.isWhoopConnected => tr(
                  'WHOOP: nach dem Start unter Ich › Training und Fitness › WHOOP verbinden. Bis dahin '
                  'kommen Schlaf, Ruhepuls und Trainings über {0}.',
                  [healthStoreName],
                ),
                DataProvider.polar => tr('{0}: kommt über {1} – schalte dort die Weitergabe ein.', [
                  provider.label,
                  healthStoreName,
                ]),
                DataProvider.fitbit => tr('Fitbit: derzeit keine Verbindung möglich.'),
                _ => null,
              }
              case final text?)
            ListTile(title: Text(text)),
      ],
    );
  }
}
