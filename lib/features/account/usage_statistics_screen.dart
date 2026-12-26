import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/ai/ai_client.dart';
import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/dates.dart';
import '../../ui/liquid.dart';

/// Summen der freiwilligen Statistik für das Konto des Betreibers, zum Verbessern der App und zum Mitnehmen als Tabelle.
class UsageStatisticsScreen extends ConsumerStatefulWidget {
  const UsageStatisticsScreen({super.key, this.load});

  /// Andere Quelle für Tests; sonst der Worker.
  final Future<List<UsageMonth>> Function()? load;

  @override
  ConsumerState<UsageStatisticsScreen> createState() => _UsageStatisticsScreenState();
}

class _UsageStatisticsScreenState extends ConsumerState<UsageStatisticsScreen> {
  List<UsageMonth>? _months;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final months = await (widget.load ?? ref.read(usageStatisticsProvider).months)();
      if (mounted) setState(() => _months = months);
    } on AIClientError catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _copy(List<UsageMonth> months) async {
    await Clipboard.setData(ClipboardData(text: UsageMonth.csv(months)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Tabelle kopiert.'))));
  }

  String _name(String month) =>
      dateFormat('LLLL y').format(DateTime(int.parse(month.substring(0, 4)), int.parse(month.substring(5, 7))));

  @override
  Widget build(BuildContext context) {
    final months = _months;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Nutzungsstatistik'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: LiquidSpacing.xxl),
        children: [
          if (_error case final error?)
            FormSection(
              children: [
                ListTile(title: Text(error)),
                ListTile(
                  title: Text(tr('Erneut versuchen')),
                  textColor: Theme.of(context).colorScheme.primary,
                  onTap: () {
                    setState(() => _error = null);
                    unawaited(_load());
                  },
                ),
              ],
            )
          else if (months == null)
            const Padding(
              padding: EdgeInsets.all(LiquidSpacing.xxl),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (months.isEmpty)
            FormSection(
              children: [
                ListTile(
                  title: Text(tr('Noch nichts zu sehen. Ein Monat erscheint, sobald 20 Personen mitgemacht haben.')),
                ),
              ],
            )
          else ...[
            FormSection(
              footer: tr('Nur Summen von Personen, die zugestimmt haben. Antworten von weniger als 5 Personen fehlen.'),
              children: [
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: Text(tr('Als Tabelle kopieren')),
                  textColor: Theme.of(context).colorScheme.primary,
                  iconColor: Theme.of(context).colorScheme.primary,
                  onTap: () => unawaited(_copy(months)),
                ),
              ],
            ),
            for (final month in months)
              FormSection(
                header: _name(month.month),
                children: [
                  LabeledRow(label: tr('Teilnehmende'), value: GermanFormat.grouped(month.participants)),
                  for (final (question, answers) in month.rows)
                    ListTile(
                      title: Text(UsageStatistics.title(question)),
                      subtitle: Text(
                        [
                          for (final (answer, count) in answers)
                            tr('{0}: {1} %', [
                              // Stufen wie „50–59“ nicht umbrechen.
                              UsageStatistics.answer(question, answer).replaceAll('–', '\u2060–\u2060'),
                              (count * 100 / month.participants).round(),
                            ]),
                        ].join(' · '),
                      ),
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
