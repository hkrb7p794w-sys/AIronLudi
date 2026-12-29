import 'dart:async';

import 'package:coach_core/coach_core.dart' show LocalUser, UserDirectoryError, tr;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/edition.dart';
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

  static const accountKey = 'demo.account';

  static bool isDemoAccount(LocalUser user, SettingsStore settings) =>
      !user.isLegacy && (user.username == username || settings.boolValue(accountKey));

  static Future<void> prepareDemo(ProviderContainer container) async {
    final settings = container.read(settingsStoreProvider);
    await settings.setBool(SettingsKeys.demo, true);
    await settings.setBool(accountKey, true);
    await seedDemo(container);
  }

  static Future<void> openDemo(UserSession session, {required bool canSwitchUsers}) => session.whilePreparing(() async {
    for (var number = 1; ; number++) {
      final name = number == 1 ? username : '$username$number';
      final existing = session.users.where((user) => user.username == name).firstOrNull;
      if (existing == null) {
        await session.add(username: name, displayName: tr('Demo'), prepare: prepareDemo);
        return;
      }
      if (existing.isLegacy) continue;
      if (canSwitchUsers || !await session.inspect(existing, _isAbandoned)) {
        await session.switchTo(existing.id);
        return;
      }
    }
  });

  static Future<bool> _isAbandoned(ProviderContainer container) async {
    final storage = container.read(appStorageProvider);
    if (storage.settings.boolValue(SettingsKeys.demo)) return false;
    if (container.read(coachSettingsProvider).profile.onboardingDone) return false;
    final database = storage.database;
    for (final table in database.allTables) {
      if (table.actualTableName == database.settingRecords.actualTableName) continue;
      if ((await database.select(table).get()).isNotEmpty) return false;
    }
    return true;
  }

  /// Zurück zum eigenen Benutzer; der Demo-Benutzer verschwindet samt Speicher.
  static Future<void> leaveDemo(UserSession session) async {
    final demo = session.user;
    final settings = session.container.read(settingsStoreProvider);
    if (!settings.boolValue(SettingsKeys.demo)) return;
    if (!isDemoAccount(demo, settings)) {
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
          : isDemoAccount(session.user, ref.watch(settingsStoreProvider))
          ? tr('Du siehst erfundene Daten. Deine eigenen sind unverändert.')
          : tr('Dieser Benutzer steht versehentlich im Demo-Modus. Deine Daten bleiben erhalten.'),
      children: [
        if (isDemo) LeaveDemoTile(session: session),
        if (!isDemo)
          ListenableBuilder(
            listenable: session,
            builder: (_, _) => ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: Text(tr('Demo ansehen')),
              trailing: session.isPreparing
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const DisclosureChevron(),
              onTap: session.isPreparing ? null : () => unawaited(_confirmDemo(context, ref, session)),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmDemo(BuildContext context, WidgetRef ref, UserSession session) async {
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
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await openDemo(session, canSwitchUsers: ref.read(editionProvider).hasDeviceUsers);
    } on Object catch (error) {
      if (!messenger.mounted) rethrow;
      final text = error is UserDirectoryError
          ? error.message
          : tr('Die Demo ließ sich nicht starten. Bitte erneut versuchen.');
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }
  }
}

class LeaveDemoTile extends ConsumerWidget {
  const LeaveDemoTile({super.key, required this.session});

  final UserSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    leading: const Icon(Icons.logout),
    title: Text(tr('Demo beenden')),
    subtitle: Text(
      DemoSection.isDemoAccount(session.user, ref.watch(settingsStoreProvider))
          ? tr('Zurück zu deinen Daten; die Demo wird gelöscht.')
          : tr('Schaltet den Demo-Modus aus; nichts wird gelöscht.'),
    ),
    onTap: () => unawaited(DemoSection.leaveDemo(session)),
  );
}
