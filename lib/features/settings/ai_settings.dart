import 'dart:async';
import 'dart:convert';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/error_text.dart';
import '../../ui/tokens.dart';
import 'claude_key_screen.dart';

/// KI-Stufe und bevorzugter Anbieter (bzw. eigener Claude-Key); darunter Anbieter im Worker und das Nutzungsprotokoll.
class AISettingsSection extends ConsumerWidget {
  const AISettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final ai = settings.ai;
    final hasClaudeKey = ref.watch(aiClientProvider).hasClaudeKey;
    final claudeActive = settings.claude.enabled && hasClaudeKey;
    return FormSection(
      header: tr('KI'),
      footer: tr(
        'Empfehlungen, Ampel und Ziele kommen immer aus den Regeln der App; die KI formuliert und fasst nur '
        'zusammen. Fällt sie aus oder ist sie aus, bleibt alles nutzbar – auch Importe und der Export.',
      ),
      children: [
        // Wert rechts, Erklärung in voller Breite darunter (vorher drückte die Auswahlliste den Text zusammen).
        MenuPickerTile<AIMode>(
          title: tr('KI nutzen'),
          value: ai.mode,
          values: AIMode.values,
          label: (mode) => mode.label,
          detail: ai.mode.detail,
          onChanged: (mode) => settings.ai = ai.copyWith(mode: mode),
        ),
        if (ai.mode != AIMode.off) ...[
          if (!claudeActive && ref.watch(editionProvider).showsServerSettings)
            MenuPickerTile<AIProviderChoice>(
              title: tr('Anbieter'),
              value: ai.provider,
              values: AIProviderChoice.values,
              label: (provider) => provider.label,
              detail: ai.provider.detail,
              onChanged: (provider) => settings.ai = ai.copyWith(provider: provider),
            ),
          SwitchListTile.adaptive(
            title: Text(tr('Wochenanalyse')),
            subtitle: Text(
              _weeklySubtitle(settings.weeklyAnalysis, ai.mode, notifies: settings.reminders.weeklyAnalysis),
            ),
            value: settings.weeklyAnalysis.enabled && ai.mode == AIMode.full,
            onChanged: ai.mode == AIMode.full
                ? (on) => settings.weeklyAnalysis = settings.weeklyAnalysis.copyWith(enabled: on)
                : null,
          ),
          if (ref.watch(editionProvider).allowsOwnAIKey)
            ListTile(
              title: Text(tr('Eigener Claude-Key')),
              subtitle: Text(
                claudeActive
                    ? tr(
                        'Aktiv: {0} für Einfaches, '
                        '{1} für Analysen',
                        [settings.claude.simpleModel.label, settings.claude.complexModel.label],
                      )
                    : hasClaudeKey
                    ? tr('Hinterlegt, ausgeschaltet')
                    : tr('Optional: Claude über dein eigenes Anthropic-Konto'),
              ),
              trailing: const DisclosureChevron(),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ClaudeKeyScreen())),
            ),
        ],
        if (ref.watch(editionProvider).showsServerSettings)
          ListTile(
            title: Text(tr('KI-Anbieter und Nutzung')),
            trailing: const DisclosureChevron(),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AIUsageScreen())),
          ),
      ],
    );
  }
}

/// Erklärung unter dem Schalter „Wochenanalyse“: was passiert, wann zuletzt, und warum er gesperrt ist.
String _weeklySubtitle(WeeklyAnalysisSettings weekly, AIMode mode, {required bool notifies}) {
  if (mode != AIMode.full) return tr('Nur mit „KI nutzen: Vollständig“ – sie startet ohne Antippen.');
  final what = tr(
    'Jeden Montag (beim ersten Öffnen oder im Hintergrund) wertet die KI deine Woche aus; neue Empfehlungen '
    '{0}. Kostenlos über die Anbieter im Worker.',
    [notifies ? tr('kommen per Mitteilung') : tr('stehen unter KI')],
  );
  return switch (weekly.lastRun) {
    final last? when weekly.enabled => tr('{0} Zuletzt: {1}.', [what, dateFormat('d. MMM, HH:mm').format(last)]),
    _ => what,
  };
}

