import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Eigene Quelle in der Liste: Kurzbeleg, Kernaussage, Themen, Link.
class UserSourceRow extends StatelessWidget {
  const UserSourceRow({super.key, required this.source});

  final UserSource source;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final topics = source.topics.toList()..sort((a, b) => a.rawValue.compareTo(b.rawValue));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(source.citation, style: text.titleSmall)),
              Text(
                tr('Eigene Quelle'),
                style: text.labelSmall?.copyWith(color: AppPalette.purple, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          Text(source.statement, style: text.bodySmall),
          Text(
            topics.map((topic) => topic.label).join(' · '),
            style: text.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          if (source.url case final url?)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
              onPressed: () => launchUrl(url),
              child: Text(source.reference, style: text.labelSmall),
            ),
        ],
      ),
    );
  }
}

/// Eigene wissenschaftliche Quellen: Kurzbeleg, DOI/PMID/Link, Kernaussage und Themen. Die KI bekommt sie bei passenden
/// Aufgaben als zusätzliche belegte Regeln; die Entscheidungen der App ändern sie nicht.
class UserSourcesScreen extends ConsumerWidget {
  const UserSourcesScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, UserSource source) async {
    final saved = await Navigator.of(context)
        .push<UserSource>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => UserSourceEditor(source: source)));
    if (saved == null) return;
    final settings = ref.read(coachSettingsProvider);
    final list = [...settings.userSources];
    final index = list.indexWhere((item) => item.id == saved.id);
    if (index >= 0) {
      list[index] = saved;
    } else {
      list.add(saved);
    }
    settings.userSources = list;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    final sources = settings.userSources;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Eigene Quellen'))),
      body: ListView(
        children: [
          FormSection(
            footer: tr(
              'Gemini Flash bekommt passende Quellen bei Coach-Notiz, Gym-Tipps, KI-Trainingsplan, '
              'Ernährungsauswertung, Rezeptideen und im Chat zusätzlich zu den Regeln der App (höchstens '
              '{0} je Anfrage) und darf sie zitieren. Tagesampel, Ziele, Gewichtssteigerung '
              'und Schutzgrenzen bleiben bei den geprüften Regeln der App. Am besten Übersichtsarbeiten oder '
              'Meta-Analysen eintragen.',
              [UserSources.maxPerRequest],
            ),
            children: [
              if (sources.isEmpty) ListTile(title: Text(tr('Noch keine eigenen Quellen.'))),
              for (final source in sources)
                Dismissible(
                  key: ValueKey(source.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: AppColors.of(context).alert,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    child: const Icon(Icons.delete, color: AppPalette.onColor),
                  ),
                  onDismissed: (_) => settings.userSources = sources.where((item) => item.id != source.id).toList(),
                  child: InkWell(
                    onTap: () => _edit(context, ref, source),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: UserSourceRow(source: source),
                    ),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(tr('Quelle hinzufügen')),
                onTap: () => _edit(context, ref, UserSource(citation: '', statement: '')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class UserSourceEditor extends StatefulWidget {
  const UserSourceEditor({super.key, required this.source});

  final UserSource source;

  @override
  State<UserSourceEditor> createState() => _UserSourceEditorState();
}

class _UserSourceEditorState extends State<UserSourceEditor> {
  late final _citation = TextEditingController(text: widget.source.citation);
  late final _reference = TextEditingController(text: widget.source.reference);
  late final _statement = TextEditingController(text: widget.source.statement);
  late final Set<UserSourceTopic> _topics = {...widget.source.topics};

  UserSource get _draft => UserSource(
    id: widget.source.id,
    citation: _citation.text,
    reference: _reference.text,
    statement: _statement.text,
    topics: _topics,
  );

  @override
  void initState() {
    super.initState();
    for (final controller in [_citation, _reference, _statement]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _citation.dispose();
    _reference.dispose();
    _statement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Eigene Quelle')),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
        actions: [
          TextButton(
            onPressed: !draft.isValid || _topics.isEmpty
                ? null
                : () {
                    final statement = draft.statement;
                    draft.statement = statement.runes.length > UserSources.maxStatementLength
                        ? String.fromCharCodes(statement.runes.take(UserSources.maxStatementLength))
                        : statement;
                    Navigator.of(context).pop(draft);
                  },
            child: CompactText(tr('Sichern')),
          ),
        ],
      ),
      body: ListView(
        children: [
          FormSection(
            header: tr('Quelle'),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _citation,
                  decoration: InputDecoration(hintText: tr('Kurzbeleg, z. B. Schoenfeld et al. 2017')),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _reference,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  decoration: InputDecoration(hintText: tr('DOI, PMID oder Link')),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Kernaussage'),
            footer: tr(
              'In eigenen Worten und so konkret wie möglich, höchstens {0} Zeichen. '
              'Diese Aussage bekommt die KI.',
              [UserSources.maxStatementLength],
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _statement,
                  minLines: 3,
                  maxLines: 8,
                  decoration: InputDecoration(hintText: tr('Was sagt die Studie?')),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Themen'),
            children: [
              for (final topic in UserSourceTopic.values)
                SwitchListTile.adaptive(
                  title: Text(topic.label),
                  value: _topics.contains(topic),
                  onChanged: (on) => setState(() => on ? _topics.add(topic) : _topics.remove(topic)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
