import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/error_text.dart';
import '../../ui/tokens.dart';
import 'background_refresh_screen.dart';

/// „vor 3 Stunden“ wie `.relative(presentation: .named)`.
String relativeTime(DateTime date, {DateTime? now}) {
  final difference = (now ?? DateTime.now()).difference(date);
  if (difference.inMinutes < 1) return tr('gerade eben');
  if (difference.inHours < 1) return tr('vor {0} Minuten', [difference.inMinutes]);
  if (difference.inDays < 1) {
    return difference.inHours == 1 ? tr('vor 1 Stunde') : tr('vor {0} Stunden', [difference.inHours]);
  }
  if (difference.inDays == 1) return tr('gestern');
  return tr('vor {0} Tagen', [difference.inDays]);
}

/// Datenquellen: verbundene Anbieter mit Synchronisierungsstatus, primäres Gerät, bevorzugte Quelle je Datenart und
/// woher die Werte von heute stammen. Anbieter ohne eingebaute Anbindung werden ehrlich als solche gezeigt.
class DataSourcesScreen extends ConsumerStatefulWidget {
  const DataSourcesScreen({super.key});

  @override
  ConsumerState<DataSourcesScreen> createState() => _DataSourcesScreenState();
}

class _DataSourcesScreenState extends ConsumerState<DataSourcesScreen> {
  bool _syncing = false;
  String? _failure;
  Map<DataKind, DataProvider> _today = const {};

  @override
  void initState() {
    super.initState();
    unawaited(_loadToday());
  }

  Future<void> _loadToday() async {
    final today = await ref.read(appModelProvider).sources.sources(CalendarDay.today());
    if (mounted) setState(() => _today = today);
  }

  Future<void> _changePreferences(SourcePreferences preferences) async {
    final model = ref.read(appModelProvider);
    model.settings.sources = preferences;
    await model.applySourcePreferences();
    if (mounted) await _loadToday();
  }