/// Ein im Worker eingerichteter Anbieter (`/v1/health`).
final class WorkerProviderStatus {
  const WorkerProviderStatus({
    required this.id,
    required this.label,
    required this.enabled,
    this.model,
    required this.usesInputsForTraining,
  });

  final String id;
  final String label;
  final bool enabled;
  final String? model;
  final bool usesInputsForTraining;

  static WorkerProviderStatus? fromJson(Object? json) => switch (json) {
    {
      'id': final String id,
      'label': final String label,
      'enabled': final bool enabled,
      'usesInputsForTraining': final bool training,
    } =>
      WorkerProviderStatus(
        id: id,
        label: label,
        enabled: enabled,
        model: json['model'] is String ? json['model'] as String : null,
        usesInputsForTraining: training,
      ),
    _ => null,
  };
}

/// Eingerichtete Anbieter im Worker und internes Protokoll: Anfragen, Tokens, Listenpreis, Fehler.
class AIUsageScreen extends ConsumerStatefulWidget {
  const AIUsageScreen({super.key});

  static String dollars(double value) => value < 0.01 && value > 0 ? '< 0,01 \$' : '${GermanFormat.number(value)} \$';

  static String taskLabel(String task) => switch (task) {
    'daily_note' || 'personal_note' => tr('Tagesnotiz'),
    'meal_analyze' => tr('Mahlzeit auswerten'),
    'nutrition_label' => tr('Etikett lesen'),
    'nutrition_review' => tr('Ernährung auswerten'),
    'gym_hints' => tr('Gym-Tipps'),
    'gym_plan' => tr('Trainingsplan'),
    'coach_chat' => tr('Chat'),
    'meal_now' => tr('Was jetzt?'),
    'weekly_menu' => tr('Wochenmenü'),
    'weekly_recipes' => tr('Rezeptideen'),
    'cook_plan' => tr('Gemeinsam kochen'),
    'pantry_recipes' => tr('Aus dem Kühlschrank'),
    'offer_scan' => tr('Prospekt lesen'),
    'offer_search' => tr('Angebote suchen'),
    'ai_insights' => tr('KI-Analyse'),
    'ping' => tr('Verbindungstest'),
    _ => task,
  };

  @override
  ConsumerState<AIUsageScreen> createState() => _AIUsageScreenState();
}

