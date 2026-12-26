import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/edition.dart';
import '../../data/settings/coach_settings.dart';
import '../../data/settings/legal_state.dart';
import '../../services/providers.dart';
import '../../services/store/subscription_service.dart';
import '../../services/store/usage_statistics_service.dart';
import '../../ui/components.dart';
import '../../ui/liquid.dart';
import '../../ui/tokens.dart';

/// Erster Bildschirm der Store-Ausgabe: Begrüßung, dann Einwilligung in die Gesundheitsdaten, Alter und Nutzungsbedingungen. Nichts ist
/// vorausgewählt; ohne alle drei geht es nicht weiter. Haben sich nur die Bedingungen geändert, fragt er nur nach ihnen. Die KI fragt für sich, bevor sie zum ersten Mal etwas verschickt ([askAIConsent]).
class ConsentScreen extends ConsumerStatefulWidget {
  const ConsentScreen({super.key});

  @override
  ConsumerState<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends ConsumerState<ConsentScreen> {
  bool _health = false;
  bool _adult = false;
  bool _terms = false;
  bool _statistics = false;

  /// Wer schon eingerichtet ist (Einwilligung widerrufen), braucht keine Begrüßung mehr.
  late bool _welcome = !ref.read(coachSettingsProvider).profile.onboardingDone;

  @override
  Widget build(BuildContext context) {
    if (_welcome) return _WelcomeView(onContinue: () => setState(() => _welcome = false));
    final settings = ref.watch(coachSettingsProvider);
    final asksHealth = !settings.allowsHealthData;
    final asksTerms = !settings.acceptedTerms;
    // Kräftiger als sonst unter einer Zeile: Worin man einwilligt, muss gut lesbar sein.
    final detail = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Bevor es losgeht')), automaticallyImplyLeading: false),
      body: ListView(
        children: [
          if (asksHealth)
            FormSection(
              header: tr('Deine Daten'),
              footer: tr('Du kannst das jederzeit unter Ich › Allgemein widerrufen.'),
              children: [
                CheckboxListTile(
                  value: _health,
                  onChanged: (value) => setState(() => _health = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tr('Ich willige ein, dass die App meine Gesundheitsdaten verarbeitet.')),
                  subtitle: Text(
                    tr(
                      'Das sind Körperdaten, Training, Ernährung, Schlaf und Puls. Sie liegen auf deinem Gerät. Nur wenn du '
                      'Konto, Teilen oder KI nutzt, gehen die nötigen Angaben an unseren Server.',
                    ),
                    style: detail,
                  ),
                ),
                CheckboxListTile(
                  value: _adult,
                  onChanged: (value) => setState(() => _adult = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tr('Ich bin mindestens 18 Jahre alt.')),
                ),
              ],
            ),
          if (asksTerms)
            FormSection(
              header: tr('Bedingungen'),
              footer: asksHealth ? null : tr('Die Nutzungsbedingungen haben sich geändert.'),
              children: [
                CheckboxListTile(
                  key: const ValueKey('einwilligung:bedingungen'),
                  value: _terms,
                  onChanged: (value) => setState(() => _terms = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tr('Ich stimme den Nutzungsbedingungen zu.')),
                  subtitle: Text(
                    tr(
                      'Dazu gehört: Beleidigungen, Hass, Belästigung und sexuelle Inhalte sind verboten. Solche Beiträge '
                      'entfernen wir, Konten können wir sperren.',
                    ),
                    style: detail,
                  ),
                ),
                const TermsTile(),
                const PrivacyPolicyTile(),
              ],
            ),
          if (asksHealth)
            FormSection(
              header: tr('Freiwillig'),
              children: [
                CheckboxListTile(
                  key: const ValueKey('einwilligung:statistik'),
                  value: _statistics,
                  onChanged: (value) => setState(() => _statistics = value ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(tr('Ich helfe mit anonymen Angaben, die App zu verbessern.')),
                  subtitle: Text(statisticsExplanation, style: detail),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: (!asksHealth || _health && _adult) && (!asksTerms || _terms)
              ? () {
                  if (_statistics) settings.grant(ConsentKind.statistics);
                  if (asksTerms) settings.grant(ConsentKind.terms);
                  if (asksHealth) settings.grant(ConsentKind.health);
                }
              : null,
          child: Text(tr('Weiter')),
        ),
      ),
    );
  }
}

/// Umfang und Zweck der Statistik; wie in `worker/src/legal.ts`.
String get statisticsExplanation => tr(
  'Höchstens einmal im Monat grobe Angaben: etwa Altersgruppe, Geschlecht, Ziel, Sportarten und wie oft du Bereiche nutzt. '
  'Ohne Name, Konto, Gewicht, Erkrankungen oder Werte aus Health. Wir zählen nur Summen, um die App zu verbessern. '
  'Diese Summen dürfen wir auch weitergeben.',
);

class _WelcomeView extends StatelessWidget {
  const _WelcomeView({required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: CenteredScroll(
        padding: const EdgeInsets.all(LiquidSpacing.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: LiquidSpacing.xxl,
            children: [
              const SportIcon(symbol: 'heart.fill', color: AppPalette.teal, size: 72),
              Semantics(
                header: true,
                child: Text(
                  tr('Training, Ernährung und Erholung an einem Ort.'),
                  style: AppText.largeTitle(context).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              _Benefit(
                symbol: 'figure.run',
                color: AppPalette.deepOrange,
                title: tr('Wissen, was heute dran ist'),
                text: tr('Dein Plan passt sich an, wenn du müde bist oder etwas ausfällt.'),
              ),
              _Benefit(
                symbol: 'dumbbell.fill',
                color: AppPalette.purple,
                title: tr('Alles an einem Platz festhalten'),
                text: tr('Gym, Laufen und Radfahren aufzeichnen, Essen per Barcode eintragen.'),
              ),
              _Benefit(
                symbol: 'bed.double.fill',
                color: AppPalette.indigo,
                title: tr('Sehen, wie es dir bekommt'),
                text: tr('Schlaf, Puls und Belastung verständlich erklärt.'),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
        onPressed: onContinue,
        child: Text(tr('Los geht’s')),
      ),
    ),
  );
}

class _Benefit extends StatelessWidget {
  const _Benefit({required this.symbol, required this.color, required this.title, required this.text});

  final String symbol;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: LiquidSpacing.l,
      children: [
        SportIcon(symbol: symbol, color: color, size: 40),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(title, style: AppText.headline(context)),
              Text(
                text,
                style: AppText.callout(context).copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Datenschutzerklärung im Browser; ohne hinterlegte Adresse nicht zu sehen (`store/ready.sh` verlangt sie vor dem Hochladen).
class PrivacyPolicyTile extends ConsumerWidget {
  const PrivacyPolicyTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _LegalLink(title: tr('Datenschutzerklärung'), url: ref.watch(legalLinksProvider).privacy);
}

/// Nutzungsbedingungen im Browser, sonst wie [PrivacyPolicyTile].
class TermsTile extends ConsumerWidget {
  const TermsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _LegalLink(title: tr('Nutzungsbedingungen'), url: ref.watch(legalLinksProvider).terms);
}

class _LegalLink extends StatelessWidget {
  const _LegalLink({required this.title, required this.url});

  final String title;
  final String url;

  @override
  Widget build(BuildContext context) => url.isEmpty
      ? const SizedBox.shrink()
      : ListTile(
          title: Text(title),
          trailing: const DisclosureChevron(),
          onTap: () => unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
        );
}

/// Fragt vor der ersten KI-Anfrage und merkt sich ein Ja. Nennt die Empfänger beim Namen; Liste wie
/// `worker/src/providers.ts`.
Future<bool> askAIConsent(BuildContext context, CoachSettings settings) async {
  final agreed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      scrollable: true,
      title: Text(tr('KI nutzen?')),
      content: Text(
        tr(
          'Dafür schickt die App, was du eingibst oder fotografierst, und passende Angaben zu Training, Ernährung und '
          'Erholung an unseren Server. Der gibt sie an einen KI-Anbieter weiter: Google, Mistral, Groq, Cerebras, GitHub '
          'oder Cloudflare. Name und Konto gehen nicht mit.\n\n'
          'Ohne KI läuft alles andere weiter. Widerrufen kannst du unter Ich › Allgemein.',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Nicht jetzt'))),
        TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(tr('Einwilligen'))),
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
      header: tr('Einwilligungen'),
      children: [
        SwitchListTile(
          value: settings.allowsAI,
          title: Text(tr('Daten an die KI schicken')),
          subtitle: Text(tr('Aus: Alles andere läuft weiter.')),
          onChanged: (value) => value ? unawaited(askAIConsent(context, settings)) : settings.revoke(ConsentKind.ai),
        ),
        SwitchListTile(
          key: const ValueKey('einwilligungen:statistik'),
          value: settings.statisticsSince != null,
          title: Text(tr('Anonyme Statistik')),
          subtitle: Text(statisticsExplanation),
          onChanged: (value) =>
              value ? settings.grant(ConsentKind.statistics) : settings.revoke(ConsentKind.statistics),
        ),
        ListTile(
          title: Text(tr('Gesundheitsdaten')),
          subtitle: Text(tr('Einwilligung widerrufen')),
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
        title: Text(tr('Einwilligung widerrufen?')),
        content: Text(
          tr(
            'Ohne sie kannst du die App nicht weiter nutzen. Deine Daten bleiben auf dem Gerät, bis du die App löschst '
            'oder wieder einwilligst. Dein Konto löschst du vorher unter Ich › Konto, ein Abo kündigst du im Store.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(dialog).colorScheme.error),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('Widerrufen')),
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
