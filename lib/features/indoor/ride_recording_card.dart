import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../services/share/export_folders.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/platform_names.dart';
import '../../ui/state_views.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';

/// Wohin eine Fahrt übertragen wird.
enum _Target { garmin, health, intervals, file }

/// Nach der Fahrt (Entscheidung vom 13.12.2026): Die Fahrt steht ab einer Minute von selbst im Verlauf (wieder
/// löschbar); von hier geht sie nach Garmin Connect, in Health, zu intervals.icu oder als FIT-Datei an andere Apps.
class RideRecordingCard extends ConsumerStatefulWidget {
  const RideRecordingCard({super.key, required this.recording});

  final RideRecording recording;

  @override
  ConsumerState<RideRecordingCard> createState() => _RideRecordingCardState();
}

class _RideRecordingCardState extends ConsumerState<RideRecordingCard> {
  GarminActivity? _saved;
  bool _saving = false;
  bool _removed = false;
  Object? _error;
  final _results = <_Target, String>{};
  final _busy = <_Target>{};

  @override
  void initState() {
    super.initState();
    if (widget.recording.isWorthSaving) unawaited(_save());
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref.read(rideExportProvider).saveToHistory(widget.recording);
      if (mounted) {
        setState(() {
          _saved = saved;
          _removed = false;
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove() async {
    final saved = _saved;
    if (saved == null) return;
    await ref.read(rideExportProvider).remove(saved);
    if (mounted) {
      setState(() {
        _saved = null;
        _removed = true;
      });
    }
  }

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
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/octet-stream')]));
    return 'Für Strava, TrainingPeaks und andere Apps.';
  }

  @override
  Widget build(BuildContext context) {
    final recording = widget.recording;
    final export = ref.watch(rideExportProvider);
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    Widget tile(_Target target, IconData icon, String title, {String? hint, bool enabled = true}) {
      final busy = _busy.contains(target);
      final subtitle = _results[target] ?? hint;
      return ListTile(
        key: ValueKey('squads:export-${target.name}'),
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
        title: const Text('Nicht gespeichert'),
        subtitle: Text('Unter einer Minute – zu kurz für den Verlauf.', style: muted),
      );
    } else if (_error case final error?) {
      status = ErrorNotice(title: 'Nicht im Verlauf gespeichert', message: '$error', onRetry: _save, busy: _saving);
    } else if (_saved != null) {
      status = ListTile(
        leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
        title: const Text('Im Verlauf gespeichert'),
        subtitle: Text(recording.title, style: muted),
        trailing: TextButton(
          key: const ValueKey('squads:verlauf-loeschen'),
          onPressed: _remove,
          child: const Text('Löschen'),
        ),
      );
    } else if (_removed) {
      status = ListTile(
        leading: Icon(Icons.history, color: AppColors.muted(context)),
        title: const Text('Nicht im Verlauf'),
        trailing: TextButton(
          key: const ValueKey('squads:verlauf-speichern'),
          onPressed: _saving ? null : _save,
          child: const Text('Speichern'),
        ),
      );
    } else {
      status = const ListTile(
        leading: SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)),
        title: Text('Wird gespeichert …'),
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
              FormSection.rowDivider(leading: true),
              tile(
                _Target.garmin,
                Icons.watch_outlined,
                'Nach Garmin Connect',
                hint: export.garminConnected ? null : 'Erst mit dem Garmin-Konto anmelden (Einstellungen).',
                enabled: export.garminConnected,
              ),
              FormSection.rowDivider(leading: true),
              tile(_Target.health, Icons.favorite_border, 'In $healthStoreName eintragen'),
              if (export.intervalsConnected) ...[
                FormSection.rowDivider(leading: true),
                tile(_Target.intervals, Icons.insights, 'Zu intervals.icu hochladen'),
              ],
              FormSection.rowDivider(leading: true),
              tile(_Target.file, Icons.ios_share, 'FIT-Datei teilen'),
            ],
          ],
        ),
      ),
    );
  }
}
