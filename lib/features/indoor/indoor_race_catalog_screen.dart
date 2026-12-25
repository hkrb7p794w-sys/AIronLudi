import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/trainer/indoor_route_store.dart';
import '../../ui/components.dart';
import '../../ui/state_views.dart';
import 'indoor_providers.dart';
import 'indoor_route_views.dart';
import 'indoor_shared_routes.dart';

/// Zeilen eines Rennens: das Rennen selbst und, falls es eine gibt, die Trainingsrunde des Veranstalters. Ist die
/// Strecke schon gespeichert ([saved]), steht sie statt der Links da: Länge und Höhenmeter, Tippen öffnet sie. Hat
/// jemand mit Konto sie geteilt ([shared]), lädt Tippen diese.
List<Widget> raceCourseRows(
  RaceCourse course, {
  required VoidCallback? onTap,
  required ValueChanged<Uri> onOpen,
  SavedIndoorRoute? saved,
  SharedRoute? shared,
  required String Function(double length, double gain) time,
  bool busy = false,
}) => [
  ListTile(
    key: ValueKey('quads:rennen:${course.id}'),
    enabled: onTap != null,
    leading: const Icon(Icons.emoji_events_outlined),
    title: Text(course.label),
    subtitle: Text(switch ((saved, shared)) {
      (final saved?, _) => [
        course.distanceClass,
        tr('Strecke gespeichert'),
        routeFacts(length: saved.length, gain: saved.elevationGain, isLoop: saved.isLoop),
        time(saved.length, saved.elevationGain),
      ].join(' · '),
      (null, final shared?) => [
        course.distanceClass,
        tr('Strecke {0}', [sharedByLabel(shared)]),
        routeFacts(length: shared.length, gain: shared.elevationGain, isLoop: shared.isLoop),
        time(shared.length, shared.elevationGain),
      ].join(' · '),
      _ => [course.distanceClass, course.location, ?course.note].join(' · '),
    }),
    trailing: busy
        ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
        : saved != null
        ? const DisclosureChevron()
        : Icon(
            course.download != null || shared != null ? Icons.download : Icons.open_in_new,
            semanticLabel: course.download != null || shared != null ? tr('Laden') : tr('Seite öffnen'),
          ),
    onTap: onTap,
  ),
  if (course.trainingLap case final lap? when saved == null)
    ListTile(
      key: ValueKey('quads:training:${course.id}'),
      leading: const Icon(Icons.loop),
      title: Text(tr('Trainingsrunde {0}', [course.label])),
      trailing: Icon(Icons.open_in_new, semanticLabel: tr('Seite öffnen')),
      onTap: () => onOpen(Uri.parse(lap)),
    ),
];

/// AIronQuads › Strecken › Alle Rennen: Ironman, Ironman 70.3, Challenge und Radrennen mit Suche, Filter und Gruppen
/// (Triathlons nach Region).
/// Gibt das gewählte Rennen zurück (`Navigator.pop` mit [RaceCourse]); die Strecken-Seite öffnet dann die gespeicherte
/// Strecke, lädt die Datei oder öffnet die Seite mit der Radstrecke (Veranstalter, Ride with GPS oder Websuche).
class IndoorRaceCatalogScreen extends ConsumerStatefulWidget {
  const IndoorRaceCatalogScreen({super.key, required this.openUrl, this.filter = RaceFilter.all});

  /// Öffnet eine Seite im Browser (Trainingsrunde, Websuche).
  final ValueChanged<Uri> openUrl;

  /// Filter beim Öffnen.
  final RaceFilter filter;

  @override
  ConsumerState<IndoorRaceCatalogScreen> createState() => _IndoorRaceCatalogScreenState();
}

class _IndoorRaceCatalogScreenState extends ConsumerState<IndoorRaceCatalogScreen> {
  final _search = TextEditingController();
  late var _filter = widget.filter;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Websuche nach der Radstrecke eines Rennens, das nicht im Katalog steht.
  void _searchWeb() {
    final text = _search.text.trim();
    widget.openUrl(RaceCourses.webSearch(text.isEmpty ? 'Triathlon Bike Course GPX' : '$text Bike Course GPX'));
  }

  @override
  Widget build(BuildContext context) {
    final time = ref.watch(routeTimeProvider);
    final results = RaceCourses.search(_search.text, filter: _filter);
    final saved = IndoorRouteStore.byCourse(ref.watch(indoorRoutesProvider).value ?? const []);
    final shared = SharedRoute.byCourse(ref.watch(sharedRoutesProvider).value ?? const []);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Alle Rennen')),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const ValueKey('quads:rennen-suche'),
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: tr('Rennen, Ort oder Land'),
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              spacing: 8,
              children: [
                for (final filter in RaceFilter.values)
                  ChoiceChip(
                    key: ValueKey('quads:filter:${filter.name}'),
                    label: Text(filter.label),
                    selected: _filter == filter,
                    onSelected: (_) => setState(() => _filter = filter),
                  ),
              ],
            ),
          ),
          if (results.isEmpty)
            FormSection(
              children: [
                EmptyNotice(
                  text: tr('Kein Rennen gefunden.'),
                  action: tr('Im Web nach der Radstrecke suchen'),
                  icon: Icons.travel_explore,
                  onAction: _searchWeb,
                ),
              ],
            ),
          for (final group in RaceCourses.groups)
            if (results.where((course) => course.group == group).toList() case final inGroup when inGroup.isNotEmpty)
              FormSection(
                header: '$group (${inGroup.length})',
                children: [
                  for (final course in inGroup)
                    ...raceCourseRows(
                      course,
                      saved: saved[course.id],
                      shared: shared[course.id],
                      onTap: () => Navigator.of(context).pop(course),
                      onOpen: widget.openUrl,
                      time: time,
                    ),
                ],
              ),
          if (results.isNotEmpty)
            FormSection(
              footer: tr(
                'Hat jemand mit AIronLudi-Konto die Strecke schon geteilt, lädt die App sie direkt, ebenso die Etappen '
                'der Tour de France, Mallorca 312 und Challenge Roth. Sonst öffnen '
                'die meisten Rennen ihre Radstrecke bei Ride with GPS (mit kostenlosem Konto als GPX exportieren), '
                'die übrigen die Seite des Veranstalters oder die Suche danach. Die Datei antippen oder mit „Teilen '
                '› AIronLudi“ öffnen – sie wird unter dem Namen des Rennens gespeichert und für alle geteilt. '
                'Danach öffnet das Rennen die gespeicherte Strecke.',
              ),
              children: [
                ListTile(
                  key: const ValueKey('quads:rennen-websuche'),
                  leading: const Icon(Icons.travel_explore),
                  title: Text(tr('Rennen nicht dabei?')),
                  subtitle: Text(tr('Im Web nach der Radstrecke suchen')),
                  trailing: Icon(Icons.open_in_new, semanticLabel: tr('Seite öffnen')),
                  onTap: _searchWeb,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
