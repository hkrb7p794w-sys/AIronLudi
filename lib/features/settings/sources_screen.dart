import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/components.dart';

/// „Wissenschaftliche Quellen“ (nur Store, `AppEdition.showsSources`): Themen, dahinter je Empfehlung die Studien mit Link.
class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: CompactText(tr('Wissenschaftliche Quellen'))),
    body: ListView(
      children: [
        FormSection(
          footer: tr(
            'Auf diese Studien und Leitlinien stützen sich die Empfehlungen und Berechnungen der App. Wo Studien keinen genauen '
            'Wert nennen, nutzt die App vorsichtige Werte aus der Praxis. Die App ersetzt keinen ärztlichen Rat.',
          ),
          children: [
            for (final topic in SourceTopics.all)
              ListTile(
                title: Text(topic.label),
                subtitle: Text(topic.studyCount == 1 ? tr('1 Quelle') : tr('{0} Quellen', [topic.studyCount])),
                trailing: const DisclosureChevron(),
                onTap: () =>
                    Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => SourceTopicScreen(topic: topic))),
              ),
          ],
        ),
        const SizedBox(height: 24),
      ],
    ),
  );
}

/// Ein Thema: je Empfehlung die Studien; Antippen öffnet die Veröffentlichung.
class SourceTopicScreen extends StatelessWidget {
  const SourceTopicScreen({super.key, required this.topic});

  final SourceTopic topic;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: CompactText(topic.label)),
    body: ListView(
      children: [
        for (final (index, entry) in topic.entries.indexed)
          FormSection(
            header: entry.heading,
            footer: index == 0 ? tr('Tippen öffnet die Veröffentlichung im Browser.') : null,
            children: [
              for (final study in entry.studies)
                ListTile(
                  title: Text(study.citation),
                  subtitle: Text('${study.title} ${study.journal}'),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => unawaited(launchUrl(study.url, mode: LaunchMode.externalApplication)),
                ),
            ],
          ),
        const SizedBox(height: 24),
      ],
    ),
  );
}
