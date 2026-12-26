import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/garmin/garmin_workout_service.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';

/// Knopf „An die Uhr senden“: Tag wählen, Schritte prüfen, senden. Nur auf Wunsch je Einheit.
class SendToWatchButton extends StatelessWidget {
  const SendToWatchButton({super.key, required this.plan, required this.day});

  final WorkoutPlan plan;
  final CalendarDay day;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.watch),
    title: Text(tr('An die Uhr senden')),
    onTap: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => SendToWatchScreen(plan: plan, initialDay: day),
      ),
    ),
  );
}

/// Tag wählen, Schritte prüfen, senden (Port von `SendToWatchSheet`).
class SendToWatchScreen extends ConsumerStatefulWidget {
  const SendToWatchScreen({super.key, required this.plan, required this.initialDay});

  final WorkoutPlan plan;
  final CalendarDay initialDay;

  @override
  ConsumerState<SendToWatchScreen> createState() => _SendToWatchScreenState();
}

class _SendToWatchScreenState extends ConsumerState<SendToWatchScreen> {
  late CalendarDay _day = widget.initialDay;
  bool _sending = false;
  String? _message;

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day.referenceDate,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 366)),
      locale: pickerLocale,
    );
    if (picked != null) setState(() => _day = CalendarDay.fromDate(picked));
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final message = await GarminWorkoutService.send(
      widget.plan,
      day: _day,
      connect: ref.read(garminConnectProvider),
      settings: ref.read(coachSettingsProvider),
    );
    if (!mounted) return;
    setState(() {
      _message = message;
      _sending = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(coachSettingsProvider);
    final sentBefore = settings.sentWorkouts.ids[SentWorkouts.key(name: widget.plan.name, day: _day)] != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.plan.name),
        automaticallyImplyLeading: false,
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: CompactText(tr('Fertig')))],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: sentBefore ? tr('Für diesen Tag schon gesendet – erneutes Senden ersetzt die Einheit.') : null,
            children: [ListTile(title: Text(tr('Tag')), trailing: Text(GermanFormat.date(_day)), onTap: _pickDay)],
          ),
          FormSection(
            header: tr('Schritte auf der Uhr'),
            children: [
              for (final line in GarminWorkout.summary(widget.plan.steps)) ListTile(dense: true, title: Text(line)),
            ],
          ),
          if (_message case final message?) FormSection(children: [ListTile(title: Text(message))]),
          FormSection(
            footer: tr(
              'Die Einheit landet im Garmin-Connect-Kalender und beim nächsten Synchronisieren auf der Uhr. Ziele '
              '(Pace, Puls) stehen als Notiz am Schritt. Garmin kann diese inoffizielle Schnittstelle jederzeit '
              'ändern.',
            ),
            children: [
              ListTile(
                enabled: !_sending,
                title: Text(_sending ? tr('Wird gesendet …') : tr('Senden')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: _send,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
