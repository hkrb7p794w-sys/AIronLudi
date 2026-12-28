import 'package:coach_core/coach_core.dart';

import '../../ui/platform_names.dart';

String get _connectedSources => AppTerms.pick(
  tr('Werte kommen von Garmin, WHOOP oder aus {0}, wenn deine Uhr dort hineinschreibt.', [healthStoreName]),
  tr('Werte kommen aus {0}, wenn deine Uhr dort hineinschreibt.', [healthStoreName]),
);

String get healthSourcesText =>
    '$_connectedSources '
    '${tr('Ohne Uhr: Trainings aufzeichnen oder nachtragen und die HRV mit einem Pulsgurt messen.')}';

String get sleepSourcesText =>
    '$_connectedSources '
    '${tr('Ohne Uhr misst die App keinen Schlaf. Trainings aufzeichnen oder nachtragen und die HRV mit einem Pulsgurt messen geht trotzdem.')}';

String get trainingSourcesText =>
    '$_connectedSources '
    '${tr('Ohne Uhr: Trainings aufzeichnen, auf Wunsch mit Pulsgurt, oder nachtragen.')}';
