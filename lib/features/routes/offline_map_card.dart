// Karte einer Route offline speichern (wie „offline verfügbar machen“ in Outdoor-Apps): Korridor entlang der Linie.
import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/routing/routing_providers.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Größe in MB für die Anzeige („etwa 12 MB“, unter 1 MB „unter 1 MB“).
String offlineSizeText(int bytes) {
  final megabytes = bytes / 1e6;
  if (megabytes < 1) return 'unter 1 MB';
  return '${megabytes.round()} MB';
}

String _date(DateTime date) {
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.day)}.${two(local.month)}.${local.year}';
}

class OfflineMapCard extends ConsumerWidget {
  const OfflineMapCard({super.key, required this.route});

  final PlannedRoute route;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(offlineMapStoreProvider);
    final worker = ref.watch(workerTilesProvider);
    final entry = store.entry(route.id);
    final download = store.download(route.id);
    final error = store.error(route.id);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));

    void save() {
      final tiles = worker.value;
      if (tiles != null) unawaited(store.save(route, tiles, dark: dark));
    }

    final Widget body;
    if (download != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Semantics(
            label: 'Karte wird gespeichert, ${(download.fraction * 100).round()} Prozent',
            child: LinearProgressIndicator(value: download.fraction),
          ),
          Text('${download.done} von ${download.total} Kartenkacheln …', style: LiquidText.label(context)),
          TextButton(onPressed: () => store.cancel(route.id), child: const Text('Abbrechen')),
        ],
      );
    } else if (entry != null) {
      final sharp = (entry.topZoom ?? 0) >= OfflineTiles.maxZoom;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(
                entry.complete ? Icons.download_done : Icons.cloud_off_outlined,
                color: entry.complete ? AppColors.of(context).good : AppColors.of(context).caution,
              ),
              Expanded(
                child: Text(
                  entry.complete ? 'Offline verfügbar' : 'Teilweise offline verfügbar',
                  style: LiquidText.label(context),
                ),
              ),
              Text(offlineSizeText(entry.bytes), style: muted),
            ],
          ),
          Text(
            'Gespeichert am ${_date(entry.savedAt)}, bleibt bis ${_date(store.expiresAt(entry))}.'
            '${sharp ? '' : ' Lange Route: in den feinsten Stufen nicht gespeichert.'}',
            style: muted,
          ),
          if (error != null) Text(error, style: muted),
          Wrap(
            spacing: 8,
            children: [
              if (worker.value != null)
                TextButton.icon(
                  onPressed: save,
                  icon: const Icon(Icons.refresh),
                  label: Text(entry.complete ? 'Aktualisieren' : 'Erneut versuchen'),
                ),
              TextButton.icon(
                onPressed: () => unawaited(store.remove(route.id)),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Entfernen'),
              ),
            ],
          ),
        ],
      );
    } else {
      body = switch (worker) {
        AsyncData(value: _?) => _SaveOffer(route: route, onSave: save, error: error),
        AsyncData() || AsyncError() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(
              'Offline-Karten gibt es nur über den AIronLudi-Server mit eigenen Kartenkacheln. Er ist gerade nicht '
              'erreichbar oder nicht eingerichtet; die Karte bleibt online.',
              style: LiquidText.label(context),
            ),
            TextButton.icon(
              onPressed: () => ref.invalidate(workerTilesProvider),
              icon: const Icon(Icons.refresh),
              label: const Text('Erneut versuchen'),
            ),
          ],
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            const LinearProgressIndicator(),
            Text('Kartendienst wird geprüft …', style: muted),
          ],
        ),
      };
    }
    return LiquidCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: LiquidSpacing.s,
        children: [
          Text('OFFLINE-KARTE', style: LiquidText.sectionHeader(context)),
          body,
        ],
      ),
    );
  }
}

/// Noch nicht gespeichert: Größe schätzen und anbieten.
class _SaveOffer extends StatelessWidget {
  const _SaveOffer({required this.route, required this.onSave, this.error});

  final PlannedRoute route;
  final VoidCallback onSave;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final tiles = OfflineTiles.forRoute(route.points);
    final muted = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          'Karte entlang der Route aufs Gerät laden, damit „Route folgen“ auch ohne Netz eine Karte zeigt.',
          style: LiquidText.label(context),
        ),
        Text(
          '${tiles.length} Kacheln, etwa ${offlineSizeText(tiles.length * OfflineTiles.averageTileBytes)}',
          style: muted,
        ),
        if (error != null) Text(error!, style: muted),
        FilledButton.icon(
          style: tonalButtonStyle(context),
          onPressed: onSave,
          icon: const Icon(Icons.download_outlined),
          label: Text(error == null ? 'Offline speichern' : 'Erneut versuchen'),
        ),
      ],
    );
  }
}
