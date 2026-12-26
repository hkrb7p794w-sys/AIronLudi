import 'package:aironludi/features/account/usage_statistics_screen.dart';
import 'package:aironludi/services/ai/ai_client.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('de_DE'));

  Future<void> show(WidgetTester tester, Future<List<UsageMonth>> Function() load) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: UsageStatisticsScreen(load: load)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Summen in Prozent, Fehler mit neuem Versuch, leer mit Erklärung', (tester) async {
    var fails = true;
    await show(tester, () async {
      if (fails) throw AIClientError.network('Kein Netz');
      return const [
        UsageMonth(
          month: '2027-03',
          participants: 40,
          answers: {
            'sport': {'run': 30, 'bike': 10},
          },
        ),
      ];
    });
    expect(find.textContaining('Kein Netz'), findsOneWidget);
    fails = false;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Laufen: 75 % · Radfahren: 25 %'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show(tester, () async => const []);
    expect(find.textContaining('sobald 20 Personen'), findsOneWidget);
  });
}
