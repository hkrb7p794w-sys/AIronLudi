import 'dart:async';

import 'package:coach_core/coach_core.dart' show LocalUser, UserDirectoryError, tr;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/user_providers.dart';
import '../../app/user_session.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/demo/demo_seed.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';

/// Demo-Modus (Roast F-1, Stufe 3 / PR 17): ein eigener Benutzer „Demo“ mit erfundenen Daten (35 Tage Tageswerte,
/// Training, Mahlzeiten, Gewicht), um die App zu zeigen oder auszuprobieren. Getrennt wie jeder Benutzer (eigene
/// Datenbank, Schlüssel, Ordner); der Schlüssel `coach.demo` macht ihn zum Demo-Benutzer: nichts wird abgerufen,
/// gesichert, geteilt oder an Widgets gegeben. Zurück über „Benutzer“; dort lässt er sich auch löschen.
class DemoSection extends ConsumerWidget {
  const DemoSection({super.key});

  static const username = 'demo';

  static bool isDemoAccount(LocalUser user) => !user.isLegacy && user.username == username;

  static Future<void> prepareDemo(ProviderContainer container) async {
    await container.read(settingsStoreProvider).setBool(SettingsKeys.demo, true);
    await seedDemo(container);
  }

  /// Zurück zum eigenen Benutzer; der Demo-Benutzer verschwindet samt Speicher.
  static Future<void> leaveDemo(UserSession session) async {
    final demo = session.user;
    final settings = session.container.read(settingsStoreProvider);
    if (!settings.boolValue(SettingsKeys.demo)) return;
    if (!isDemoAccount(demo)) {
      await settings.remove(SettingsKeys.demo);
      await session.restart();
      return;
    }
    final own = session.users.where((user) => user.id != demo.id && user.username != username).firstOrNull;
    if (own == null) return;
    await session.switchTo(own.id);
    await session.remove(demo.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(userSessionProvider);
    if (session == null) return const SizedBox.shrink();
    final isDemo = ref.watch(appModelProvider).isDemo;
    return FormSection(
      header: tr('Demo'),
      footer: !isDemo
          ? tr('Zeigt die App mit erfundenen Daten. Deine Daten bleiben unberührt; zurück geht es an derselben Stelle.')
          : isDemoAccount(session.user)
          ? tr('Du siehst erfundene Daten. Deine eigenen sind unverändert.')
          : tr('Dieser Benutzer steht versehentlich im Demo-Modus. Deine Daten bleiben erhalten.'),
      children: [
        if (isDemo) LeaveDemoTile(session: session),
        if (!isDemo)
          ListTile(
            leading: const Icon(Icons.play_circle_outline),
            title: Text(tr('Demo ansehen')),
            trailing: const DisclosureChevron(),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(tr('Demo ansehen?')),
                  content: Text(tr('Die App zeigt dann erfundene Daten. Deine Daten bleiben unverändert.')),
                  actions: [
                    TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
                    TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Demo öffnen'))),
                  ],
                ),
              );
              if (ok != true) return;
              final existing = session.users.where((user) => user.username == username).firstOrNull;
              if (existing != null) {
                await session.switchTo(existing.id);
                return;
              }
              try {
                await session.add(username: username, displayName: tr('Demo'), prepare: prepareDemo);
              } on Object catch (error) {
                if (!context.mounted) rethrow;
                final text = error is UserDirectoryError
                    ? error.message
                    : tr('Die Demo ließ sich nicht starten. Bitte erneut versuchen.');
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
              }
            },
          ),
      ],
    );
  }
}

class LeaveDemoTile extends StatelessWidget {
  const LeaveDemoTile({super.key, required this.session});

  final UserSession session;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.logout),
    title: Text(tr('Demo beenden')),
    subtitle: Text(
      DemoSection.isDemoAccount(session.user)
          ? tr('Zurück zu deinen Daten; die Demo wird gelöscht.')
          : tr('Schaltet den Demo-Modus aus; nichts wird gelöscht.'),
    ),
    onTap: () => unawaited(DemoSection.leaveDemo(session)),
  );
}
