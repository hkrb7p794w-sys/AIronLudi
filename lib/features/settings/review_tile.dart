import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';

/// „App bewerten“ unter Ich: öffnet die Seite der App im Store. Nur zeigen, wenn `canOpenStore` gilt.
class ReviewTile extends ConsumerWidget {
  const ReviewTile({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await ref.read(reviewServiceProvider).openStore()) return;
    messenger.showSnackBar(SnackBar(content: Text(tr('Der Store ließ sich nicht öffnen. Versuche es später erneut.'))));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      key: const ValueKey('ich:bewerten'),
      leading: const Icon(Icons.star_outline),
      title: Text(tr('App bewerten')),
      subtitle: Text(tr('Deine Bewertung hilft anderen, die App zu finden')),
      trailing: const DisclosureChevron(),
      onTap: () => unawaited(_open(context, ref)),
    );
  }
}
