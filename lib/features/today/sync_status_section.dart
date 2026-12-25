import 'dart:async';

import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/material.dart';

import '../../app/app_model.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../settings/diagnostics_screens.dart';

/// Abrufstatus oben auf „Heute“: läuft gerade ein Abruf, ist er fehlgeschlagen (je Quelle, mit „Erneut versuchen“)
/// oder fehlten einzelne Garmin-Endpunkte (mit Weg zur Garmin-Diagnose). Ohne all das unsichtbar.
class SyncStatusSection extends StatelessWidget {
  const SyncStatusSection({super.key, required this.model});

  final AppModel model;

  @override
  Widget build(BuildContext context) {
    final error = model.isSyncing ? null : model.lastError;
    final missing = model.lastReport?.errors.length ?? 0;
    if (!model.isSyncing && error == null && missing == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return FormSection(
      children: [
        if (model.isSyncing)
          ListTile(
            leading: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            title: Text(tr('Daten werden abgerufen …')),
          ),
        if (error != null) ...[
          ListTile(
            leading: Icon(Icons.warning_amber, color: colors.caution),
            title: Text(tr('Abruf hat nicht geklappt')),
            subtitle: Text(error, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: Text(tr('Erneut versuchen')),
            textColor: theme.colorScheme.primary,
            iconColor: theme.colorScheme.primary,
            onTap: () => unawaited(model.syncNow()),
          ),
        ],
        if (missing > 0 && !model.isSyncing)
          ListTile(
            title: Text(
              missing == 1 ? tr('1 Garmin-Endpunkt ohne Daten') : tr('{0} Garmin-Endpunkte ohne Daten', [missing]),
            ),
            subtitle: Text(
              tr('Garmin-Diagnose öffnen'),
              style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
            ),
            trailing: const DisclosureChevron(),
            onTap: () => unawaited(
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GarminDiagnosticsScreen())),
            ),
          ),
      ],
    );
  }
}
