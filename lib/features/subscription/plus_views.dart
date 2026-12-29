import 'dart:async';
import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../app/edition.dart';
import '../../services/store/app_store.dart';
import '../../services/store/purchase_link.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import 'paywall_screen.dart';

/// Geht es schon ohne Abo ([allowed]), sofort weiter, sonst über den Kaufbildschirm.
Future<bool> requirePlus(BuildContext context, PlusFeature feature, {required bool allowed}) async =>
    allowed || await PaywallScreen.show(context, feature);

/// Schloss am Ende einer Zeile, die es nur im Abo gibt.
class PlusLock extends StatelessWidget {
  const PlusLock({super.key});

  @override
  Widget build(BuildContext context) => Icon(Icons.lock_outline, size: 20, semanticLabel: tr('Im Abo enthalten'));
}

/// Vor einer KI-Funktion, die es nur im Abo gibt.
Future<bool> requirePlusAI(BuildContext context, WidgetRef ref, String task) =>
    requirePlus(context, PlusFeature.coach, allowed: ref.read(appAccessProvider).canAsk(task));

/// Zeile an der Stelle von etwas, das im Abo steckt; Antippen öffnet den Kaufbildschirm.
class PlusNotice extends StatelessWidget {
  const PlusNotice({super.key, required this.feature, required this.title, this._detail});

  final PlusFeature feature;
  final String title;
  final String? _detail;
  String get detail => _detail ?? tr('Im Abo enthalten');

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.lock_outline),
    title: Text(title),
    subtitle: Text(detail),
    trailing: const DisclosureChevron(),
    onTap: () => unawaited(PaywallScreen.show(context, feature)),
  );
}

/// Im laufenden Training kein Kaufbildschirm, sondern gleich eine freie Übung. Gibt sie zurück, wenn die Person sie
/// nimmt.
Future<ExerciseInfo?> offerFreeAlternative(BuildContext context, AppAccess access, ExerciseInfo exercise) {
  final free = access.freeAlternative(exercise);
  return showDialog<ExerciseInfo>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(exercise.name),
      content: Text(
        tr('{0} gibt es im Abo.{1}', [
          exercise.name,
          free == null ? '' : tr(' Ähnlich und kostenlos: {0}.', [free.name]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(), child: Text(tr('Abbrechen'))),
        if (free != null)
          TextButton(onPressed: () => Navigator.of(dialog).pop(free), child: Text(tr('{0} nehmen', [free.name]))),
      ],
    ),
  );
}

/// Widerruf und Erstattung laufen beim Verkäufer, also bei Apple oder Google.
String get refundURL =>
    Platform.isIOS ? 'https://reportaproblem.apple.com' : 'https://support.google.com/googleplay/answer/2479637';

/// „Abo“ unter „Ich“: ansehen, verwalten bzw. kündigen, wiederherstellen. Nur in der Store-Ausgabe.
class SubscriptionSection extends ConsumerStatefulWidget {
  const SubscriptionSection({super.key});

  @override
  ConsumerState<SubscriptionSection> createState() => _SubscriptionSectionState();
}

class _SubscriptionSectionState extends ConsumerState<SubscriptionSection> {
  bool _working = false;

  Future<void> _run(Future<String?> Function(SubscriptionService service) action) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _working = true);
    String? message;
    try {
      message = await action(ref.read(subscriptionProvider));
    } on StoreException catch (error) {
      message = error.message;
    } on Object {
      message = tr('Der Store ist gerade nicht erreichbar. Bitte versuche es noch einmal.');
    }
    if (mounted) setState(() => _working = false);
    if (message != null) messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(editionProvider) == AppEdition.private) return const SizedBox.shrink();
    final active = ref.watch(appAccessProvider).hasEverything;
    final link = ref.watch(purchaseLinkProvider);
    return FormSection(
      header: tr('Abo'),
      footer: active && link.problem != null
          ? link.problem
          : active && link.needsAccount
          ? tr('Für die KI im Abo brauchst du ein Konto. Alles andere geht auch ohne.')
          : active
          ? tr('Beim Kündigen bleibt alles bis zum Ende der bezahlten Zeit frei. Deine Daten bleiben auch danach.')
          : null,
      children: [
        if (active)
          ListTile(
            leading: const Icon(Icons.workspace_premium_outlined),
            title: Text(tr('Abo verwalten oder kündigen')),
            subtitle: Text(tr('Läuft. Alles ist freigeschaltet.')),
            trailing: const DisclosureChevron(),
            enabled: !_working,
            onTap: () => unawaited(
              _run((service) async {
                await service.manage();
                return null;
              }),
            ),
          )
        else
          ListTile(
            leading: const Icon(Icons.workspace_premium_outlined),
            title: Text(tr('Abo ansehen')),
            subtitle: Text(tr('Du nutzt die kostenlose Fassung.')),
            trailing: const DisclosureChevron(),
            onTap: () => unawaited(PaywallScreen.show(context)),
          ),
        ListTile(
          leading: const Icon(Icons.undo),
          title: Text(tr('Kauf widerrufen oder Geld zurück')),
          subtitle: Text(tr('Das geht direkt beim Store.')),
          trailing: const DisclosureChevron(),
          onTap: () => unawaited(launchUrl(Uri.parse(refundURL), mode: LaunchMode.externalApplication)),
        ),
        ListTile(
          leading: const Icon(Icons.restore),
          title: Text(tr('Käufe wiederherstellen')),
          enabled: !_working,
          onTap: () => unawaited(
            _run((service) async {
              final link = ref.read(purchaseLinkProvider);
              final active = await service.restore();
              if (active ?? false) await link.sync(again: true);
              return switch (active) {
                true => tr('Dein Abo läuft. Alles ist freigeschaltet.'),
                false => tr('Zu diesem Store-Konto gibt es kein laufendes Abo.'),
                null => tr('Der Store hat nicht geantwortet. Bitte versuche es noch einmal.'),
              };
            }),
          ),
        ),
      ],
    );
  }
}

/// „Abo“ als eigene Seite, für die Suche unter „Ich“.
class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Abo'))),
    body: ListView(children: const [SubscriptionSection()]),
  );
}
