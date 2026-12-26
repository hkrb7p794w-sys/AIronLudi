import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';

/// „Heute anpassen“: Bereiche der Startseite ein- und ausblenden (auch die KI-Empfehlungen ganz).
class TodayDashboardEditor extends ConsumerWidget {
  const TodayDashboardEditor({super.key});

  static String? _detail(TodayModule module) => switch (module) {
    TodayModule.kpis => tr('Drei Ringe mit Ampelfarben; Belastung auf einer Skala von 0 bis {0}.', [
      AppTerms.strainMaximum,
    ]),
    TodayModule.training => tr('Jetzt dran, Geplantes und heute Erledigtes mit Dauer, Puls und Belastung.'),
    TodayModule.ai => tr(
      'Empfehlungen aus Regeln und KI. Export und Import für externe KI bleiben in den Einstellungen.',
    ),
    TodayModule.suggestions => tr('Plan an Tagesform und Wochenbelastung anpassen.'),
    TodayModule.strainDetails => tr('Balken mit Erledigtem, Geplantem und dem üblichen Tag.'),
    _ => null,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final dashboard = settings.todayDashboard;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Heute anpassen'))),
      body: ListView(
        children: [
          FormSection(
            header: tr('Bereiche'),
            footer: tr('Reihenfolge fest: oben Schlaf, Erholung und Belastung, darunter das Training des Tages.'),
            children: [
              for (final module in TodayModule.values)
                SwitchListTile.adaptive(
                  title: Text(module.label),
                  subtitle: switch (_detail(module)) {
                    final detail? => Text(detail),
                    null => null,
                  },
                  value: dashboard.shows(module),
                  onChanged: (visible) =>
                      settings.todayDashboard = TodayDashboard(hidden: {...dashboard.hidden})
                        ..set(module, visible: visible),
                ),
            ],
          ),
          FormSection(
            children: [
              ListTile(
                title: Text(tr('Standard wiederherstellen')),
                onTap: () => settings.todayDashboard = TodayDashboard(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
