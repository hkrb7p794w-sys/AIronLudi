import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import 'data_sources_screen.dart' show relativeTime;

/// „Im Hintergrund“ unter Datenquellen: wann zuletzt ohne geöffnete App abgerufen wurde und wie die Widgets morgens
/// ohne Antippen frisch sind (iOS: Kurzbefehl als Automation, Android: Morgenabruf nach der Aufstehzeit).
class BackgroundRefreshSection extends ConsumerWidget {
  const BackgroundRefreshSection({super.key, this.ios});

  /// Für Tests; sonst die Plattform des Geräts.
  final bool? ios;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apple = ios ?? Platform.isIOS;
    final lastRun = ref.watch(settingsStoreProvider).date(SettingsKeys.backgroundRun);
    return FormSection(
      header: 'Im Hintergrund',
      footer: apple
          ? 'Den Hintergrundabruf startet iOS nach eigenem Ermessen – oft erst, wenn du das iPhone schon in der Hand '
                'hast. Zuverlässig morgens: der Kurzbefehl „Daten aktualisieren“ als Automation.'
          : 'Android ruft alle 2 Stunden und kurz nach deiner Aufstehzeit ab, sobald das Telefon wach ist.',
      children: [
        LabeledRow(label: 'Zuletzt im Hintergrund', value: lastRun == null ? 'noch nie' : relativeTime(lastRun)),
        ListTile(
          leading: const Icon(Icons.wb_twilight),
          title: const Text('Morgens automatisch aktualisieren'),
          subtitle: Text(apple ? 'Kurzbefehl als Automation einrichten' : 'Kurz nach der Aufstehzeit'),
          trailing: const DisclosureChevron(),
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => BackgroundRefreshGuideScreen(ios: apple))),
        ),
      ],
    );
  }
}

/// Anleitung „Morgens automatisch aktualisieren“. Die vorgeschlagene Uhrzeit ist die Aufstehzeit des Schlaf-Coaches
/// plus eine halbe Stunde: Bis dahin hat die Uhr die Nacht meist ausgewertet und übertragen.
class BackgroundRefreshGuideScreen extends ConsumerWidget {
  const BackgroundRefreshGuideScreen({super.key, this.ios});

  /// Für Tests; sonst die Plattform des Geräts.
  final bool? ios;

  /// Abstand der vorgeschlagenen Automation zur Aufstehzeit.
  static const afterWakeMinutes = 30;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apple = ios ?? Platform.isIOS;
    final sleep = ref.watch(coachSettingsProvider).sleep;
    final time = SleepCoach.clock(sleep.wakeMinutes + afterWakeMinutes);
    final freeTime = SleepCoach.clock(sleep.freeWakeMinutes + afterWakeMinutes);
    return Scaffold(
      appBar: AppBar(title: const Text('Morgens aktualisieren')),
      body: ListView(
        children: apple ? _ios(context, time: time, freeTime: sleep.usesFreeDayTime ? freeTime : null) : _android(),
      ),
    );
  }

  List<Widget> _ios(BuildContext context, {required String time, required String? freeTime}) => [
    const FormSection(
      footer:
          'Widgets und Morgenbericht zeigen die letzte Nacht, ohne dass du die App öffnest: Eine Automation der '
          'Kurzbefehle-App startet „Daten aktualisieren“ jeden Morgen im Hintergrund. Einmal einrichten, fertig.',
      children: [],
    ),
    FormSection(
      header: 'Einrichten',
      children: [
        _step(context, 1, 'Kurzbefehle öffnen, unten „Automation“ und dann „+“ bzw. „Neue Automation“ tippen.'),
        _step(
          context,
          2,
          '„Tageszeit“ wählen: $time Uhr, täglich – eine halbe Stunde nach deiner Aufstehzeit, wenn die Uhr die Nacht '
          'übertragen hat.${freeTime == null ? '' : ' Für freie Tage eine zweite Automation um $freeTime Uhr.'}',
        ),
        _step(context, 3, '„Sofort ausführen“ wählen, „Bei Ausführung benachrichtigen“ ausschalten, „Weiter“.'),
        _step(context, 4, 'Nach „AIronLudi“ suchen und „Daten aktualisieren“ wählen – fertig.'),
        ListTile(
          leading: const Icon(Icons.open_in_new),
          title: const Text('Kurzbefehle öffnen'),
          onTap: () => launchUrl(Uri.parse('shortcuts://')),
        ),
      ],
    ),
    const FormSection(
      header: 'Andere Auslöser',
      footer:
          'Die Aktion holt höchstens alle 5 Minuten neu und geht auch per Siri: „AIronLudi aktualisieren“. Für den '
          'übrigen Hintergrundabruf in den iOS-Einstellungen unter Allgemein › Hintergrundaktualisierung AIronLudi '
          'eingeschaltet lassen und die App nicht aus dem App-Umschalter wischen.',
      children: [
        ListTile(
          leading: Icon(Icons.alarm),
          title: Text('Wecker wird gestoppt'),
          subtitle: Text('Gleich nach dem Wecker der Uhr-App'),
        ),
        ListTile(
          leading: Icon(Icons.power_off_outlined),
          title: Text('Ladegerät wird getrennt'),
          subtitle: Text('Wenn du das iPhone morgens vom Kabel nimmst'),
        ),
        ListTile(
          leading: Icon(Icons.update),
          title: Text('Zweite Tageszeit'),
          subtitle: Text('Eine Stunde später holt nach, was die Uhr erst spät überträgt'),
        ),
      ],
    ),
  ];

  List<Widget> _android() => const [
    FormSection(
      footer:
          'Android ruft alle 2 Stunden und zusätzlich kurz nach deiner Aufstehzeit (Schlaf-Coach) ab – sobald das '
          'Telefon aus dem Ruhezustand kommt. Widgets und Morgenbericht zeigen dann die letzte Nacht, ohne dass du die '
          'App öffnest.',
      children: [],
    ),
    FormSection(
      header: 'Falls es nicht klappt',
      footer:
          'Manche Hersteller halten Apps im Hintergrund stärker zurück. Dann in den Android-Einstellungen unter Apps › '
          'AIronLudi › Akku „Nicht eingeschränkt“ wählen.',
      children: [
        ListTile(
          leading: Icon(Icons.bedtime_outlined),
          title: Text('Aufstehzeit prüfen'),
          subtitle: Text('Ich › Health und Erholung › Schlaf-Coach'),
        ),
        ListTile(
          leading: Icon(Icons.battery_saver_outlined),
          title: Text('Akku nicht einschränken'),
          subtitle: Text('Sonst verschiebt Android den Abruf bis zum Öffnen'),
        ),
      ],
    ),
  ];

  static Widget _step(BuildContext context, int number, String text) => Semantics(
    label: 'Schritt $number: $text',
    excludeSemantics: true,
    child: ListTile(
      leading: CircleAvatar(radius: 14, child: Text('$number', style: AppText.footnote(context))),
      title: Text(text),
    ),
  );
}
