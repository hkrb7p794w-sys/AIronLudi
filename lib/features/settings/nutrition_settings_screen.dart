import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/settings_store.dart';
import '../../data/storage.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../nutrition/nutrition_goal_screen.dart';
import '../nutrition/own_foods_screen.dart';
import 'lock_screen_settings.dart';
import 'macro_goals_section.dart';
import 'settings_sections.dart';

/// Ziel, Ernährungsweise und Körperwerte für die Tagesziele. Leere Körperwerte = Werte aus Garmin.
class NutritionSettingsScreen extends ConsumerWidget {
  const NutritionSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final store = ref.watch(settingsStoreProvider);
    final garmin = ref.watch(appModelProvider).sync.profile;
    final nutrition = settings.nutrition;
    void change(void Function(NutritionSettings value) update) {
      final copy = nutrition.copy();
      update(copy);
      settings.nutrition = copy;
    }

    final reminders = settings.reminders;
    void changeMeal(MealCategory category, MealReminderSlot slot) {
      final copy = reminders.copy();
      copy.meals[category] = slot;
      settings.reminders = copy;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Ernährung')),
      body: ListView(
        children: [
          FormSection(
            footer:
                'Ziel, Zielgewicht, Tempo oder Zieldatum und Alltag stellst du unter „Ernährungsziel“ ein – mit Vorschau. '
                'Defizit gilt voll an Ruhe- und leichten Tagen, halb an moderaten, an harten Tagen nicht.',
            children: [
              ListTile(
                title: const Text('Ernährungsziel'),
                subtitle: Text(_goalSummary(nutrition)),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NutritionGoalScreen())),
              ),
              ListTile(
                title: const Text('Ernährungsweise'),
                trailing: DropdownButton<Diet>(
                  value: nutrition.diet,
                  underline: const SizedBox.shrink(),
                  items: [for (final diet in Diet.values) DropdownMenuItem(value: diet, child: Text(diet.label))],
                  onChanged: (diet) => change((value) => value.diet = diet ?? value.diet),
                ),
              ),
            ],
          ),
          FormSection(
            header: 'Körperwerte',
            footer: 'Leer lassen, um die Werte deiner Uhr bzw. Gesundheitsdaten zu nutzen. Körperfett ohne Angabe: 15 % (Männer) bzw. 25 %.',
            children: [
              _OptionalNumberField(
                title: 'Gewicht',
                unit: 'kg',
                value: nutrition.weightKilograms,
                placeholder: garmin?.weightKilograms,
                onChanged: (number) => change((value) => value.weightKilograms = number),
              ),
              _OptionalNumberField(
                title: 'Größe',
                unit: 'cm',
                value: nutrition.heightCentimeters,
                placeholder: garmin?.heightCentimeters,
                onChanged: (number) => change((value) => value.heightCentimeters = number),
              ),
              _OptionalNumberField(
                title: 'Körperfett',
                unit: '%',
                value: nutrition.bodyFatPercent,
                onChanged: (number) => change((value) => value.bodyFatPercent = number),
              ),
              ListTile(
                title: Text('Aktivitätsfaktor ohne Sport ${GermanFormat.decimal(nutrition.activityFactor)}'),
                // Training rechnet die App aus Garmin bzw. dem Wochenplan dazu; ein höherer Faktor zählt es doppelt.
                subtitle: const Text(
                  'Nur Alltag und Beruf: 1,4 sitzend, 1,6 viel auf den Beinen, 1,8 körperliche Arbeit. Training zählt die App selbst dazu.',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Weniger',
                      icon: const Icon(Icons.remove),
                      onPressed: nutrition.activityFactor <= 1.2
                          ? null
                          : () => change(
                              (value) => value.activityFactor = ((value.activityFactor - 0.1) * 10).round() / 10,
                            ),
                    ),
                    IconButton(
                      tooltip: 'Mehr',
                      icon: const Icon(Icons.add),
                      onPressed: nutrition.activityFactor >= 2.0
                          ? null
                          : () => change(
                              (value) => value.activityFactor = ((value.activityFactor + 0.1) * 10).round() / 10,
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          FormSection(
            header: 'Makro-Verteilung',
            footer:
                'Ohne eigene Werte richtet sich Protein nach deinem Ziel (${GermanFormat.decimal(nutrition.goal.proteinPerKilogram)} g/kg) '
                'und Fett nach dem Rest (mindestens 20 %). Kohlenhydrate folgen dem Training. Einzelne Tage passt du im '
                'Reiter Ernährung unter „Tagesziel anpassen“ an (Refeed, Ruhetag, ±kcal).',
            children: [
              SwitchListTile.adaptive(
                title: const Text('Eigenes Protein'),
                subtitle: nutrition.proteinPerKilogram == null
                    ? null
                    : Text('${GermanFormat.decimal(nutrition.proteinPerKilogram!)} g je kg'),
                value: nutrition.proteinPerKilogram != null,
                onChanged: (on) =>
                    change((value) => value.proteinPerKilogram = on ? value.goal.proteinPerKilogram : null),
              ),
              if (nutrition.proteinPerKilogram case final protein?)
                Slider(
                  value: protein,
                  min: NutritionSettings.proteinRange.$1,
                  max: NutritionSettings.proteinRange.$2,
                  divisions: 12,
                  label: '${GermanFormat.decimal(protein)} g/kg',
                  onChanged: (number) => change((value) => value.proteinPerKilogram = (number * 10).round() / 10),
                ),
              SwitchListTile.adaptive(
                title: const Text('Eigener Fettanteil'),
                subtitle: nutrition.fatSharePercent == null
                    ? null
                    : Text('mindestens ${nutrition.fatSharePercent!.round()} % der Energie'),
                value: nutrition.fatSharePercent != null,
                onChanged: (on) => change((value) => value.fatSharePercent = on ? 30 : null),
              ),
              if (nutrition.fatSharePercent case final share?)
                Slider(
                  value: share,
                  min: NutritionSettings.fatShareRange.$1,
                  max: NutritionSettings.fatShareRange.$2,
                  divisions: 15,
                  label: '${share.round()} %',
                  onChanged: (number) => change((value) => value.fatSharePercent = number.roundToDouble()),
                ),
            ],
          ),
          MacroGoalsSection(
            nutrition: nutrition,
            weightKilograms:
                nutrition.weightKilograms ?? garmin?.weightKilograms ?? BodyProfile.fallback.weightKilograms,
            change: change,
          ),
          FormSection(
            header: 'Erinnerungen an Mahlzeiten',
            footer:
                'Zur gewohnten Zeit kommt eine Mitteilung – aber nur, wenn die Mahlzeit an dem Tag noch nicht erfasst '
                'ist. Die Zeiten gelten in der aktuellen Zeitzone, auch auf Reisen.',
            children: [
              for (final category in MealReminderSettings.categories) ...[
                SwitchListTile.adaptive(
                  title: Text(category.label),
                  value: reminders.meals[category]?.enabled ?? false,
                  onChanged: (on) => changeMeal(
                    category,
                    (reminders.meals[category] ?? MealReminderSlot(hour: 12, minute: 0)).copyWith(enabled: on),
                  ),
                ),
                if (reminders.meals[category] case final slot? when slot.enabled)
                  ListTile(
                    title: const Text('Uhrzeit'),
                    trailing: Text(timeText(context, slot.hour, slot.minute)),
                    onTap: () async {
                      final time = await pickTime(context, slot.hour, slot.minute);
                      if (time != null) {
                        changeMeal(category, MealReminderSlot(enabled: true, hour: time.hour, minute: time.minute));
                      }
                    },
                  ),
              ],
            ],
          ),
          FormSection(
            header: 'Erinnerung',
            children: [
              SwitchListTile.adaptive(
                title: const Text('Abends um 20 Uhr „Tag auswerten“'),
                value: reminders.nutritionReview,
                onChanged: (on) => settings.reminders = reminders.copy()..nutritionReview = on,
              ),
            ],
          ),
          FormSection(
            footer:
                'Farbig und in voller Breite: Serie und je Mahlzeit ein Ring mit „+“ zum Eintragen (Live-Aktivität). '
                'Das System blendet sie nach einigen Stunden aus; beim nächsten Öffnen der App ist sie wieder da. Dort '
                'auch: Erinnerung an Mahlzeiten auf dem Sperrbildschirm statt als Mitteilung.',
            children: [
              ListTile(
                title: const Text('Sperrbildschirm'),
                subtitle: Text(store.boolValue(SettingsKeys.mealsLiveActivity) ? 'Mahlzeiten heute: an' : 'Aus'),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const LockScreenSettingsScreen())),
              ),
            ],
          ),
          FormSection(
            header: 'Lebensmittel',
            children: [
              ListTile(
                title: const Text('Eigene Lebensmittel'),
                subtitle: const Text('Gemerkte Nährwerte und Portionen ändern oder löschen'),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OwnFoodsScreen())),
              ),
            ],
          ),
          const FormSection(
            header: 'Nährwertquellen',
            footer:
                '${BLS.attribution}. Die KI zerlegt Mahlzeiten nur in Lebensmittel; die Nährwerte kommen aus dem BLS. '
                'Ohne passenden Eintrag bleibt die KI-Schätzung (in der Mahlzeit als „geschätzt“ markiert).',
            children: [
              LabeledRow(label: 'Lebensmittel', value: 'BLS 4.0'),
              LabeledRow(label: 'Markenprodukte (Barcode)', value: 'Open Food Facts'),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// „Zunehmen · +0,35 % pro Woche“.
String _goalSummary(NutritionSettings nutrition) {
  final rate = nutrition.weeklyWeightChangePercent;
  if (rate == null || !nutrition.goal.hasPace) return nutrition.goal.label;
  return '${nutrition.goal.shortLabel} · ${rate > 0 ? '+' : '−'}${GermanFormat.number(rate.abs())} % pro Woche';
}

class _OptionalNumberField extends StatefulWidget {
  const _OptionalNumberField({
    required this.title,
    required this.unit,
    required this.value,
    this.placeholder,
    required this.onChanged,
  });

  final String title;
  final String unit;
  final double? value;
  final double? placeholder;
  final ValueChanged<double?> onChanged;

  @override
  State<_OptionalNumberField> createState() => _OptionalNumberFieldState();
}

class _OptionalNumberFieldState extends State<_OptionalNumberField> {
  late final _text = TextEditingController(text: widget.value == null ? '' : GermanFormat.decimal(widget.value!));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(widget.title),
    trailing: SizedBox(
      width: 180,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: widget.placeholder == null ? '–' : '${GermanFormat.decimal(widget.placeholder!)} (Uhr)',
                border: InputBorder.none,
              ),
              onChanged: (text) => widget.onChanged(text.trim().isEmpty ? null : parseNumber(text)),
            ),
          ),
          const SizedBox(width: 6),
          Text(widget.unit, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    ),
  );
}
