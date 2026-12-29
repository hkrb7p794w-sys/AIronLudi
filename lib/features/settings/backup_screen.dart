import 'dart:io';

import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../app/user_providers.dart';
import '../../data/backup/backup_service.dart';
import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../services/share/export_folders.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/error_text.dart';
import '../../ui/share_origin.dart';
import '../../ui/tokens.dart';
import 'demo_section.dart';

/// Datensicherung: automatisch in einen Ordner, als Datei teilen, Sicherung einspielen.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  File? _shared;

  static String format(DateTime date) => dateFormat('d. MMM y, HH:mm').format(date.toLocal());

  Future<void> _message(String text, {String? title}) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title ?? tr('Datensicherung')),
        content: SingleChildScrollView(child: Text(text)),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _chooseFolder() async {
    final service = ref.read(backupServiceProvider);
    final settings = ref.read(settingsStoreProvider);
    try {
      if (service.folderAccess case final access?) {
        final picked = await access.pick();
        if (picked == null) return;
        await settings.setString(SettingsKeys.backupBookmark, picked.bookmark);
        await settings.setString(SettingsKeys.backupFolder, picked.name);
      } else {
        // Die Sicherung schreibt mit Dateipfaden; das neue `pickDirectory` liefert unter Android eine
        // content://-Adresse, die sich so nicht beschreiben lässt. Bis zur Umstellung auf Uri bleibt der Pfad
        // (file_picker 13.6).
        // ignore: deprecated_member_use
        final path = await FilePicker.getDirectoryPath(dialogTitle: tr('Ordner für die Sicherung'));
        if (path == null) return;
        await settings.setString(SettingsKeys.backupFolder, path);
      }
    } on Object catch (error) {
      await _message(
        tr('Der Ordner ließ sich nicht wählen: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]),
      );
      return;
    }
    final name = p.basename(settings.string(SettingsKeys.backupFolder) ?? '');
    final ok = await service.backupToFolder(force: true);
    if (mounted) setState(() {});
    await _message(
      ok
          ? tr('Ordner „{0}“ gewählt und erste Sicherung angelegt.', [name])
          : tr('Ordner gewählt, die erste Sicherung hat aber nicht geklappt.'),
    );
  }

  Future<void> _backupNow(String folder) async {
    final ok = await ref.read(backupServiceProvider).backupToFolder(force: true);
    if (mounted) setState(() {});
    await _message(ok ? tr('Gesichert in „{0}“.', [p.basename(folder)]) : tr('Sichern hat nicht geklappt.'));
  }

  Future<void> _createFile() async {
    try {
      final backup = await ref.read(backupServiceProvider).make();
      // Eigener Export-Ordner: beim Benutzerwechsel gelöscht (`clearSharedExports`), nicht im gemeinsamen Temp-Ordner.
      final folder = await ExportFolders.fresh(ExportFolders.backupExport);
      final file = File(p.join(folder.path, BackupService.shareFileName(backup.createdAt)));
      await file.writeAsBytes(backup.encoded());
      if (mounted) setState(() => _shared = file);
    } on Object catch (error) {
      await _message(
        tr('Sicherung konnte nicht erstellt werden: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]),
      );
    }
  }

  Future<void> _share(File file) async {
    final result = await SharePlus.instance.share(
      ShareParams(sharePositionOrigin: shareOrigin(), files: [XFile(file.path)]),
    );
    if (result.status == ShareResultStatus.dismissed || !mounted) return;
    await ref
        .read(settingsStoreProvider)
        .setDouble(SettingsKeys.backupLastManual, DateTime.now().microsecondsSinceEpoch / 1e6);
  }

  Future<void> _restore() async {
    final KotlinBackup? android;
    AppBackup? own;
    try {
      final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
      if (files.isEmpty || !mounted) return;
      final bytes = await File(files.first.path!).readAsBytes();
      android = KotlinBackup.decode(bytes);
      if (android == null) own = AppBackup.decode(bytes);
    } on BackupFailure catch (error) {
      await _message(error.message);
      return;
    } on Object {
      await _message(tr('Die Datei ließ sich nicht lesen. Bitte wähle die Sicherung noch einmal aus.'));
      return;
    }
    if (android != null) {
      await _restoreAndroid(android);
      return;
    }
    final backup = own!;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Sicherung einspielen?')),
        content: Text(tr('Sicherung vom {0}: {1}.', [format(backup.createdAt), backup.summary])),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Einspielen'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await ref.read(backupServiceProvider).restore(backup);
      if (!mounted) return;
      await _restored(result.text);
    } on Object catch (error) {
      await _message(
        tr('Einspielen hat nicht geklappt: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]),
      );
    }
  }

  /// Nach dem Einspielen: den Stand im Arbeitsspeicher sofort durch den eingespielten ersetzen (sonst überschriebe ihn
  /// der nächste Schreibvorgang), dann alles neu aufbauen.
  Future<void> _restored(String text) async {
    ref.read(coachSettingsProvider).reload();
    final session = ref.read(userSessionProvider);
    await _message(tr('{0} AIronLudi lädt jetzt alles neu.', [text]), title: tr('Sicherung eingespielt'));
    await session?.restart();
  }

  Future<void> _restoreAndroid(KotlinBackup backup) async {
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Sicherung der Android-App einspielen?')),
        content: Text(
          tr(
            '{0} Trainings, {1} Pläne, {2} Mahlzeiten, '
            '{3} Favoriten, {4} eigene Rezepte und '
            '{5} Gewichte. Vorhandenes bleibt erhalten.',
            [
              backup.sessions.length,
              backup.routines.length,
              backup.meals.length,
              backup.favorites.length,
              backup.ownRecipes.length,
              backup.weights.length,
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Abbrechen'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Einspielen'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await ref.read(backupServiceProvider).restoreKotlin(backup, ref.read(coachSettingsProvider));
      if (!mounted) return;
      final skipped = backup.skipped.isEmpty ? '' : tr(' Nicht übernommen: {0}.', [backup.skipped.join('; ')]);
      final onboarding = ref.read(coachSettingsProvider).profile.onboardingDone
          ? ''
          : tr(' Danach die Einrichtung abschließen (Sportarten, Ziel) – die Android-App kannte kein Profil.');
      await _restored('${result.text}$skipped$onboarding');
    } on Object catch (error) {
      await _message(
        tr('Einspielen hat nicht geklappt: {0}', [userErrorText(error, tr('Bitte versuche es noch einmal.'))]),
      );
    }
  }

  Widget _demoLock() {
    final session = ref.watch(userSessionProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Datensicherung'))),
      body: ListView(
        children: [
          FormSection(
            footer: tr(
              'In der Demo sind Sichern und Einspielen gesperrt, damit sich erfundene und eigene Daten nicht vermischen.',
            ),
            children: [if (session != null) LeaveDemoTile(session: session)],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsStoreProvider);
    final folder = settings.string(SettingsKeys.backupFolder);
    final lastSeconds = settings.doubleValue(SettingsKeys.backupLastAuto);
    final last = lastSeconds == null ? null : DateTime.fromMicrosecondsSinceEpoch((lastSeconds * 1e6).round());
    final error = settings.string(SettingsKeys.backupLastError);
    if (ref.watch(appModelProvider).isDemo) return _demoLock();
    return Scaffold(
      appBar: AppBar(title: Text(tr('Datensicherung'))),
      body: ListView(
        children: [
          FormSection(
            header: tr('Automatisch'),
            footer: tr(
              'Einmal am Tag, wenn du die App verlässt, sichert AIronLudi in den Ordner – am besten in einen '
              'Cloud-Ordner. Die Datei liegt außerhalb der App und bleibt auch erhalten, wenn AIronLudi gelöscht '
              'wird. Die vorherige Sicherung bleibt als „…-vorher.json“ liegen.',
            ),
            children: folder == null
                ? [
                    ListTile(
                      leading: const Icon(Icons.create_new_folder_outlined),
                      title: Text(tr('Ordner wählen')),
                      onTap: _chooseFolder,
                    ),
                  ]
                : [
                    LabeledRow(label: tr('Ordner'), value: p.basename(folder)),
                    LabeledRow(label: tr('Letzte Sicherung'), value: last == null ? tr('noch keine') : format(last)),
                    if (error != null)
                      ListTile(
                        leading: Icon(Icons.warning_amber_rounded, color: AppColors.of(context).caution),
                        title: Text(
                          storedErrorText(
                            error,
                            tr('Die Sicherung hat nicht geklappt. Prüfe den Ordner oder wähle ihn neu.'),
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ListTile(
                      leading: const Icon(Icons.refresh),
                      title: Text(tr('Jetzt sichern')),
                      onTap: () => _backupNow(folder),
                    ),
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(tr('Anderen Ordner wählen')),
                      onTap: _chooseFolder,
                    ),
                    ListTile(
                      leading: Icon(Icons.stop_circle_outlined, color: AppColors.of(context).alert),
                      title: Text(
                        tr('Automatische Sicherung beenden'),
                        style: TextStyle(color: AppColors.of(context).alert),
                      ),
                      onTap: () async {
                        await settings.remove(SettingsKeys.backupFolder);
                        await settings.remove(SettingsKeys.backupBookmark);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
          ),
          FormSection(
            header: tr('Von Hand'),
            children: [
              if (_shared case final file?)
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: Text(tr('Sicherung teilen oder in „Dateien“ sichern')),
                  onTap: () => _share(file),
                )
              else
                ListTile(
                  leading: const Icon(Icons.note_add_outlined),
                  title: Text(tr('Sicherung erstellen')),
                  onTap: _createFile,
                ),
            ],
          ),
          FormSection(
            header: tr('Einspielen'),
            footer: tr(
              'Führt zusammen: Vorhandene Krafteinheiten, Mahlzeiten und eigene Aktivitäten (nachgetragen oder in '
              'AIronQuads gefahren) bleiben, fehlende kommen dazu. Die Einstellungen werden durch die der Sicherung '
              'ersetzt. Nicht enthalten sind Zugangsdaten (Uhr, WHOOP, App-Token) – die gibst du nach einer '
              'Neuinstallation neu ein –, der Sekundenverlauf der Fahrten, Einstellungen und Strecken von AIronQuads '
              'sowie aktuelle Rezeptideen und Angebote. Werte deiner Datenquellen kommen beim nächsten Abruf von selbst wieder.',
            ),
            children: [
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: Text(tr('Sicherung einspielen')),
                onTap: _restore,
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
