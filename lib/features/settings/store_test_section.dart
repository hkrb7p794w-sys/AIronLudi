import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/store/subscription_service.dart';
import '../../services/store/test_app_store.dart';
import '../../ui/components.dart';

class StoreTestSection extends ConsumerWidget {
  const StoreTestSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(testAppStoreProvider);
    if (store == null) return const SizedBox.shrink();
    return FormSection(
      footer: tr('Nur zum Ausprobieren: Kaufen und Wiederherstellen kosten hier nichts.'),
      children: [
        SwitchListTile.adaptive(
          title: Text(tr('Testversion: Abo aktiv')),
          value: ref.watch(subscriptionProvider).plan == AppPlan.plus,
          onChanged: (active) => unawaited(_switchTo(active, store, ref.read(subscriptionProvider))),
        ),
      ],
    );
  }

  Future<void> _switchTo(bool active, TestAppStore store, SubscriptionService subscription) async {
    await store.setActive(active);
    await subscription.refresh();
  }
}
