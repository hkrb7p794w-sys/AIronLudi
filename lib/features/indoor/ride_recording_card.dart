import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../app/edition.dart';
import '../../services/share/export_folders.dart';
import '../../services/trainer/ride_history.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/liquid.dart';
import '../../ui/platform_names.dart';
import '../../ui/share_origin.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';

/// Wohin eine Fahrt übertragen wird.
enum _Target { garmin, health, intervals, file }

/// Nach der Fahrt (Entscheidung vom 13.12.2026): Die Fahrt steht ab einer Minute von selbst im Verlauf (wieder
/// löschbar); von hier geht sie nach Garmin Connect, in Health, zu intervals.icu oder als FIT-Datei an andere Apps.
class RideRecordingCard extends ConsumerStatefulWidget {
  const RideRecordingCard({super.key, required this.recording, this.history});

  final RideRecording recording;

  /// Woher der Stand des Speicherns kommt; ohne Angabe die Fahrten in AIronQuads.
  final ChangeNotifierProvider<RideHistory>? history;

  @override
  ConsumerState<RideRecordingCard> createState() => _RideRecordingCardState();
}

class _RideRecordingCardState extends ConsumerState<RideRecordingCard> {
  final _results = <_Target, String>{};
  final _busy = <_Target>{};

  Future<void> _run(_Target target, Future<String> Function() action) async {
    if (_busy.contains(target)) return;
    setState(() => _busy.add(target));
    try {
      final message = await action();
      if (mounted) setState(() => _results[target] = message);
    } finally {
      if (mounted) setState(() => _busy.remove(target));
    }
  }

  Future<String> _shareFit() async {
    final recording = widget.recording;
    final folder = await ExportFolders.fresh(ExportFolders.rideExport);
    final file = File(p.join(folder.path, recording.fileName))..writeAsBytesSync(recording.fit());
    await SharePlus.instance.share(
      ShareParams(
        sharePositionOrigin: shareOrigin(),
        files: [XFile(file.path, mimeType: 'application/octet-stream')],
      ),
    );
    return tr('Für {0}andere Apps.', [AppTerms.pick(tr('Strava, TrainingPeaks und '), '')]);
  }

  @override
  Widget build(BuildContext context) {
    final recording = widget.recording;
    final export = ref.watch(rideExportProvider);
    final history = ref.watch(widget.history ?? rideHistoryProvider);
    // Der Stand gehört zur zuletzt beendeten Fahrt.
    final current = identical(history.recording, recording);
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    Widget tile(_Target target, IconData icon, String title, {String? hint, bool enabled = true}) {
      final busy = _busy.contains(target);
      final subtitle = _results[target] ?? hint;
      return ListTile(
        key: ValueKey('quads:export-${target.name}'),
        leading: Icon(icon),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle, style: muted),
        enabled: enabled && !busy,
        trailing: busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null,
        onTap: () => _run(target, switch (target) {
          _Target.garmin => () => export.uploadToGarmin(recording),
          _Target.health => () => export.saveToHealth(recording, storeName: healthStoreName),
          _Target.intervals => () => export.uploadToIntervals(recording),
          _Target.file => _shareFit,
        }),
      );
    }

    final Widget status;
    if (!recording.isWorthSaving) {
      status = ListTile(
        leading: Icon(Icons.info_outline, color: AppColors.muted(context)),
        title: Text(tr('Nicht gespeichert')),
        subtitle: Text(tr('Unter einer Minute – zu kurz für den Verlauf.'), style: muted),
      );
    } else if (history.error case final error? when current) {
      status = ErrorNotice(
        title: tr('Nicht im Verlauf gespeichert'),
        message: userErrorText(error, tr('Das Speichern hat nicht geklappt. Bitte versuche es noch einmal.')),
        onRetry: history.save,
        busy: history.saving,
      );
    } else if (current && history.saved != null) {
      status = StackingTile(
        leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
        title: Text(tr('Im Verlauf gespeichert')),
        subtitle: Text(recording.title, style: muted),
        trailing: TextButton(
          key: const ValueKey('quads:verlauf-loeschen'),
          onPressed: history.remove,
          child: Text(tr('Löschen')),
        ),
      );
    } else if (current && history.removed) {
      status = StackingTile(
        leading: Icon(Icons.history, color: AppColors.muted(context)),
        title: Text(tr('Nicht im Verlauf')),
        trailing: TextButton(
          key: const ValueKey('quads:verlauf-speichern'),
          onPressed: history.saving ? null : history.save,
          child: Text(tr('Speichern')),
        ),
      );
    } else {
      status = ListTile(
        leading: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
        title: Text(tr('Wird gespeichert …')),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: LiquidSpacing.m),
      child: LiquidSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            status,
            if (recording.isWorthSaving) ...[
              if (ref.watch(editionProvider).hasGarminAccess) ...[
                FormSection.rowDivider(leading: true),
                tile(
                  _Target.garmin,
                  Icons.watch_outlined,
                  tr('Nach Garmin Connect'),
                  hint: export.garminConnected ? null : tr('Erst mit dem Garmin-Konto anmelden (Einstellungen).'),
                  enabled: export.garminConnected,
                ),
              ],
              FormSection.rowDivider(leading: true),
              tile(_Target.health, Icons.favorite_border, tr('In {0} eintragen', [healthStoreName])),
              if (export.intervalsConnected) ...[
                FormSection.rowDivider(leading: true),
                tile(_Target.intervals, Icons.insights, tr('Zu intervals.icu hochladen')),
              ],
              FormSection.rowDivider(leading: true),
              tile(_Target.file, Icons.ios_share, tr('FIT-Datei teilen')),
            ],
          ],
        ),
      ),
    );
  }
}
