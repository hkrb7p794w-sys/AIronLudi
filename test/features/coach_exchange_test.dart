// Externe KI: Export erstellen, Antwort importieren (Hinweise), Prompt-Bibliothek mit eigenem Prompt.
import 'dart:async';
import 'dart:io';

import 'package:aironludi/data/storage.dart';
import 'package:aironludi/features/ai/coach_exchange.dart';
import 'package:aironludi/features/ai/prompt_library_screen.dart';
import 'package:aironludi/features/indoor/indoor_providers.dart';
import 'package:aironludi/services/providers.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;

import '../app_test.dart' show app;

final _schedule = SeasonSchedule.load(File('packages/coach_core/assets/season-plan.json').readAsStringSync())!;

Future<ProviderContainer> _open(WidgetTester tester, Widget screen, {List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true, overrides: overrides)) as Widget);
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
  unawaited(
    Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

final class _Picker extends FilePickerPlatform {
  _Picker(this.file);

  final PlatformFile file;

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [file];
}

final class _Picked extends PlatformFile {
  _Picked(this.uri);

  @override
  final Uri uri;

  @override
  String get name => 'antwort.md';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  testWidgets('Export: Zeitraum, Daten, erstellen', (tester) async {
    await _open(tester, const CoachExportScreen());
    expect(find.text('Gym'), findsOneWidget);
    expect(find.textContaining('0 Einträge'), findsWidgets);
    await _tap(tester, find.text('Export erstellen'));
    expect(find.text('Datei teilen'), findsOneWidget);
    expect(find.text('Als Text kopieren'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (name, screen) in [
    ('Export', const CoachExportScreen()),
    ('Prompt', PromptDetailScreen(template: PromptLibrary.builtIn.first)),
  ]) {
    testWidgets('$name: scheitert das Laden, Hinweis mit „Erneut versuchen“', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
      final db = container.read(databaseProvider);
      Future<void> sql(String statement) async {
        unawaited(db.customStatement(statement));
        await tester.pumpAndSettle();
      }

      await sql('ALTER TABLE gym_session_records RENAME TO weg');
      unawaited(
        Navigator.of(tester.element(find.byType(LiquidTabBar))).push(MaterialPageRoute<void>(builder: (_) => screen)),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(find.text('Export nicht möglich'), findsOneWidget);
      expect(find.text('Daten werden geladen …'), findsNothing);
      expect(find.textContaining('0 Einträge'), findsNothing);

      await sql('ALTER TABLE weg RENAME TO gym_session_records');
      await tester.tap(find.text('Erneut versuchen'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(find.text('Export nicht möglich'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$name: Schließen während des Ladens löst keinen Fehler aus', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
      await tester.pumpAndSettle();
      final navigator = Navigator.of(tester.element(find.byType(LiquidTabBar)));
      unawaited(navigator.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => screen)));
      await tester.pump();
      navigator.pop();
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Import: Schließen während eine Datei gelesen wird löst keinen Fehler aus', (tester) async {
    final folder = Directory.systemTemp.createTempSync('import');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File(p.join(folder.path, 'antwort.md'))..writeAsStringSync('Antwort');
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    FilePickerPlatform.instance = _Picker(_Picked(file.uri));
    await _open(tester, const CoachImportScreen());
    await tester.scrollUntilVisible(find.text('Aus Datei laden'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Aus Datei laden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aus Datei laden'));
    await tester.pump();
    Navigator.of(tester.element(find.byType(CoachImportScreen))).pop();
    await tester.pumpAndSettle();
    for (var turn = 0; turn < 20; turn++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byType(CoachImportScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Import: unlesbare Datei zeigt eine Meldung', (tester) async {
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    FilePickerPlatform.instance = _Picker(
      _Picked(Uri.file(p.join(Directory.systemTemp.path, 'gibt-es-nicht', 'antwort.md'))),
    );
    await _open(tester, const CoachImportScreen());
    await tester.scrollUntilVisible(find.text('Aus Datei laden'), 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Aus Datei laden'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aus Datei laden'));
    for (var turn = 0; turn < 20; turn++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.scrollUntilVisible(
      find.textContaining('Die Datei ließ sich nicht lesen'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Import: Antwort prüfen und Hinweise übernehmen', (tester) async {
    final container = await _open(tester, const CoachImportScreen());
    await tester.enterText(
      find.byType(TextField),
      'Hier mein Vorschlag:\n```ironludi\n{"hinweise": ["Schlaf vor harten Tagen priorisieren."]}\n```',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    expect(find.text('HINWEISE DER KI'), findsOneWidget);
    await _tap(tester, find.text('Auswahl übernehmen'));
    expect(find.text('Übernommen'), findsOneWidget);
    expect(container.read(coachSettingsProvider).importedNotes?.texts, ['Schlaf vor harten Tagen priorisieren.']);

    await tester.enterText(find.byType(TextField), 'ohne Block');
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    expect(find.textContaining('Kein Plan im App-Format'), findsOneWidget);
  });

  testWidgets('Import: Rad-Workouts aus Claude landen unter „Eigene Workouts“ in AIronQuads', (tester) async {
    final container = await _open(tester, const CoachImportScreen());
    await tester.enterText(
      find.byType(TextField),
      '```ironludi\n{"modell": "Claude", "rad_workouts": [{"titel": "Sweet Spot 3×12", "schritte": [{"art": '
      '"warmup", "min": 10, "ftp": 0.5, "ftp_bis": 0.75}, {"n": 3, "schritte": [{"min": 12, "ftp": 0.9}, {"art": '
      '"erholung", "min": 4, "ftp": 0.55}]}, {"art": "ausklang", "min": 8, "ftp": 0.6, "ftp_bis": 0.4}]}]}\n```',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    expect(find.text('RAD-WORKOUTS FÜR AIRONQUADS'), findsOneWidget);
    expect(find.text('66 min · 3×12 min @ 90 % FTP'), findsOneWidget);
    await _tap(tester, find.text('Auswahl übernehmen'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final saved = container.read(customWorkoutsProvider).single;
    expect(saved.title, 'Sweet Spot 3×12');
    expect(saved.totalSeconds, 66 * 60);
    expect(find.text('Rad-Workouts ansehen'), findsOneWidget);
  });

  testWidgets('Import: Saisonplan-Änderung prüfen, übernehmen, wirksamer Plan folgt', (tester) async {
    // Nächste Woche mit Zwift, die weder Renn- noch Testwoche ist (der Test läuft mit dem echten Datum). Z04
    // (60 min Zone 2) erlauben die Regeln in jeder Phase.
    final today = CalendarDay.today();
    final week = _schedule.weeks.where((week) {
      final monday = week.monday;
      return monday != null &&
          monday > today &&
          week.z.isNotEmpty &&
          week.zc != 'Z04' &&
          (week.key ?? '').isEmpty &&
          !SeasonPlanImport.isTest(week, PlannedUnitKind.bike);
    }).firstOrNull;
    if (week == null) return; // Saison vorbei.
    final container = await _open(
      tester,
      const CoachImportScreen(),
      overrides: [seasonPlanDataProvider.overrideWithValue(_schedule)],
    );
    container.read(coachSettingsProvider).profile = UserProfile(mode: ProfileMode.season, onboardingDone: true);
    await tester.enterText(
      find.byType(TextField),
      '```ironludi\n{"modell": "Claude", "saisonplan": {"aenderungen": [{"woche": "${week.w}", "einheit": "rad", '
      '"zwift": "Z04", "begruendung": "Mehr Grundlage"}]}}\n```',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    await tester.scrollUntilVisible(find.text('SAISONPLAN'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('SAISONPLAN'), findsOneWidget);
    expect(find.textContaining('Neu: Z04 Z2 und Kadenz'), findsOneWidget);
    expect(find.text('Begründung: Mehr Grundlage'), findsOneWidget);
    await _tap(tester, find.text('Auswahl übernehmen'));
    expect(find.text('Saisonplan ansehen'), findsOneWidget);
    final changes = container.read(coachSettingsProvider).seasonPlan.changes;
    expect(changes.single.zwiftCode, 'Z04');
    expect(changes.single.model, 'Claude');
    expect(container.read(seasonScheduleProvider)!.weeks.firstWhere((item) => item.w == week.w).zc, 'Z04');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Import: Empfehlungen einer externen KI wählen, überschreiben und verwerfen', (tester) async {
    final container = await _open(tester, const CoachImportScreen());
    final settings = container.read(coachSettingsProvider);
    final now = DateTime.now();
    Insight make(InsightTopic topic, String subject, String title, InsightOrigin origin) => Insight(
      topic: topic,
      subject: subject,
      title: title,
      text: 'alt',
      direction: InsightDirection.more,
      origin: origin,
      created: now,
      validUntil: now.add(const Duration(days: 7)),
      basis: const ['Fakt'],
      model: origin == InsightOrigin.ai ? 'llama' : null,
    );
    settings.insights = [
      make(InsightTopic.recovery, 'schlaf', 'Mehr schlafen', InsightOrigin.ai),
      make(InsightTopic.nutrition, 'protein', 'Protein erhöhen', InsightOrigin.rules),
      make(InsightTopic.training, 'bankdruecken', 'Bankdrücken steigern', InsightOrigin.ai),
    ];
    await tester.enterText(
      find.byType(TextField),
      '```ironludi\n{"modell": "Claude", "empfehlungen": ['
      '{"id": "erholung.schlaf", "titel": "8 h vor harten Tagen", "text": "neu", "richtung": "mehr"},'
      '{"id": "ernaehrung.protein", "titel": "Protein 1,8 g/kg", "text": "neu", "richtung": "mehr"}],'
      '"verwerfen": ["training.bankdruecken"]}\n```',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    expect(find.text('EMPFEHLUNGEN VON CLAUDE'), findsOneWidget);
    expect(find.text('Überschreibt: „Mehr schlafen“ (KI (llama))'), findsOneWidget);
    expect(find.text('Überschreibt: „Protein erhöhen“ (Regeln der App)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('ALS FALSCH ODER ÜBERHOLT MARKIERT'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Bankdrücken steigern'), findsOneWidget);
    await _tap(tester, find.text('Auswahl übernehmen'));
    expect(find.text('Übernommen'), findsOneWidget);
    final byID = {for (final insight in settings.insights) insight.id: insight};
    expect(byID['erholung.schlaf']?.title, '8 h vor harten Tagen');
    expect(byID['erholung.schlaf']?.model, 'Claude');
    expect(byID['ernaehrung.protein']?.title, 'Protein erhöhen'); // Regel nicht vorausgewählt
    expect(byID['training.bankdruecken']?.status, InsightStatus.dismissed);
  });

  testWidgets('Import: Trainingsplan von Claude mit Namen, englischen Schlüsseln und Kommas kommt an', (tester) async {
    final container = await _open(tester, const CoachImportScreen());
    final settings = container.read(coachSettingsProvider);
    final before = settings.gym.routines.length;
    await tester.enterText(
      find.byType(TextField),
      'Klar! Hier ist dein neuer Plan:\n\n```json\n{\n  "routines": [\n'
      '    {"name": "Claude Ganzkörper A", "exercises": [\n'
      '      {"name": "Kniebeugen", "sets": 4, "reps": "6-8"},\n'
      '      {"name": "Bankdrücken (Langhantel)", "sets": 3, "reps": "8-10"},\n'
      '      "Klimmzüge",\n'
      '    ]},\n  ],\n  "weekly_plan": {"monday": "Ganzkörper Krafttraining", "thursday": "Laufen locker"}\n}\n```\n'
      'Viel Erfolg!',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    expect(find.text('Claude Ganzkörper A'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('„Kniebeugen“ als Kniebeuge übernommen.'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('„Kniebeugen“ als Kniebeuge übernommen.'), findsOneWidget);
    // Der Knopf zum Übernehmen bleibt unten sichtbar, auch bei langer Vorschau.
    expect(find.widgetWithText(FilledButton, 'Auswahl übernehmen'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Auswahl übernehmen'));
    await tester.pumpAndSettle();
    final routines = settings.gym.routines;
    expect(routines.length, before + 1);
    final imported = routines.singleWhere((routine) => routine.name == 'Claude Ganzkörper A');
    expect(imported.items.map((item) => item.exerciseID), ['kniebeuge', 'bankdruecken', 'klimmzug']);
    expect(imported.items.first.sets, 4);
    expect(settings.profile.schedule.slots(Weekday.thursday).single.sport, TrainingSport.run);
    expect(find.text('Trainingspläne ansehen'), findsOneWidget);
    expect(find.text('Wochenplan ansehen'), findsOneWidget);
  });

  testWidgets('Import: Wochenplan als Markdown-Tabelle mit „Diese Woche“ (.md-Datei)', (tester) async {
    final container = await _open(tester, const CoachImportScreen());
    final settings = container.read(coachSettingsProvider);
    const days = ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'];
    await tester.enterText(
      find.byType(TextField),
      '# Wochenplan\n\nPhase: Grundlage\n\n## Diese Woche\n\n| Tag | Einheit | Hinweis |\n|---|---|---|\n'
      '${days.map((day) => '| $day | Lockeres Schwimmen, 45 min | Technik |').join('\n')}\n\n'
      '## Dauerhafter Wochenplan ab Montag\n\n| Tag | Einheit | Hinweis |\n|---|---|---|\n'
      '${days.map((day) => '| $day | Krafttraining | – |').join('\n')}\n',
    );
    await tester.pump();
    await _tap(tester, find.text('Prüfen'));
    await tester.scrollUntilVisible(
      find.text('Für diese Woche übernehmen'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Für diese Woche übernehmen'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Auswahl übernehmen'));
    await tester.pumpAndSettle();
    final today = CalendarDay.today();
    final weekday = Weekday.values[today.weekdayIndex];
    expect(
      settings.profile.schedule.slots(weekday).single,
      const SessionSlot(TrainingSport.strength, SessionIntensity.hard),
    );
    expect(settings.schedule(today).slots(weekday).single, const SessionSlot(TrainingSport.swim));
    expect(settings.schedule(today.adding(7)).slots(weekday).single.sport, TrainingSport.strength);
    expect(settings.importedNotes?.texts, contains('Phase: Grundlage'));
    expect(find.text('Wochenplan ansehen'), findsOneWidget);
  });

  testWidgets('Prompt-Bibliothek: Vorlage, eigener Prompt', (tester) async {
    final container = await _open(tester, const PromptLibraryScreen());
    final first = PromptLibrary.builtIn.first;
    await tester.tap(find.text(first.title));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(find.byType(PromptDetailScreen), findsOneWidget);
    expect(find.text('ANGEHÄNGTE DATEN'), findsOneWidget);
    await _tap(tester, find.text('Als eigenen Prompt speichern'));
    expect(find.byType(PromptEditor), findsOneWidget);
    await tester.tap(find.text('Sichern'));
    await tester.pumpAndSettle();
    final custom = container.read(coachSettingsProvider).customPrompts;
    expect(custom.single.title, '${first.title} (eigen)');
    expect(custom.single.isCustom, isTrue);
    expect(tester.takeException(), isNull);
  });
}
