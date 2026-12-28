import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/edition.dart';
import '../../services/routing/routing_providers.dart';
import '../../services/store/subscription_service.dart';
import '../../ui/components.dart';
import '../onboarding/notices_screen.dart';
import 'sources_screen.dart';

/// Lizenztexte außerhalb der Flutter-Pakete: übernommener Code, Karten und Lebensmitteldaten. Einmal beim Start.
void registerThirdPartyLicenses([AssetBundle? bundle]) {
  final assets = bundle ?? rootBundle;
  LicenseRegistry.addLicense(() async* {
    yield* Stream.fromIterable(noticeLicenses(await assets.loadString('THIRD_PARTY_NOTICES.md')));
    for (final (name, file) in const [('MapLibre GL JS', 'LICENSE.txt'), ('three.js', 'LICENSE-three.txt')]) {
      yield LicenseEntryWithLineBreaks([name], await assets.loadString('assets/map3d/$file'));
    }
  });
}

/// Lizenzblöcke aus `THIRD_PARTY_NOTICES.md`: je Überschrift der Text zwischen den Zäunen.
@visibleForTesting
List<LicenseEntry> noticeLicenses(String markdown) => [
  for (final section in markdown.split(RegExp(r'^## ', multiLine: true)).skip(1))
    if (RegExp(r'^```\n(.*?)^```', multiLine: true, dotAll: true).firstMatch(section) case final block?)
      LicenseEntryWithLineBreaks([section.split('\n').first.trim()], block[1]!),
];

/// „Rechtliches“: Seiten des Anbieters (nur mit hinterlegten Adressen), Herkunft der Daten und Lizenzen.
class LegalScreen extends ConsumerWidget {
  const LegalScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(legalLinksProvider);
    final pages = [
      (tr('Hilfe und Kontakt'), links.support),
      (tr('Impressum'), links.imprint),
      (tr('Datenschutzerklärung'), links.privacy),
      if (L10n.country == 'US') (tr('Gesundheitsdaten (USA)'), links.healthPrivacy),
      (tr('Nutzungsbedingungen'), links.terms),
    ].where((page) => page.$2.isNotEmpty).toList();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Rechtliches'))),
      body: ListView(
        children: [
          if (pages.isNotEmpty)
            FormSection(
              children: [
                for (final (title, url) in pages)
                  ListTile(
                    title: Text(title),
                    trailing: const DisclosureChevron(),
                    onTap: () => unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
                  ),
              ],
            ),
          FormSection(
            children: [
              ListTile(
                title: Text(tr('Wichtige Hinweise')),
                subtitle: Text(tr('Gesundheit, Training, Allergien, Verkehr und KI')),
                trailing: const DisclosureChevron(),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(tr('Wichtige Hinweise'))),
                      body: ListView(children: const [NoticesList()]),
                    ),
                  ),
                ),
              ),
              if (ref.watch(editionProvider).showsSources)
                ListTile(
                  title: Text(tr('Wissenschaftliche Quellen')),
                  subtitle: Text(tr('Studien und Leitlinien hinter den Empfehlungen')),
                  trailing: const DisclosureChevron(),
                  onTap: () =>
                      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SourcesScreen())),
                ),
            ],
          ),
          FormSection(
            header: tr('Zweck der App'),
            children: [
              ListTile(
                title: Text(
                  tr(
                    'Ein Tagebuch für Training und Ernährung mit Empfehlungen für gesunde Erwachsene. Kein Medizinprodukt, '
                    'keine Diagnose, keine Behandlung.',
                  ),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Verwendete Daten'),
            children: [
              ListTile(
                title: Text(tr('Lebensmittel')),
                subtitle: Text('${BLS.attribution} (CC BY 4.0). Open Food Facts (ODbL).'),
              ),
              ListTile(
                title: Text(tr('Karten')),
                subtitle: Text(
                  ref.watch(mapServicesProvider).tiles
                      ? tr('© OpenStreetMap-Mitwirkende (ODbL), © OpenMapTiles, OpenFreeMap, Mapzen, © MapTiler.')
                      : tr('© OpenStreetMap-Mitwirkende (ODbL), © OpenMapTiles, OpenFreeMap, Mapzen.'),
                ),
              ),
              ListTile(
                title: Text(tr('Lizenzen')),
                subtitle: Text(tr('Freie Software, die in der App steckt')),
                trailing: const DisclosureChevron(),
                onTap: () => showLicensePage(context: context, applicationName: AppTerms.appName),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
