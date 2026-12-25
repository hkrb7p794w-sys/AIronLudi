import 'package:coach_core/coach_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/storage.dart';
import '../../features/ai/ai_controller.dart';
import '../../features/ai/ai_data.dart';
import '../../platform/notifications.dart';
import '../providers.dart';

/// Wochenanalyse ([WeeklyAnalysis]): einmal je Kalenderwoche automatisch dieselbe KI-Analyse wie „Analyse starten“
/// unter KI – beim Öffnen der App (`RootShell`) und im Hintergrundabruf (`BackgroundRefresh`). Läuft über die Anbieter
/// des Workers (kostenlos, für die Betreiberin bzw. den Betreiber ohne Tageslimit) bzw. den eigenen Claude-Key samt
/// Ausweichen. Neue Empfehlungen meldet eine Mitteilung; Regeln, Ziele und Pläne bleiben unberührt.
class WeeklyAnalysisService {
  WeeklyAnalysisService(this._ref, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final Ref _ref;
  final DateTime Function() _clock;
  bool _running = false;

  static const notificationId = 'coach.weeklyAnalysis';
  static const notificationKind = 'weeklyAnalysis';

  /// Führt die Analyse aus, wenn sie fällig ist; Anzahl neuer Empfehlungen, `null` wenn nichts lief oder es nicht
  /// geklappt hat (dann neuer Versuch frühestens nach [WeeklyAnalysis.retryAfter]).
  Future<int?> runIfDue({bool notify = true}) async {
    final settings = _ref.read(coachSettingsProvider);
    final ai = _ref.read(aiClientProvider);
    final now = _clock();
    if (_running ||
        !WeeklyAnalysis.isDue(settings.weeklyAnalysis, now: now) ||
        !ai.allows('ai_insights', trigger: AITrigger.automatic)) {
      return null;
    }
    _running = true;
    settings.weeklyAnalysis = settings.weeklyAnalysis.copyWith(lastAttempt: now);
    final controller = AIController(
      store: _ref.read(settingsStoreProvider),
      schedule: _ref.read(seasonScheduleProvider),
    );
    try {
      final data = await loadAIDataWith(_ref.read);
      final sync = _ref.read(garminSyncServiceProvider);
      controller.refreshRules(settings: settings, sync: sync, data: data, now: now);
      await controller.analyze(
        topic: null,
        settings: settings,
        sync: sync,
        ai: ai,
        data: data,
        now: now,
        trigger: AITrigger.automatic,
      );
      if (controller.error != null) return null;
      settings.weeklyAnalysis = settings.weeklyAnalysis.copyWith(lastRun: now);
      final added = controller.added;
      if (notify && added > 0 && settings.reminders.weeklyAnalysis) await _notify(added);
      return added;
    } on Object {
      return null;
    } finally {
      controller.dispose();
      _running = false;
    }
  }

  Future<void> _notify(int added) async {
    final center = _ref.read(notificationCenterProvider);
    if (center == null) return;
    // Kurz in der Zukunft: Mitteilungen lassen sich nur planen.
    final at = _clock().add(const Duration(seconds: 3));
    try {
      await center.add(
        LocalNotification(
          id: notificationId,
          title: tr('Deine Wochenanalyse ist da'),
          body: WeeklyAnalysis.notificationBody(added),
          day: CalendarDay.fromDate(at),
          hour: at.hour,
          minute: at.minute,
          second: at.second,
          info: const {'kind': notificationKind},
        ),
      );
    } on Object {
      // Ohne Mitteilung: Die Empfehlungen stehen trotzdem unter KI.
    }
  }
}

final weeklyAnalysisProvider = Provider<WeeklyAnalysisService>(WeeklyAnalysisService.new);
