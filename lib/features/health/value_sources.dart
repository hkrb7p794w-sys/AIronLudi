import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/platform_names.dart';
import '../../ui/state_views.dart';
import '../settings/data_sources_screen.dart';

String get _sources =>
    AppTerms.pick(tr('von Garmin, WHOOP oder aus {0}', [healthStoreName]), tr('aus {0}', [healthStoreName]));

String get healthSourcesText => tr(
  'Noch keine Werte: Sie kommen {0}, wenn deine Uhr dort hineinschreibt; ohne Uhr kannst du Trainings aufzeichnen oder '
  'nachtragen und die HRV mit einem Pulsgurt messen.',
  [_sources],
);

String get nightSourcesText => tr('Werte der Nacht kommen {0}, wenn deine Uhr dort hineinschreibt.', [_sources]);

String get sleepSourcesText => tr(
  'Noch keine Schlafdaten von drei Nächten: Sie kommen {0}, wenn deine Uhr dort hineinschreibt; ohne Uhr kannst du nur '
  'Trainings aufzeichnen oder nachtragen und die HRV mit einem Pulsgurt messen.',
  [_sources],
);

String get trainingSourcesText => tr(
  'Noch keine Trainings für die Kurve: Sie kommen {0}, wenn deine Uhr dort hineinschreibt; ohne Uhr kannst du sie '
  'aufzeichnen, auch mit Pulsgurt, oder nachtragen.',
  [_sources],
);

class ConnectSourceNotice extends StatelessWidget {
  const ConnectSourceNotice({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => EmptyNotice(
    text: text,
    action: tr('Quelle verbinden'),
    icon: Icons.link,
    onAction: () =>
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DataSourcesScreen()))),
  );
}