  Future<void> _syncAll() async {
    final model = ref.read(appModelProvider);
    setState(() {
      _syncing = true;
      _failure = null;
    });
    try {
      await model.syncNow();
      if (mounted) await _loadToday();
    } on Object catch (error) {
      if (mounted) {
        setState(() => _failure = userErrorText(error, tr('Beim Abrufen ist etwas schiefgegangen.')));
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(appModelProvider);
    final settings = ref.watch(coachSettingsProvider);
    final connected = model.connectedSources;
    final states = model.sources.syncStates;
    final choosable = DataKind.values
        .where((kind) => connected.where((provider) => provider.capabilities.contains(kind)).length > 1)
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Datenquellen'))),
      body: ListView(
        children: [
          FormSection(
            header: tr('Anbieter'),
            footer: tr(
              'Automatisch beim Öffnen der App und im Hintergrund (siehe unten). Nach Fehlern wartet der automatische '
              'Abruf länger; „Jetzt alle abrufen“ geht immer und holt verpasste Tage nach.',
            ),
            children: [
              for (final provider in ref.watch(editionProvider).dataProviders)
                _ProviderRow(provider: provider, connected: connected.contains(provider), state: states[provider]),
              ListTile(
                leading: const Icon(Icons.sync),
                title: Text(_syncing ? tr('Wird abgerufen …') : tr('Jetzt alle abrufen')),
                enabled: !_syncing && connected.isNotEmpty,
                onTap: () => unawaited(_syncAll()),
              ),
              if (_failure case final notice?)
                Semantics(
                  liveRegion: true,
                  child: ListTile(
                    leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
                    title: Text(tr('Abruf abgebrochen')),
                    subtitle: Text(
                      tr('{0}\nTippe auf „Jetzt alle abrufen“, um es erneut zu versuchen.', [notice]),
                      style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                    ),
                  ),
                ),
            ],
          ),
          const BackgroundRefreshSection(),
          if (connected.length > 1) ...[
            FormSection(
              footer: AppTerms.pick(
                tr(
                  'Das primäre Gerät gewinnt nur bei seinen Stärken (Garmin: Training, Belastung, {0}; WHOOP: '
                  'Schlaf, HRV, Erholung). Für alles andere gilt die bewährte Reihenfolge – oder deine Wahl unten. '
                  'Trainings aller Geräte bleiben erhalten: Zeichnen Garmin und WHOOP dieselbe Einheit auf, stehen '
                  'beide im Verlauf und im Export.',
                  [AppTerms.bodyBattery],
                ),
                tr(
                  'Das primäre Gerät gewinnt nur bei seinen Stärken (WHOOP: Schlaf, HRV, Erholung). Für alles andere gilt die '
                  'bewährte Reihenfolge – oder deine Wahl unten. Trainings aller Geräte bleiben erhalten: Zeichnen zwei '
                  'Geräte dieselbe Einheit auf, stehen beide im Verlauf und im Export.',
                ),
              ),
              children: [
                StackingTile(
                  title: Text(tr('Primäres Gerät')),
                  trailing: DropdownButton<DataProvider?>(
                    value: settings.sources.primary,
                    underline: const SizedBox.shrink(),
                    items: [
                      DropdownMenuItem(child: Text(tr('Keins'))),
                      for (final provider in DataProvider.values.where(connected.contains))
                        DropdownMenuItem(value: provider, child: Text(provider.label)),
                    ],
                    onChanged: (provider) => _changePreferences(
                      SourcePreferences(primary: provider, overrides: {...settings.sources.overrides}),
                    ),
                  ),
                ),
              ],
            ),
            FormSection(
              header: tr('Bevorzugte Quelle je Datenart'),
              footer: tr(
                'Je Datenart zählt genau eine Quelle – keine doppelten Kalorien oder Belastungen und keine gemischten '
                'Werte. Bei Aktivitäten zählt die bevorzugte Quelle in Summen und Belastung, die Aufzeichnung des '
                'anderen Geräts bleibt als Zweitaufzeichnung sichtbar. Fehlen bei der bevorzugten Quelle Werte für '
                'einen Tag, springt die nächste ein.',
              ),
              children: [
                for (final kind in choosable)
                  StackingTile(
                    title: Text(kind.label),
                    trailing: DropdownButton<DataProvider?>(
                      value: settings.sources.overrides[kind],
                      underline: const SizedBox.shrink(),
                      items: [
                        DropdownMenuItem(
                          child: Text(
                            tr('Automatisch ({0})', [
                              SourcePreferences(primary: settings.sources.primary)
                                      .preferred(kind, connected: connected)
                                      ?.label ??
                                  '–',
                            ]),
                          ),
                        ),
                        for (final provider in DataProvider.values.where(
                          (provider) => connected.contains(provider) && provider.capabilities.contains(kind),
                        ))
                          DropdownMenuItem(value: provider, child: Text(provider.label)),
                      ],
                      onChanged: (provider) {
                        final overrides = {...settings.sources.overrides};
                        if (provider == null) {
                          overrides.remove(kind);
                        } else {
                          overrides[kind] = provider;
                        }
                        _changePreferences(SourcePreferences(primary: settings.sources.primary, overrides: overrides));
                      },
                    ),
                  ),
              ],
            ),
          ],
          if (_today.isNotEmpty)
            FormSection(
              header: tr('Herkunft der Werte von heute'),
              children: [
                for (final kind in MetricsMerge.dailyKinds.where(_today.containsKey))
                  LabeledRow(label: kind.label, value: _today[kind]?.label ?? '–'),
              ],
            ),
          if (ref.watch(editionProvider).dataProviders.length > 1)
            FormSection(
              children: [
                ListTile(
                  title: Text(tr('Welche Anbieter gehen?')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => const IntegrationMatrixScreen())),
                ),
              ],
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({required this.provider, required this.connected, required this.state});

  final DataProvider provider;
  final bool connected;
  final ProviderSyncState? state;

  @override
  Widget build(BuildContext context) {
    final lastFailure = state?.lastError;
    final status = connected
        ? (lastFailure == null ? tr('verbunden') : tr('Fehler'))
        : switch (provider.availability) {
            ProviderAvailability.available => tr('nicht verbunden'),
            ProviderAvailability.planned => tr('noch nicht eingebaut'),
            ProviderAvailability.unavailable => tr('nicht verfügbar'),
          };
    final color = connected
        ? (lastFailure == null ? AppColors.of(context).good : AppColors.of(context).caution)
        : Theme.of(context).colorScheme.onSurfaceVariant;
    final small = Theme.of(context).textTheme.bodySmall;
    return StackingTile(
      title: Text(provider.label, style: const TextStyle(fontWeight: FontWeight.w600)),
      trailing: Text(status, style: small?.copyWith(color: color)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (connected && state != null) ...[
            if (lastFailure != null)
              Text(
                tr('Letzter Fehler: {0}', [lastFailure]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: small?.copyWith(color: AppColors.of(context).caution),
              ),
            if (state!.lastSuccess case final success?) Text(tr('Zuletzt erfolgreich {0}', [relativeTime(success)])),
          ] else if (!connected)
            Text(provider.availabilityNote),
        ],
      ),
    );
  }
}

/// Integrationsmatrix: was die Anbieter offiziell anbieten und was davon in der App ist.
class IntegrationMatrixScreen extends StatelessWidget {
  const IntegrationMatrixScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Anbieter'))),
    body: ListView(
      children: [
        for (final provider in DataProvider.values)
          FormSection(
            header: provider.label,
            children: [
              ListTile(title: Text(provider.availabilityNote)),
              LabeledRow(
                label: tr('Datenarten'),
                value: DataKind.values.where(provider.capabilities.contains).map((kind) => kind.label).join(', '),
              ),
            ],
          ),
        FormSection(footer: tr('Ausführlich mit Quellen: docs/integrationen.md im Repository.'), children: []),
      ],
    ),
  );
}
