import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/edition.dart';
import '../../data/settings/coach_settings.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Erster Bildschirm der Store-Ausgabe: Einwilligung in die Gesundheitsdaten und Alter. Nichts ist vorausgewählt; ohne
/// beides geht es nicht weiter. Die KI fragt für sich, bevor sie zum ersten Mal etwas verschickt ([askAIConsent]).
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _health = false;
  bool _adult = false;

  @override
  Widget build(BuildContext context) {
    // Kräftiger als sonst unter einer Zeile: Worin man einwilligt, muss gut lesbar sein.
    final detail = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('Willkommen'), automaticallyImplyLeading: false),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text('Training, Ernährung und Erholung an einem Ort.', style: AppText.body(context)),
          ),
          FormSection(
            header: 'Deine Daten',
            footer: 'Du kannst das jederzeit unter Ich › Allgemein widerrufen.',
            children: [
              CheckboxListTile(
                value: _health,
                onChanged: (value) => setState(() => _health = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Ich willige ein, dass die App meine Gesundheitsdaten verarbeitet.'),
                subtitle: Text(
                  'Das sind Körperdaten, Training, Ernährung, Schlaf und Puls. Sie liegen auf deinem Gerät. Nur wenn du '
                  'Konto, Teilen oder KI nutzt, gehen die nötigen Angaben an unseren Server.',
                  style: detail,
                ),
              ),
              CheckboxListTile(
                value: _adult,
                onChanged: (value) => setState(() => _adult = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Ich bin mindestens 18 Jahre alt.'),
              ),
              const PrivacyPolicyTile(),
            ],
          ),
          FormSection(
            header: 'Gut zu wissen',
            children: [
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Die App ersetzt keinen ärztlichen Rat.'),
                subtitle: Text(
                  'Frag bei Beschwerden, Vorerkrankungen, Schwangerschaft oder einer Essstörung zuerst ärztlich nach.',
                  style: detail,
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: _health && _adult ? () => ref.read(coachSettingsProvider).grant(ConsentKind.health) : null,
          child: const Text('Weiter'),
        ),
      ),
    );
  }
}

/// Datenschutzerklärung im Browser; ohne hinterlegte Adresse nicht zu sehen.
class PrivacyPolicyTile extends ConsumerWidget {
  const PrivacyPolicyTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(legalLinksProvider).privacy;
    if (url.isEmpty) return const SizedBox.shrink();
    return ListTile(
      title: const Text('Datenschutzerklärung'),
      trailing: const DisclosureChevron(),
      onTap: () => unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
    );
  }
}

/// Fragt vor der ersten KI-Anfrage und merkt sich ein Ja. Nennt die Empfänger beim Namen; Liste wie
/// `worker/src/providers.ts`.
Future<bool> askAIConsent(BuildContext context, CoachSettings settings) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: const Text('KI nutzen?'),
      content: const Text(
        'Dafür schickt die App, was du eingibst oder fotografierst, und passende Angaben zu Training, Ernährung und '
        'Erholung an unseren Server. Der gibt sie an einen KI-Anbieter weiter: Google, Mistral, Groq, Cerebras, GitHub '
        'oder Cloudflare. Name und Konto gehen nicht mit.\n\n'
        'Ohne KI läuft alles andere weiter. Widerrufen kannst du unter Ich › Allgemein.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Nicht jetzt')),
        TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Einwilligen')),
      ],
    ),
  );
  if (agreed != true) return false;
  settings.grant(ConsentKind.ai);
  return true;
}

/// Einwilligungen unter Ich › Allgemein ansehen und widerrufen. Nur in der Store-Ausgabe.
class ConsentSettingsSection extends ConsumerWidget {
  const ConsentSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(editionProvider).asksConsent) return const SizedBox.shrink();
    final settings = ref.watch(coachSettingsProvider);
    return FormSection(
      header: 'Einwilligungen',
      children: [
        SwitchListTile(
          value: settings.allowsAI,
          title: const Text('Daten an die KI schicken'),
          subtitle: const Text('Aus: Alles andere läuft weiter.'),
          onChanged: (value) => value ? unawaited(askAIConsent(context, settings)) : settings.revoke(ConsentKind.ai),
        ),
        ListTile(
          title: const Text('Gesundheitsdaten'),
          subtitle: const Text('Einwilligung widerrufen'),
          trailing: const DisclosureChevron(),
          onTap: () => unawaited(_revokeHealth(context, ref, settings)),
        ),
        const PrivacyPolicyTile(),
      ],
    );
  }

  Future<void> _revokeHealth(BuildContext context, WidgetRef ref, CoachSettings settings) async {
    final reminders = ref.read(reminderServiceProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Einwilligung widerrufen?'),
        content: const Text(
          'Ohne sie kannst du die App nicht weiter nutzen. Deine Daten bleiben auf dem Gerät, bis du die App löschst '
          'oder wieder einwilligst. Dein Konto löschst du vorher unter Ich › Konto, ein Abo kündigst du im Store.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Abbrechen')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(dialog).colorScheme.error),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Widerrufen'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    settings.revoke(ConsentKind.health);
    // Entfernt schon geplante Mitteilungen.
    await reminders.refresh(seasonSchedule: null);
  }
}
