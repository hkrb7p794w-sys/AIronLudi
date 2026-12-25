import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/db/database.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/platform_names.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';

/// Zeigt, was Garmin tatsächlich liefert: Fehler des letzten Abrufs, befüllte Tageswerte und die Feldnamen jeder
/// Rohantwort. Damit lässt sich die Zuordnung an echte Daten anpassen (Port von `GarminDiagnosticsView`).
class GarminDiagnosticsScreen extends ConsumerStatefulWidget {
  const GarminDiagnosticsScreen({super.key});

  @override
  ConsumerState<GarminDiagnosticsScreen> createState() => _GarminDiagnosticsScreenState();
}

class _GarminDiagnosticsScreenState extends ConsumerState<GarminDiagnosticsScreen> {
  List<RawResponseRow> _responses = const [];
  DailyMetrics? _latest;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final results = await (
      ref.read(rawResponseRepositoryProvider).all(),
      ref.read(metricsRepositoryProvider).all(),
    ).wait;
    if (!mounted) return;
    setState(() {
      _responses = results.$1;
      _latest = results.$2.lastOrNull;
    });
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(appModelProvider).lastReport;
    final latest = _latest;
    final secondary = AppText.caption(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final time = dateFormat('d. MMM, HH:mm');
    return Scaffold(
      appBar: AppBar(title: Text(tr('Garmin-Diagnose'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (report != null)
            FormSection(
              header: tr('Letzter Abruf'),
              children: [
                ListTile(title: Text(report.summary)),
                for (final error in report.errors)
                  ListTile(
                    dense: true,
                    title: Text(error, style: TextStyle(color: AppColors.of(context).caution)),
                  ),
              ],
            ),
          if (latest != null)
            FormSection(
              header: tr('Befüllte Werte ({0})', [latest.day.iso]),
              children: [
                ListTile(title: Text(latest.presentFields.isEmpty ? tr('keine') : latest.presentFields.join(', '))),
              ],
            ),
          FormSection(
            header: tr('Rohantworten'),
            children: [
              if (_responses.isEmpty) ListTile(title: Text(tr('Noch kein Abruf.'), style: secondary)),
              for (final response in _responses)
                ListTile(
                  title: Text(response.endpoint, style: AppText.footnote(context).copyWith(fontFamily: 'monospace')),
                  subtitle: Text(tr('{0} Bytes · {1}', [response.body.length, time.format(response.fetchedAt)])),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => RawResponseScreen(record: response))),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Feldnamen einer Rohantwort, ohne Werte (zum Teilen bei Fehlersuche).
class RawResponseScreen extends StatelessWidget {
  const RawResponseScreen({super.key, required this.record});

  final RawResponseRow record;

  static List<String> keyPaths(List<int> body) {
    try {
      return JsonValue(jsonDecode(utf8.decode(body))).keyPaths(limit: 300);
    } on Object {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final paths = keyPaths(record.body);
    return Scaffold(
      appBar: AppBar(
        title: Text(record.endpoint),
        actions: [
          IconButton(
            tooltip: tr('Feldliste teilen'),
            icon: const Icon(Icons.ios_share),
            onPressed: () =>
                SharePlus.instance.share(ShareParams(sharePositionOrigin: shareOrigin(), text: paths.join('\n'))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Felder (ohne Werte)'),
            children: [
              if (paths.isEmpty) ListTile(title: Text(tr('Leere oder keine JSON-Antwort'))),
              for (final path in paths)
                ListTile(
                  dense: true,
                  title: Text(path, style: AppText.footnote(context).copyWith(fontFamily: 'monospace')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Prüft, ob Apple Health bzw. Health Connect in dieser Installation funktioniert (Port von `DiagnosticsView`).
class HealthDiagnosticsScreen extends ConsumerStatefulWidget {
  const HealthDiagnosticsScreen({super.key});

  @override
  ConsumerState<HealthDiagnosticsScreen> createState() => _HealthDiagnosticsScreenState();
}

class _HealthDiagnosticsScreenState extends ConsumerState<HealthDiagnosticsScreen> {
  HealthAccessDiagnosis _diagnosis = HealthAccessDiagnosis.notDetermined;
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    final diagnosis = await ref.read(healthProbeProvider)();
    if (!mounted) return;
    setState(() {
      _diagnosis = diagnosis;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final diagnosis = _diagnosis;
    final (icon, color) = switch (diagnosis) {
      HealthWorking() => (Icons.check_circle, AppColors.of(context).good),
      _ when diagnosis == HealthAccessDiagnosis.notDetermined => (
        Icons.help_outline,
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      _ => (Icons.warning_amber, AppColors.of(context).caution),
    };
    final version = ref.watch(appVersionProvider).value ?? '?';
    return Scaffold(
      appBar: AppBar(title: Text(healthStoreName)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: healthStoreName,
            footer: tr(
              'Fragt Lesezugriff auf Trainings, Schlaf und Herzfrequenz sowie Schreibzugriff für Trainings an.',
            ),
            children: [
              ListTile(
                title: Text(tr('Status')),
                subtitle: Row(
                  spacing: 6,
                  children: [
                    Icon(icon, color: color, size: 18),
                    Expanded(
                      child: Text(diagnosis.title, style: TextStyle(color: color)),
                    ),
                  ],
                ),
              ),
              ListTile(
                dense: true,
                title: Text(diagnosis.detail, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ),
              ListTile(
                enabled: !_checking,
                title: _checking
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : Text(tr('{0} prüfen', [healthStoreName])),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: _check,
              ),
            ],
          ),
          FormSection(
            header: tr('App'),
            children: [LabeledRow(label: tr('Version'), value: version)],
          ),
        ],
      ),
    );
  }
}
