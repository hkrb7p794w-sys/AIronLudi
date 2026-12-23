// Schnellaktionen, Widgets und `coach://open/…` führen ihre Aktion aus (vorher öffneten sie nur den Reiter).
import 'package:aironludi/app/deep_links.dart';
import 'package:aironludi/app/router.dart';
import 'package:aironludi/features/health/body_battery_screen.dart';
import 'package:aironludi/features/health/health_screen.dart';
import 'package:aironludi/features/indoor/indoor_screen.dart';
import 'package:aironludi/features/nutrition/capture_views.dart';
import 'package:aironludi/features/nutrition/product_search_screen.dart';
import 'package:aironludi/features/plan/my_week_screen.dart';
import 'package:aironludi/features/training/sleep_coach_screen.dart';
import 'package:aironludi/ui/liquid.dart';
import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../app_test.dart' show app;

Future<ProviderContainer> start(WidgetTester tester) async {
  await tester.pumpWidget(await tester.runAsync(() => app(onboarded: true)) as Widget);
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(LiquidTabBar)));
}

/// Wie `openRoute` aus deep_links.dart (dort mit `Ref`).
Future<void> open(WidgetTester tester, ProviderContainer container, AppRoute route, {MealCategory? category}) async {
  if (route.hasAction) {
    container.read(pendingRouteProvider.notifier).open(PendingRoute(route, mealCategory: category));
  } else {
    container.read(pendingRouteProvider.notifier).consume();
  }
  container.read(routerProvider).go(tabPath(route.tab));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('„Mahlzeit erfassen“ öffnet das Erfassen mit der gewünschten Mahlzeit', (tester) async {
    final container = await start(tester);
    await open(tester, container, AppRoute.logMeal, category: MealCategory.dinner);
    expect(find.byType(ProductSearchScreen), findsOneWidget);
    expect(tester.widget<ProductSearchScreen>(find.byType(ProductSearchScreen)).category, MealCategory.dinner);
    expect(container.read(pendingRouteProvider), isNull);
  });

  testWidgets('„Health öffnen“ öffnet die Gesundheitsseite', (tester) async {
    final container = await start(tester);
    await open(tester, container, AppRoute.health);
    expect(find.byType(HealthScreen), findsOneWidget);
    expect(container.read(pendingRouteProvider), isNull);
  });

  testWidgets('Widget-Kacheln: Schlaf, Body Battery und Woche öffnen ihre Seite', (tester) async {
    final container = await start(tester);
    await open(tester, container, AppRoute.sleep);
    expect(find.byType(SleepCoachScreen), findsOneWidget);
    expect(container.read(pendingRouteProvider), isNull);

    await open(tester, container, AppRoute.bodyBattery);
    expect(find.byType(BodyBatteryScreen), findsOneWidget);
    expect(container.read(pendingRouteProvider), isNull);

    await open(tester, container, AppRoute.week);
    expect(find.byType(MyWeekScreen), findsOneWidget);
    expect(container.read(pendingRouteProvider), isNull);
  });

  testWidgets('Knöpfe am Sperrbildschirm: Foto und Barcode öffnen direkt ihre Seite', (tester) async {
    const camera = MethodChannel('plugins.flutter.io/image_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <Object?>[];
    messenger.setMockMethodCallHandler(camera, (call) async {
      calls.add((call.method, (call.arguments as Map)['source']));
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(camera, null));
    final container = await start(tester);
    await open(tester, container, AppRoute.photoMeal);
    expect(calls, [('pickImage', 0)], reason: 'Kamera');
    expect(
      tester.widget<ProductSearchScreen>(find.byType(ProductSearchScreen, skipOffstage: false)).start,
      FoodLogStart.photo,
    );
    expect(find.byType(CaptureScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(CaptureScreen))).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(ProductSearchScreen))).pop();
    await tester.pumpAndSettle();

    await open(tester, container, AppRoute.scanFood);
    expect(find.byType(BarcodeEntryScreen), findsOneWidget);
    expect(container.read(pendingRouteProvider), isNull);
  });

  testWidgets('„AIronQuads“ öffnet das Fahren', (tester) async {
    final container = await start(tester);
    await open(tester, container, AppRoute.indoor);
    expect(find.byType(IndoorScreen), findsOneWidget);
    expect(container.read(pendingRouteProvider), isNull);
  });

  testWidgets('„Trainingsplan“ wählt nur den Reiter Plan', (tester) async {
    final container = await start(tester);
    await open(tester, container, AppRoute.plan);
    expect(container.read(routerProvider).state.uri.path, tabPath(AppTab.plan));
    expect(container.read(pendingRouteProvider), isNull);
  });
}
