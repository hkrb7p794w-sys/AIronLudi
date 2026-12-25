import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'claude_key_controller.dart';

/// Ich › KI und Automatisierung › Eigener Claude-Key: eigenen Anthropic-API-Key hinterlegen, prüfen, ein- und ausschalten,
/// Modelle wählen, löschen. Ohne aktiven Key läuft die KI wie bisher über die Anbieter des Workers.
class ClaudeKeyScreen extends ConsumerStatefulWidget {
  const ClaudeKeyScreen({super.key});

  @override
  ConsumerState<ClaudeKeyScreen> createState() => _ClaudeKeyScreenState();
}

class _ClaudeKeyScreenState extends ConsumerState<ClaudeKeyScreen> {
  late final ClaudeKeyController _controller;
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller = ClaudeKeyController(ai: ref.read(aiClientProvider), settings: ref.read(coachSettingsProvider));
    // Nach dem Speichern leert der Controller die Eingabe; das Feld folgt.
    _controller.addListener(() {
      if (_controller.keyInput.isEmpty && _text.text.isNotEmpty) _text.clear();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: Text(tr('Claude-Key löschen?')),
        content: Text(
          tr(
            'Der Key wird aus dem sicheren Speicher dieses Geräts entfernt. Die KI läuft danach wieder über den '
            'Standardweg. Bei Anthropic bleibt der Key gültig – dort kannst du ihn bei Bedarf widerrufen.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('Löschen'), style: TextStyle(color: AppColors.of(context).alert)),
          ),
        ],
      ),
    );
    if (confirmed == true) await _controller.deleteKey();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Eigener Claude-Key'))),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final controller = _controller;
          final settings = controller.settings;
          return Stack(
            children: [
              AbsorbPointer(
                absorbing: controller.isBusy,
                child: ListView(
                  children: [
                    FormSection(
                      footer: !controller.isActive
                          ? tr('Aus: Die KI läuft über den Standardweg (Anbieter im Worker), wie für alle anderen.')
                          : settings.fallbackToFree
                          ? tr(
                              'KI-Anfragen laufen über dein Anthropic-Konto und werden dort abgerechnet, ohne '
                              'Tageslimit des Workers. Ist das Guthaben leer, ein Limit erreicht oder Anthropic nicht '
                              'erreichbar, geht es kostenlos über den Standardweg weiter.',
                            )
                          : tr(
                              'KI-Anfragen laufen nur über dein Anthropic-Konto und werden dort abgerechnet, ohne '
                              'Tageslimit des Workers und ohne Ausweichen auf andere Anbieter.',
                            ),
                      children: [
                        SwitchListTile.adaptive(
                          title: Text(tr('Eigenen Claude-Key nutzen')),
                          value: controller.isActive,
                          onChanged: controller.hasKey ? controller.setEnabled : null,
                        ),
                        SwitchListTile.adaptive(
                          title: Text(tr('Bei leerem Guthaben kostenlos weiter')),
                          value: settings.fallbackToFree,
                          onChanged: controller.setFallbackToFree,
                        ),
                        if (controller.maskedKey case final masked?)
                          ListTile(
                            leading: Icon(Icons.key, color: colors.good, semanticLabel: tr('Key hinterlegt')),
                            title: Text(tr('Key hinterlegt')),
                            // Unter dem Titel statt rechts: passt auch bei großer Schrift.
                            subtitle: Text(masked),
                          ),
                        if (!controller.workerConfigured)
                          ListTile(
                            leading: Icon(Icons.info_outline, color: colors.caution, semanticLabel: tr('Hinweis')),
                            title: Text(
                              tr(
                                'Zuerst den KI-Worker einrichten (Ich › Technik › KI-Worker): Der eigene Key '
                                'läuft über ihn.',
                              ),
                            ),
                          ),
                      ],
                    ),
                    FormSection(
                      header: tr('Key'),
                      footer: tr(
                        'Key erstellen: Claude Console (platform.claude.com) › API Keys. Am besten einen eigenen '
                        'Key nur für diese App anlegen und in der Console ein monatliches Ausgabenlimit setzen.',
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          child: TextField(
                            controller: _text,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            keyboardType: TextInputType.visiblePassword,
                            decoration: InputDecoration(
                              labelText: controller.hasKey
                                  ? tr('Neuen Key einfügen')
                                  : tr('Anthropic-API-Key (sk-ant-…)'),
                            ),
                            onChanged: controller.setKeyInput,
                          ),
                        ),
                        ListTile(
                          title: Text(tr('Speichern und prüfen')),
                          enabled: controller.keyInput.trim().isNotEmpty,
                          onTap: () => unawaited(controller.saveKey()),
                        ),
                        if (controller.hasKey) ...[
                          ListTile(title: Text(tr('Verbindung prüfen')), onTap: () => unawaited(controller.check())),
                          // Rot nur am Symbol: roter Text erreicht auf hellem Grund keinen Kontrast von 4,5 : 1.
                          ListTile(
                            leading: Icon(Icons.delete_outline, color: colors.alert, semanticLabel: tr('Löschen')),
                            title: Text(tr('Key löschen')),
                            onTap: () => unawaited(_confirmDelete()),
                          ),
                        ],
                        if (controller.status case final status?)
                          ListTile(
                            leading: Icon(
                              status.ok ? Icons.check_circle : Icons.info_outline,
                              color: status.ok ? colors.good : colors.caution,
                              semanticLabel: status.ok ? tr('Erfolg') : tr('Hinweis'),
                            ),
                            title: Text(status.text, style: theme.textTheme.bodySmall),
                          ),
                      ],
                    ),
                    FormSection(
                      header: tr('Modelle'),
                      footer: tr(
                        'Listenpreis je Million Tokens (Eingabe/Ausgabe): Haiku 0,10/0,50 \$, Sonnet 2/10 \$, '
                        'Opus 4/20 \$. Eine typische Anfrage kostet mit Haiku rund 0,1 Cent, mit Opus etwa 2 bis 5 '
                        'Cent. Was angefallen ist, steht unter Ich › KI und Automatisierung › KI-Anbieter und Nutzung.',
                      ),
                      children: [
                        for (final tier in ClaudeTaskTier.values)
                          MenuPickerTile<ClaudeModel>(
                            title: switch (tier) {
                              ClaudeTaskTier.simple => tr('Einfache Aufgaben'),
                              ClaudeTaskTier.complex => tr('Anspruchsvolle Analysen'),
                            },
                            value: settings.model(tier),
                            values: ClaudeModel.values,
                            label: (model) => model.label,
                            detail: tr('{0} Gilt für: {1}.', [
                              settings.model(tier).detail,
                              ClaudeRouting.describe(tier),
                            ]),
                            onChanged: (model) => controller.setModel(tier, model),
                          ),
                      ],
                    ),
                    FormSection(
                      header: tr('Datenschutz'),
                      footer: tr(
                        'Der Key liegt nur im sicheren Speicher dieses Geräts (Schlüsselbund bzw. Keystore) und nur '
                        'für dieses Profil – nicht in Sicherungen, nicht im KI-Export. Bei einer KI-Anfrage geht er '
                        'verschlüsselt an deinen KI-Worker, der ihn nur für genau diese Anfrage an Anthropic '
                        'weitergibt, ohne ihn zu speichern oder zu protokollieren. Andere Personen, die denselben '
                        'Worker nutzen, verwenden deinen Key nie. Wechselt die Worker-Adresse, schaltet sich der '
                        'eigene Key aus.',
                      ),
                      children: [],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
              if (controller.isBusy) const Center(child: CircularProgressIndicator()),
            ],
          );
        },
      ),
    );
  }
}
