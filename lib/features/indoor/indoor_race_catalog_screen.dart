import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';

import '../../ui/components.dart';
import '../../ui/state_views.dart';

/// Zeilen eines Rennens: das Rennen selbst und, falls es eine gibt, die Trainingsrunde des Veranstalters.
List<Widget> raceCourseRows(
  RaceCourse course, {
  required VoidCallback? onTap,
  required ValueChanged<Uri> onOpen,
  bool busy = false,
}) => [
  ListTile(
    key: ValueKey('squads:rennen:${course.id}'),
    enabled: onTap != null,
    leading: const Icon(Icons.emoji_events_outlined),
    title: Text(course.name),
    subtitle: Text([course.distanceClass, course.location, ?course.note].join(' · ')),
    trailing: busy
        ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
        : Icon(
            course.download != null ? Icons.download : Icons.open_in_new,
            semanticLabel: course.download != null ? 'Laden' : 'Seite öffnen',
          ),
    onTap: onTap,
  ),
  if (course.trainingLap case final lap?)
    ListTile(
      key: ValueKey('squads:training:${course.id}'),
      leading: const Icon(Icons.loop),
      title: Text('Trainingsrunde ${course.name}'),
      trailing: const Icon(Icons.open_in_new, semanticLabel: 'Seite öffnen'),
      onTap: () => onOpen(Uri.parse(lap)),
    ),
];

/// AIronSquads › Strecken › Alle Rennen: Ironman, Ironman 70.3 und Challenge mit Suche, Filter und Gruppen nach Region.
/// Gibt das gewählte Rennen zurück (`Navigator.pop` mit [RaceCourse]); die Strecken-Seite lädt dann die Datei oder
/// öffnet die Seite mit der Radstrecke.
class IndoorRaceCatalogScreen extends StatefulWidget {
  const IndoorRaceCatalogScreen({super.key, required this.openUrl});

  /// Öffnet eine Seite im Browser (Trainingsrunde, Websuche).
  final ValueChanged<Uri> openUrl;

  @override
  State<IndoorRaceCatalogScreen> createState() => _IndoorRaceCatalogScreenState();
}

class _IndoorRaceCatalogScreenState extends State<IndoorRaceCatalogScreen> {
  final _search = TextEditingController();
  var _filter = RaceFilter.all;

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
    final results = RaceCourses.search(_search.text, filter: _filter);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alle Rennen'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const ValueKey('squads:rennen-suche'),
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Rennen, Ort oder Land',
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
                    key: ValueKey('squads:filter:${filter.name}'),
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
                  text: 'Kein Rennen gefunden.',
                  action: 'Im Web nach der Radstrecke suchen',
                  icon: Icons.travel_explore,
                  onAction: _searchWeb,
                ),
              ],
            ),
          for (final region in RaceRegion.values)
            if (results.where((course) => course.region == region).toList() case final inRegion
                when inRegion.isNotEmpty)
              FormSection(
                header: '${region.label} (${inRegion.length})',
                children: [
                  for (final course in inRegion)
                    ...raceCourseRows(course, onTap: () => Navigator.of(context).pop(course), onOpen: widget.openUrl),
                ],
              ),
          if (results.isNotEmpty)
            FormSection(
              footer:
                  'Wo der Veranstalter keine Datei anbietet, öffnet sich die Suche nach der Radstrecke: GPX dort '
                  'laden und antippen (oder „Teilen › AIronLudi“) – sie wird dann unter dem Namen des Rennens '
                  'gespeichert.',
              children: [
                ListTile(
                  key: const ValueKey('squads:rennen-websuche'),
                  leading: const Icon(Icons.travel_explore),
                  title: const Text('Rennen nicht dabei?'),
                  subtitle: const Text('Im Web nach der Radstrecke suchen'),
                  trailing: const Icon(Icons.open_in_new, semanticLabel: 'Seite öffnen'),
                  onTap: _searchWeb,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
