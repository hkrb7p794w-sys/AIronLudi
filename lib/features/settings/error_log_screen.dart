import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';

/// Fehlerprotokoll unter Ich › Technik › Diagnose: was in der App schiefging, zum Kopieren oder Teilen bei einer
/// Fehlermeldung. Enthält keine Zugangsdaten (geschwärzt) und geht nirgends automatisch hin.
class ErrorLogScreen extends ConsumerWidget {
  const ErrorLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.watch(errorLogProvider);
    final entries = log.entries.reversed.toList();
    final time = DateFormat('d. MMM, HH:mm:ss', 'de_DE');
    final secondary = AppText.footnote(context).copyWith(color: AppColors.muted(context));
    String text() => log.text(platform: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
    return Scaffold(
      appBar: AppBar(title: const Text('Fehlerprotokoll')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer:
                'Fehler, die in der App aufgetreten sind – zum Weitergeben bei einer Fehlermeldung. Zugangsdaten, '
                'Adressen und E-Mail-Adressen sind geschwärzt; nichts davon verlässt das Gerät, solange du es nicht '
                'selbst teilst.',
            children: [
              if (entries.isEmpty)
                ListTile(
                  leading: Icon(Icons.check_circle_outline, color: AppColors.of(context).good),
                  title: const Text('Keine Fehler aufgezeichnet'),
                )
              else ...[
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: const Text('Protokoll teilen'),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: () => unawaited(
                    SharePlus.instance.share(ShareParams(sharePositionOrigin: shareOrigin(), text: text())),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: const Text('Kopieren'),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: text()));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Protokoll kopiert.')));
                    }
                  },
                ),
                ListTile(
                  leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                  title: const Text('Protokoll leeren'),
                  textColor: AppColors.of(context).alert,
                  onTap: () => unawaited(log.clear()),
                ),
              ],
            ],
          ),
          if (entries.isNotEmpty)
            FormSection(
              header: entries.length == 1 ? '1 Eintrag' : '${entries.length} Einträge',
              children: [
                for (final entry in entries)
                  ExpansionTile(
                    title: Text('${entry.type}: ${entry.message}', maxLines: 3, overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                      [time.format(entry.time), ?entry.context, if (entry.count > 1) '${entry.count}×'].join(' · '),
                      style: secondary,
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        [entry.message, ...entry.stack].join('\n'),
                        style: AppText.caption(context).copyWith(fontFamily: 'monospace'),
                      ),
                    ],
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Zahl der Einträge für die Zeile unter „Diagnose“.
String errorLogSummary(List<ErrorLogEntry> entries) => switch (entries.length) {
  0 => 'keine Fehler',
  1 => '1 Eintrag',
  final count => '$count Einträge',
};
