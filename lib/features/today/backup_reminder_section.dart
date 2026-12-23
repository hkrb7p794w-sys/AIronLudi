import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';
import '../settings/backup_screen.dart';

/// Hinweis auf „Heute“, wenn die letzte Datensicherung zu alt ist; sonst unsichtbar.
class BackupReminderSection extends ConsumerStatefulWidget {
  const BackupReminderSection({super.key});

  @override
  ConsumerState<BackupReminderSection> createState() => _BackupReminderSectionState();
}

class _BackupReminderSectionState extends ConsumerState<BackupReminderSection> {
  late final SettingsStore _settings = ref.read(settingsStoreProvider);
  late final StreamSubscription<String> _changes;

  @override
  void initState() {
    super.initState();
    if (!_settings.contains(SettingsKeys.backupWatchedSince)) {
      unawaited(_settings.setDouble(SettingsKeys.backupWatchedSince, _seconds(DateTime.now())));
    }
    _changes = _settings.changes.where((key) => key.startsWith('backup.')).listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  static double _seconds(DateTime date) => date.microsecondsSinceEpoch / 1e6;

  DateTime? _date(String key) {
    final seconds = _settings.doubleValue(key);
    return seconds == null ? null : DateTime.fromMicrosecondsSinceEpoch((seconds * 1e6).round());
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final reminder = BackupReminder.check(
      now: now,
      since: _date(SettingsKeys.backupWatchedSince) ?? now,
      lastAutomatic: _date(SettingsKeys.backupLastAuto),
      lastManual: _date(SettingsKeys.backupLastManual),
      snoozedAt: _date(SettingsKeys.backupSnoozedAt),
      automatic: _settings.contains(SettingsKeys.backupFolder),
    );
    if (reminder == null) return const SizedBox.shrink();
    return FormSection(
      children: [
        ListTile(
          key: const ValueKey('heute:sicherung'),
          leading: Icon(Icons.backup_outlined, color: AppColors.of(context).caution),
          title: Text(reminder.title(now)),
          subtitle: Text(reminder.text, style: AppText.footnote(context).copyWith(color: AppColors.muted(context))),
          trailing: const DisclosureChevron(),
          onTap: () =>
              unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BackupScreen()))),
        ),
        ListTile(
          key: const ValueKey('heute:sicherung-spaeter'),
          title: const Text('In zwei Wochen erinnern'),
          textColor: Theme.of(context).colorScheme.primary,
          onTap: () => unawaited(_settings.setDouble(SettingsKeys.backupSnoozedAt, _seconds(DateTime.now()))),
        ),
      ],
    );
  }
}