class _AIUsageScreenState extends ConsumerState<AIUsageScreen> {
  int _days = 30;
  List<WorkerProviderStatus> _providers = const [];
  String? _providerError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = await ref.read(aiClientProvider).send('v1/health', method: 'GET');
      final json = jsonDecode(utf8.decode(data));
      final list = json is Map && json['providerList'] is List
          ? listStrict(json['providerList'], WorkerProviderStatus.fromJson) ?? const <WorkerProviderStatus>[]
          : const <WorkerProviderStatus>[];
      if (!mounted) return;
      setState(() {
        _providers = list;
        if (list.isEmpty) _providerError = tr('Der Worker meldet keine Anbieterliste (ältere Version).');
      });
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _providerError = userErrorText(
            error,
            tr('Laden hat nicht geklappt. Prüfe die Verbindung und versuche es noch einmal.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final usage = ref.watch(coachSettingsProvider).aiUsage;
    final since = DateTime.now().subtract(Duration(days: _days));
    final summary = AIUsageLog.summary(usage, since: since);
    final failures = usage.where((entry) => !entry.ok && !entry.date.isBefore(since)).take(5).toList();
    final muted = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr('KI-Anbieter und Nutzung'))),
      body: ListView(
        children: [
          FormSection(
            header: tr('Im Worker eingerichtet'),
            footer: tr(
              'Anbieter und Modelle stellst du im Worker ein (docs/ki-modelle.md). Fällt einer aus, nimmt der '
              'Worker den nächsten.',
            ),
            children: [
              if (_providers.isEmpty) ListTile(title: Text(_providerError ?? tr('Wird geladen …'), style: muted)),
              for (final provider in _providers)
                ListTile(
                  title: Text(provider.label),
                  trailing: Icon(
                    provider.enabled ? Icons.check_circle : Icons.remove_circle_outline,
                    color: provider.enabled ? AppColors.of(context).good : Theme.of(context).colorScheme.outline,
                    semanticLabel: provider.enabled ? tr('eingerichtet') : tr('nicht eingerichtet'),
                  ),
                  subtitle: provider.enabled && provider.model != null
                      ? Text(
                          provider.model! +
                              (provider.usesInputsForTraining
                                  ? tr(' · kostenloses Kontingent wertet Eingaben aus')
                                  : ''),
                        )
                      : null,
                ),
            ],
          ),
          FormSection(
            header: tr('Nutzung'),
            footer: tr(
              'Listenpreis = was die Anfragen bei bezahlter Nutzung kosten würden. In den kostenlosen Kontingenten '
              '(Gemini, Cerebras, Groq, Mistral, GitHub Models, Workers AI bis 10.000 Neurons am Tag) und auf dem '
              'eigenen Server zahlst du nichts je Anfrage. Mit eigenem Claude-Key ist der Listenpreis das, was '
              'Anthropic deinem Konto berechnet. Protokolliert werden nur Aufgabe, Anbieter, Modell, Tokens und '
              'Dauer – keine Inhalte.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: 7, label: SegmentLabel(tr('7 Tage'))),
                    ButtonSegment(value: 30, label: SegmentLabel(tr('30 Tage'))),
                    ButtonSegment(value: 180, label: SegmentLabel(tr('180 Tage'))),
                  ],
                  selected: {_days},
                  onSelectionChanged: (selection) => setState(() => _days = selection.first),
                ),
              ),
              LabeledRow(label: tr('Anfragen'), value: '${summary.requests}'),
              LabeledRow(label: tr('davon automatisch'), value: '${summary.automatic}'),
              LabeledRow(label: tr('fehlgeschlagen'), value: '${summary.failures}'),
              LabeledRow(label: tr('Listenpreis'), value: AIUsageScreen.dollars(summary.listPriceUsd)),
            ],
          ),
          if (summary.lines.isNotEmpty) ...[
            FormSection(
              header: tr('Je Anbieter und Modell'),
              children: [
                for (final line in summary.lines)
                  ListTile(
                    title: Text('${AIUsageLog.providerLabel(line.provider)} · ${line.model}', maxLines: 2),
                    subtitle: Text(
                      tr(
                        '{0} Anfragen · {1} Fehler · '
                        '{2} Tokens · '
                        'Ø {3} s · {4}',
                        [
                          line.requests,
                          line.failures,
                          line.inputTokens + line.outputTokens,
                          GermanFormat.decimal(line.averageSeconds),
                          AIUsageScreen.dollars(line.listPriceUsd),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            FormSection(
              header: tr('Je Aufgabe'),
              children: [
                for (final item in summary.byTask)
                  LabeledRow(label: AIUsageScreen.taskLabel(item.task), value: '${item.count}'),
              ],
            ),
          ],
          if (failures.isNotEmpty)
            FormSection(
              header: tr('Letzte Fehler'),
              children: [
                for (final entry in failures)
                  ListTile(
                    title: Text(
                      '${AIUsageScreen.taskLabel(entry.task)} · '
                      '${dateFormat('d. MMM y, HH:mm').format(entry.date.toLocal())}',
                    ),
                    subtitle: Text(entry.error ?? tr('unbekannt')),
                  ),
              ],
            ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
