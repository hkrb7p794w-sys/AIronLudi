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
import 'notification_settings_screen.dart';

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

    return Scaffold(
      appBar: AppBar(title: Text(tr('Ernährung'))),
      body: ListView(
        children: [
          FormSection(
            footer: tr(
              'Ziel, Zielgewicht, Tempo oder Zieldatum und Alltag stellst du unter „Ernährungsziel“ ein – mit Vorschau. '
              'Defizit gilt voll an Ruhe- und leichten Tagen, halb an moderaten, an harten Tagen nicht.',
            ),
            children: [
              ListTile(
                title: Text(tr('Ernährungsziel')),
                subtitle: Text(_goalSummary(nutrition)),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NutritionGoalScreen())),
              ),
              StackingTile(
                title: Text(tr('Ernährungsweise')),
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
            header: tr('Körperwerte'),
            footer: tr(
              'Leer lassen, um die Werte deiner Uhr bzw. Gesundheitsdaten zu nutzen. Körperfett ohne Angabe: 15 % (Männer) bzw. 25 %.',
            ),
            children: [
              _OptionalNumberField(
                title: tr('Gewicht'),
                unit: Units.weightUnit,
                value: _convert(nutrition.weightKilograms, Units.fromKilograms),
                placeholder: _convert(garmin?.weightKilograms, Units.fromKilograms),
                onChanged: (number) => change((value) => value.weightKilograms = _convert(number, Units.toKilograms)),
              ),
              _OptionalNumberField(
                title: tr('Größe'),
                unit: Units.heightUnit,
                value: _convert(nutrition.heightCentimeters, Units.fromCentimeters),
                placeholder: _convert(garmin?.heightCentimeters, Units.fromCentimeters),
                onChanged: (number) =>
                    change((value) => value.heightCentimeters = _convert(number, Units.toCentimeters)),
              ),
              _OptionalNumberField(
                title: tr('Körperfett'),
                unit: '%',
                value: nutrition.bodyFatPercent,
                onChanged: (number) => change((value) => value.bodyFatPercent = number),
              ),
              ListTile(
                title: Text(tr('Aktivitätsfaktor ohne Sport {0}', [GermanFormat.decimal(nutrition.activityFactor)])),
                // Training rechnet die App aus Garmin bzw. dem Wochenplan dazu; ein höherer Faktor zählt es doppelt.
                subtitle: Text(
                  tr(
                    'Nur Alltag und Beruf: 1,4 sitzend, 1,6 viel auf den Beinen, 1,8 körperliche Arbeit. Training zählt die App selbst dazu.',
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: tr('Weniger'),
                      icon: const Icon(Icons.remove),
                      onPressed: nutrition.activityFactor <= 1.2
                          ? null
                          : () => change(
                              (value) => value.activityFactor = ((value.activityFactor - 0.1) * 10).round() / 10,
                            ),
                    ),
                    IconButton(
                      tooltip: tr('Mehr'),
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
            header: tr('Makro-Verteilung'),
            footer: tr(
              'Ohne eigene Werte richtet sich Protein nach deinem Ziel ({0} g/kg) '
              'und Fett nach dem Rest (mindestens 20 %). Kohlenhydrate folgen dem Training. Einzelne Tage passt du im '
              'Reiter Ernährung unter „Tagesziel anpassen“ an (Refeed, Ruhetag, ±kcal).',
              [GermanFormat.decimal(nutrition.goal.proteinPerKilogram)],
            ),
            children: [
              SwitchListTile.adaptive(
                title: Text(tr('Eigenes Protein')),
                subtitle: nutrition.proteinPerKilogram == null
                    ? null
                    : Text(tr('{0} g je kg', [GermanFormat.decimal(nutrition.proteinPerKilogram!)])),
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
                title: Text(tr('Eigener Fettanteil')),
                subtitle: nutrition.fatSharePercent == null
                    ? null
                    : Text(tr('mindestens {0} % der Energie', [nutrition.fatSharePercent!.round()])),
                value: nutrition.fatSharePercent != null,
                onChanged: (on) => change((value) => value.fatSharePercent = on ? 30 : null),
              ),
              if (nutrition.fatSharePercent case final share?)
                Slider(
                  value: share,
                  min: NutritionSettings.fatShareRange.$1,
                  max: NutritionSettings.fatShareRange.$2,
                  divisions: 15,
                  label: GermanFormat.percent(share.round()),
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
          const MealReminderSection(),
          FormSection(
            header: tr('Erinnerung'),
            children: [
              SwitchListTile.adaptive(
                title: Text(tr('Abends um 20 Uhr „Tag auswerten“')),
                value: reminders.nutritionReview,
                onChanged: (on) => settings.reminders = reminders.copy()..nutritionReview = on,
              ),
            ],
          ),
          FormSection(
            footer: ref.watch(mealsReplaceNotificationsProvider)
                ? tr(
                    'Farbig und in voller Breite: Serie und je Mahlzeit ein Ring mit „+“ zum Eintragen (Live-Aktivität). '
                    'Das System blendet sie nach einigen Stunden aus; beim nächsten Öffnen der App ist sie wieder da. Dort '
                    'auch: Erinnerung an Mahlzeiten auf dem Sperrbildschirm statt als Mitteilung.',
                  )
                : tr(
                    'Als dauerhafte, lautlose Mitteilung: Serie, Kalorien je Mahlzeit und ein Knopf zum Eintragen. Dort auch: '
                    'nächste Mahlzeit auf dem Sperrbildschirm, zusätzlich zur Mitteilung.',
                  ),
            children: [
              ListTile(
                title: Text(tr('Sperrbildschirm')),
                subtitle: Text(
                  store.boolValue(SettingsKeys.mealsLiveActivity) ? tr('Mahlzeiten heute: an') : tr('Aus'),
                ),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => const LockScreenSettingsScreen())),
              ),
            ],
          ),
          FormSection(
            header: tr('Lebensmittel'),
            children: [
              ListTile(
                title: Text(tr('Eigene Lebensmittel')),
                subtitle: Text(tr('Gemerkte Nährwerte und Portionen ändern oder löschen')),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const OwnFoodsScreen())),
              ),
            ],
          ),
          FormSection(
            header: tr('Nährwertquellen'),
            footer: tr(
              '{0}. Die KI zerlegt Mahlzeiten nur in Lebensmittel; die Nährwerte kommen aus dem BLS. '
              'Ohne passenden Eintrag bleibt die KI-Schätzung (in der Mahlzeit als „geschätzt“ markiert).',
              [BLS.attribution],
            ),
            children: [
              LabeledRow(label: tr('Lebensmittel'), value: 'BLS 4.0'),
              LabeledRow(label: tr('Markenprodukte (Barcode)'), value: tr('Open Food Facts')),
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
  return tr('{0} · {1}{2} % pro Woche', [
    nutrition.goal.shortLabel,
    rate > 0 ? '+' : '−',
    GermanFormat.number(rate.abs()),
  ]);
}

double? _convert(double? value, double Function(double value) convert) => value == null ? null : convert(value);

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
  Widget build(BuildContext context) => StackingTile(
    title: Text(widget.title),
    trailing: SizedBox(
      width: 180,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              textAlign: hasLargeText(context) ? TextAlign.start : TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: widget.placeholder == null
                    ? '–'
                    : tr('{0} (Uhr)', [GermanFormat.decimal(widget.placeholder!)]),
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
