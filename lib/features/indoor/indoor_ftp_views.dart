import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/liquid.dart';
import '../../ui/tokens.dart';
import 'indoor_providers.dart';

/// „FTP für diese Fahrt“ (Wunsch vom 23.12.2026): an müden Tagen mit weniger rechnen, ohne die FTP zu ändern.
class RideFtpTile extends ConsumerWidget {
  const RideFtpTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final percent = ref.watch(rideFtpPercentProvider);
    final ftp = ref.watch(indoorFtpProvider);
    final watts = RideFtp.watts(ftp ?? 200, percent);
    void change(int delta) => ref.read(rideFtpPercentProvider.notifier).set(percent + delta);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('FTP für diese Fahrt', style: AppText.body(context)),
                Text(
                  percent == RideFtp.standard
                      ? (ftp == null ? 'Unbekannt, gerechnet wird mit 200 W' : '$ftp W · müde? Rechne mit weniger')
                      : '$watts W · $percent % deiner FTP, nur diese Fahrt',
                  key: const ValueKey('quads:fahrt-ftp'),
                  style: AppText.footnote(context).copyWith(color: AppColors.muted(context)),
                ),
              ],
            ),
          ),
          const SizedBox(width: LiquidSpacing.s),
          IconButton(
            key: const ValueKey('quads:fahrt-ftp-weniger'),
            tooltip: 'FTP für diese Fahrt ${RideFtp.step} % senken',
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: percent > RideFtp.minimum ? () => change(-RideFtp.step) : null,
          ),
          IconButton(
            key: const ValueKey('quads:fahrt-ftp-mehr'),
            tooltip: 'FTP für diese Fahrt ${RideFtp.step} % erhöhen',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: percent < RideFtp.maximum ? () => change(RideFtp.step) : null,
          ),
        ],
      ),
    );
  }
}
