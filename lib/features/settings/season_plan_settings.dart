import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Ich › Training und Fitness › Saisonplan: Zeitrahmen fürs Schwimmen, automatische Übertragung an Uhr und Zwift (über
/// intervals.icu) und die übernommenen Anpassungen der KI.
class SeasonPlanSettingsScreen extends ConsumerStatefulWidget {
  const SeasonPlanSettingsScreen({super.key});

  @override
  ConsumerState<SeasonPlanSettingsScreen> createState() => _SeasonPlanSettingsScreenState();
}

class _SeasonPlanSettingsScreenState extends ConsumerState<SeasonPlanSettingsScreen> {
  final _key = TextEditingController();
  // In initState anlegen, nicht lazy: sonst legt erst dispose den Controller an (ref nach dem Abbau).
  late final TextEditingController _athlete;
  String? _status;
  bool _statusOk = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _athlete = TextEditingController(text: ref.read(coachSettingsProvider).seasonPlan.intervalsAthlete);
  }

  @override
  void dispose() {
    _key.dispose();
    _athlete.dispose();
    super.dispose();
  }

  void _update(void Function(SeasonPlanSettings settings) change) {
    final settings = ref.read(coachSettingsProvider);
    final updated = settings.seasonPlan.copy();
    change(updated);
    settings.seasonPlan = updated;
    _changed = true;
  }

  Future<void> _transfer() async {
    final model = ref.read(appModelProvider)..seasonSchedule = ref.read(seasonScheduleProvider);
    final message = await model.transferSeasonPlan();
    if (!mounted) return;
    setState(() {
      _status = message ?? tr('Nichts zu übertragen: Garmin-Konto oder intervals.icu fehlt, oder alles ist aus.');
      _statusOk = message != null && !message.contains('nicht geklappt') && !message.contains('fehlgeschlagen');
    });
  }

  Future<void> _saveKey() async {
    final transfer = ref.read(seasonTransferProvider);
    await transfer.setIntervalsKey(_key.text);
    _key.clear();
    final message = await transfer.checkIntervals();
    if (!mounted) return;
    setState(() {
      _status = message;
      _statusOk = message.startsWith('Verbunden');
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final transfer = ref.watch(seasonTransferProvider);
    final plan = settings.seasonPlan;
    final colors = AppColors.of(context);
    final secondary = Theme.of(context).colorScheme.onSurfaceVariant;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        // Geänderte Schalter gleich anwenden (ausgeschaltet: kommende Workouts entfernen).
        if (didPop && _changed) unawaited(ref.read(appModelProvider).transferSeasonPlan());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tr('Saisonplan'))),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            FormSection(
              header: tr('Schwimmen'),
              footer: tr(
                'Rahmen je Phase: {0}; '
                'Entlastungswochen 80 %. Die Dauer schätzt die App aus deiner CSS. Gekürzt wird zuerst der '
                'Hauptteil, die Technikserie bleibt am längsten; Tests bleiben, wie sie sind.',
                [
                  SwimBudget.phaseMinutes.entries
                      .map((entry) => tr('{0} {1} min', [entry.key, entry.value]))
                      .join(', '),
                ],
              ),
              children: [
                SwitchListTile.adaptive(
                  title: Text(tr('Zeitrahmen je Phase')),
                  subtitle: Text(tr('Lange Einheiten auf die Phase kürzen')),
                  value: plan.limitSwim,
                  onChanged: (on) => _update((settings) => settings.limitSwim = on),
                ),
              ],
            ),
            FormSection(
              header: tr('Automatisch übertragen'),
              footer: transfer.garminConnected
                  ? tr(
                      'Uhr: diese und die nächsten {0} Kalenderwochen, jede Einheit an ihrem Tag im '
                      'Garmin-Kalender. Was du nicht schaffst, rückt weiter und bleibt bis Sonntag abrufbar. '
                      'Zwift: die nächsten {1} Tage. KI-Anpassungen und Zeitrahmen sind '
                      'enthalten, Erledigtes bleibt stehen.',
                      [SeasonTransfer.garminWeeks - 1, SeasonTransfer.days],
                    )
                  : tr(
                      'Für die Uhr ist die Anmeldung mit dem Garmin-Konto nötig (Ich › Training und Fitness › Garmin-Konto).',
                    ),
              children: [
                SwitchListTile.adaptive(
                  title: Text(tr('Schwimmen an die Uhr')),
                  subtitle: Text(tr('Über den Garmin-Kalender')),
                  value: plan.syncSwim,
                  onChanged: (on) => _update((settings) => settings.syncSwim = on),
                ),
                SwitchListTile.adaptive(
                  title: Text(tr('Qualitätsläufe an die Uhr')),
                  subtitle: Text(tr('Intervalle mit Pace; 🏁-Einheiten erst nach deiner Entscheidung')),
                  value: plan.syncRuns,
                  onChanged: (on) => _update((settings) => settings.syncRuns = on),
                ),
                SwitchListTile.adaptive(
                  title: Text(tr('Rad an Zwift')),
                  subtitle: Text(tr('Über intervals.icu')),
                  value: plan.syncZwift,
                  onChanged: (on) => _update((settings) => settings.syncZwift = on),
                ),
              ],
            ),
            FormSection(
              header: tr('intervals.icu (für Zwift)'),
              footer: tr(
                'API-Key und Athleten-ID stehen bei intervals.icu unter Settings › Developer Settings. Dort unter '
                'Connections Zwift verbinden und das Senden geplanter Workouts einschalten – Zwift zeigt sie dann '
                'bei den Workouts. Die Watt rechnen mit deiner FTP (Ich › Training und Fitness › Disziplinen); in Zwift '
                'dieselbe FTP eintragen. Ramp-Tests startest du in Zwift selbst.',
              ),
              children: [
                if (transfer.hasIntervalsKey)
                  ListTile(
                    leading: Icon(Icons.key, color: colors.good, semanticLabel: tr('Key hinterlegt')),
                    title: Text(tr('API-Key hinterlegt')),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: TextField(
                    controller: _key,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    keyboardType: TextInputType.visiblePassword,
                    decoration: InputDecoration(
                      labelText: transfer.hasIntervalsKey
                          ? tr('Neuen API-Key einfügen')
                          : tr('API-Key von intervals.icu'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: TextField(
                    controller: _athlete,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: tr('Athleten-ID (0 = eigenes Konto)')),
                    onChanged: (text) => _update((settings) => settings.intervalsAthlete = text.trim()),
                  ),
                ),
                ListTile(
                  title: Text(tr('Speichern und prüfen')),
                  enabled: _key.text.trim().isNotEmpty,
                  onTap: () => unawaited(_saveKey()),
                ),
                if (transfer.hasIntervalsKey) ...[
                  ListTile(
                    title: Text(tr('Verbindung prüfen')),
                    onTap: () async {
                      final message = await transfer.checkIntervals();
                      if (mounted) {
                        setState(() {
                          _status = message;
                          _statusOk = message.startsWith('Verbunden');
                        });
                      }
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_outline, color: colors.alert, semanticLabel: tr('Löschen')),
                    title: Text(tr('API-Key löschen')),
                    onTap: () => unawaited(transfer.setIntervalsKey(null)),
                  ),
                ],
              ],
            ),
            FormSection(
              children: [
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: Text(transfer.isRunning ? tr('Wird übertragen …') : tr('Jetzt übertragen')),
                  enabled: !transfer.isRunning,
                  onTap: () => unawaited(_transfer()),
                ),
                if (_status ?? transfer.lastResult case final status?)
                  ListTile(
                    leading: Icon(
                      _status == null || _statusOk ? Icons.check_circle : Icons.info_outline,
                      color: _status == null || _statusOk ? colors.good : colors.caution,
                      semanticLabel: _status == null || _statusOk ? tr('Erfolg') : tr('Hinweis'),
                    ),
                    title: Text(status, style: AppText.footnote(context)),
                  ),
              ],
            ),
            FormSection(
              header: tr('Anpassungen der KI'),
              footer: plan.changes.isEmpty
                  ? tr(
                      'Noch keine. Die KI schlägt sie vor, wenn du ihr unter Ich › KI und Automatisierung › Daten für KI '
                      'exportieren den Plan mitgibst; du übernimmst sie in der Vorschau.',
                    )
                  : tr('Zurücksetzen stellt die Einheit aus dem ursprünglichen Plan wieder her.'),
              children: [
                for (final change in plan.changes)
                  ListTile(
                    title: Text(
                      '${CalendarDay.tryParse(change.week) == null ? change.week : GermanFormat.date(CalendarDay.tryParse(change.week)!)}'
                      ' · ${change.kind.label}',
                    ),
                    subtitle: Text(
                      [
                        change.title.isEmpty ? change.text : change.title,
                        if (change.reason.isNotEmpty) change.reason,
                      ].join(' – '),
                      style: AppText.footnote(context).copyWith(color: secondary),
                    ),
                    trailing: TextButton(
                      onPressed: () =>
                          _update((settings) => settings.changes.removeWhere((item) => item.id == change.id)),
                      child: Text(tr('Zurücksetzen')),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
