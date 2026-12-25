import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/providers.dart';
import '../../services/whoop/whoop_service.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/tokens.dart';

/// WHOOP verbinden, Stand und Trennen (Ich › Training und Fitness).
class WhoopSection extends ConsumerStatefulWidget {
  const WhoopSection({super.key, this.openUrl});

  /// Für Tests; sonst der Browser.
  final Future<bool> Function(Uri url)? openUrl;

  @override
  ConsumerState<WhoopSection> createState() => _WhoopSectionState();
}

class _WhoopSectionState extends ConsumerState<WhoopSection> {
  String? _message;
  bool _busy = false;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final url = await ref.read(whoopServiceProvider).beginConnect();
      final open = widget.openUrl ?? (url) => launchUrl(url, mode: LaunchMode.externalApplication);
      if (!await open(url)) _message = tr('Browser ließ sich nicht öffnen.');
    } on WhoopError catch (error) {
      _message = error.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('WHOOP trennen?')),
        content: Text(
          tr('Der Zugriff wird bei WHOOP widerrufen. Schon übernommene Werte und Trainings bleiben erhalten.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Trennen'))),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(whoopServiceProvider).disconnect();
    if (mounted) setState(() => _message = tr('WHOOP getrennt.'));
  }

  @override
  Widget build(BuildContext context) {
    final whoop = ref.watch(whoopServiceProvider);
    final syncing = ref.watch(appModelProvider.select((model) => model.isSyncing)) || whoop.isSyncing;
    final secondary = AppText.footnote(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final time = dateFormat('d. MMM, HH:mm');
    final profile = whoop.profile;
    final body = whoop.body;
    final last = whoop.lastSync;
    return FormSection(
      header: 'WHOOP',
      footer: tr(
        'Erholung (Recovery), HRV, Ruhepuls, Schlaf mit Phasen, Kalorien, Schritte und Trainings über die offizielle WHOOP-API. '
        'Welche Quelle bei Schlaf, HRV usw. zählt, steht unter Ich › Health und Erholung › Datenquellen und Vorrang. '
        'Die WHOOP-Anbindung richtet ein, wer den Worker betreibt; du meldest dich nur mit deinem WHOOP-Konto an.',
      ),
      children: [
        if (whoop.isConnected) ...[
          ListTile(
            leading: Icon(Icons.check_circle, color: AppColors.of(context).good),
            title: Text(
              profile == null || profile.firstName.isEmpty
                  ? tr('Verbunden')
                  : tr('Verbunden als {0}', [profile.firstName]),
            ),
            subtitle: Text(
              last == null
                  ? tr('Noch kein Abruf')
                  : tr('Zuletzt {0}{1}', [
                      time.format(last.toLocal()),
                      whoop.lastResult == null ? '' : ' · ${whoop.lastResult}',
                    ]),
            ),
          ),
          if (body != null)
            LabeledRow(
              label: tr('Körperwerte laut WHOOP'),
              value: tr(
                '{0} cm · {1} kg · '
                'HFmax {2}',
                [
                  GermanFormat.number(body.heightMeters * 100),
                  GermanFormat.decimal(body.weightKilograms),
                  body.maxHeartRate.round(),
                ],
              ),
            ),
          ListTile(
            enabled: !syncing,
            leading: syncing
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
            title: Text(syncing ? tr('Wird abgerufen …') : tr('Jetzt abrufen')),
            onTap: () => unawaited(ref.read(appModelProvider).syncNow()),
          ),
          ListTile(
            leading: Icon(Icons.link_off, color: AppColors.of(context).alert),
            title: Text(tr('Trennen'), style: TextStyle(color: AppColors.of(context).alert)),
            onTap: _disconnect,
          ),
        ] else
          ListTile(
            enabled: !_busy,
            leading: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.link),
            title: Text(tr('Mit WHOOP verbinden')),
            subtitle: Text(tr('Anmeldung im Browser; danach geht es zurück in die App.'), style: secondary),
            textColor: Theme.of(context).colorScheme.primary,
            onTap: _connect,
          ),
        if (_message case final message?) ListTile(dense: true, title: Text(message, style: secondary)),
      ],
    );
  }
}
