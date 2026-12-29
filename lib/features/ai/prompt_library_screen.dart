import 'dart:async';

import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/share_origin.dart';
import 'coach_exchange.dart';
import 'external_chat_section.dart';

/// Prompt-Bibliothek für externe KI: fertige Vorlagen und eigene Prompts. Jeder Prompt wird mit Zeitraum, Ziel und den
/// passenden Daten ergänzt und lässt sich kopieren oder als Datei teilen (Port von `PromptLibraryView`).
class PromptLibraryScreen extends ConsumerWidget {
  const PromptLibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(coachSettingsProvider);
    void open(PromptTemplate template) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PromptDetailScreen(template: template)));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Prompt-Bibliothek'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Vorlagen'),
            footer: tr(
              'Jede Vorlage hängt die passenden Daten und Arbeitsregeln an: nur aus den Daten, Lücken benennen.',
            ),
            children: [
              for (final template in PromptLibrary.builtIn)
                ListTile(title: Text(template.label), trailing: const DisclosureChevron(), onTap: () => open(template)),
            ],
          ),
          FormSection(
            header: tr('Eigene Prompts'),
            children: [
              for (final template in settings.customPrompts)
                ListTile(
                  title: Text(template.label),
                  onTap: () => open(template),
                  trailing: IconButton(
                    tooltip: tr('Löschen'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => settings.customPrompts = [
                      for (final item in settings.customPrompts)
                        if (item.id != template.id) item,
                    ],
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(tr('Neuer Prompt')),
                textColor: Theme.of(context).colorScheme.primary,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => PromptEditor(
                      template: PromptTemplate(
                        title: '',
                        text: '',
                        categories: const [ExportCategory.gym, ExportCategory.endurance],
                        days: 30,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ein Prompt mit Vorschau, Zeitraum, Datenauswahl und Format (Port von `PromptDetailView`).
class PromptDetailScreen extends ConsumerStatefulWidget {
  const PromptDetailScreen({super.key, required this.template});

  final PromptTemplate template;

  @override
  ConsumerState<PromptDetailScreen> createState() => _PromptDetailScreenState();
}

class _PromptDetailScreenState extends ConsumerState<PromptDetailScreen> {
  late final ExportRange _range = () {
    final days = widget.template.days;
    final preset = CoachExport.presets.any((preset) => preset.days == days);
    return preset
        ? ExportRange(presetDays: days)
        : ExportRange(presetDays: null, from: CalendarDay.today().adding(-(days - 1)));
  }();
  late final Set<ExportCategory> _categories = {...widget.template.categories};
  ExportFormat _format = ExportFormat.markdown;
  bool _copied = false;
  CoachExportInput? _input;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final input = await loadExportInput(ref);
      if (mounted) setState(() => _input = input);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  PromptTemplate get _current => ref
      .read(coachSettingsProvider)
      .customPrompts
      .firstWhere((item) => item.id == widget.template.id, orElse: () => widget.template);

  /// Der Prompt mit den gewählten Daten.
  PromptTemplate get _selected {
    final current = _current;
    return PromptTemplate(
      id: current.id,
      title: current.label,
      text: current.text,
      categories: [
        for (final category in ExportCategory.values)
          if (_categories.contains(category)) category,
      ],
      days: current.days,
      isCustom: current.isCustom,
    );
  }

  void _reset() => setState(() => _copied = false);

  String _composed(CoachExportInput input) =>
      PromptLibrary.compose(_selected, input: input, from: _range.start, to: _range.end, format: _format);

  void _edit(PromptTemplate template) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => PromptEditor(template: template)));

  @override
  Widget build(BuildContext context) {
    ref.watch(coachSettingsProvider);
    final current = _current;
    final prompt = _selected;
    final input = _input;
    final counts = input == null
        ? const <ExportCategory, int>{}
        : DataExport.counts(input, from: _range.start, to: _range.end);
    final empty = [
      for (final category in prompt.categories)
        if ((counts[category] ?? 0) == 0) category.label,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(current.label)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_failed) ExportLoadError(onRetry: () => unawaited(_load())),
          FormSection(
            header: tr('Prompt'),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  PromptLibrary.filled(
                    prompt,
                    profile: ref.read(coachSettingsProvider).coachingProfile,
                    from: _range.start,
                    to: _range.end,
                  ),
                ),
              ),
            ],
          ),
          ExportRangeSection(range: _range, onChanged: _reset),
          FormSection(
            header: tr('Angehängte Daten'),
            footer: input != null && empty.isNotEmpty
                ? tr('Ohne Daten im Zeitraum: {0}. Die KI soll das als fehlend behandeln.', [empty.join(', ')])
                : null,
            children: [
              for (final category in ExportCategory.values)
                SwitchListTile.adaptive(
                  title: Text(_failed ? category.label : '${category.label} (${counts[category] ?? 0})'),
                  value: _categories.contains(category),
                  onChanged: (on) {
                    on ? _categories.add(category) : _categories.remove(category);
                    _reset();
                  },
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ExportFormat>(
                    segments: [
                      ButtonSegment(value: ExportFormat.markdown, label: SegmentLabel(tr('Markdown'))),
                      ButtonSegment(value: ExportFormat.json, label: SegmentLabel('JSON')),
                    ],
                    selected: {_format},
                    showSelectedIcon: false,
                    onSelectionChanged: (selection) {
                      _format = selection.first;
                      _reset();
                    },
                  ),
                ),
              ),
            ],
          ),
          ExternalChatSection(
            compose: () => input == null
                ? null
                : PromptLibrary.compose(
                    prompt,
                    input: input,
                    from: _range.start,
                    to: _range.end,
                    format: _format,
                    withImportFormat: true,
                  ),
          ),
          FormSection(
            header: tr('Selbst einfügen'),
            footer: tr('In ChatGPT, Gemini, Claude oder ein lokales Modell einfügen. Enthält Gesundheitsdaten.'),
            children: [
              ListTile(
                enabled: input != null,
                leading: Icon(_copied ? Icons.check : Icons.copy),
                title: Text(_copied ? tr('Kopiert') : tr('Prompt mit Daten kopieren')),
                onTap: input == null
                    ? null
                    : () async {
                        await Clipboard.setData(ClipboardData(text: _composed(input)));
                        if (mounted) setState(() => _copied = true);
                      },
              ),
              ListTile(
                enabled: input != null,
                leading: const Icon(Icons.ios_share),
                title: Text(tr('Als Datei teilen')),
                onTap: input == null
                    ? null
                    : () async {
                        final id = prompt.id.length > 12 ? prompt.id.substring(0, 12) : prompt.id;
                        final files = await writeExportFiles([
                          ExportFile(name: '${AppTerms.filePrefix}-Prompt-$id.md', content: _composed(input)),
                        ]);
                        await SharePlus.instance.share(ShareParams(sharePositionOrigin: shareOrigin(), files: files));
                      },
              ),
            ],
          ),
          FormSection(
            children: [
              if (current.isCustom)
                ListTile(leading: const Icon(Icons.edit), title: Text(tr('Bearbeiten')), onTap: () => _edit(current))
              else
                ListTile(
                  leading: const Icon(Icons.edit_note),
                  title: Text(tr('Als eigenen Prompt speichern')),
                  onTap: () => _edit(
                    PromptTemplate(
                      title: tr('{0} (eigen)', [current.label]),
                      text: current.shownText,
                      categories: prompt.categories,
                      days: current.days,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Eigenen Prompt anlegen oder ändern (Port von `PromptEditor`).
class PromptEditor extends ConsumerStatefulWidget {
  const PromptEditor({super.key, required this.template});

  final PromptTemplate template;

  @override
  ConsumerState<PromptEditor> createState() => _PromptEditorState();
}

class _PromptEditorState extends ConsumerState<PromptEditor> {
  late final _title = TextEditingController(text: widget.template.label)..addListener(() => setState(() {}));
  late final _text = TextEditingController(text: widget.template.shownText)..addListener(() => setState(() {}));
  late final Set<ExportCategory> _categories = {...widget.template.categories};
  late int _days = widget.template.days;

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final settings = ref.read(coachSettingsProvider);
    final saved = PromptTemplate(
      id: widget.template.id,
      title: _title.text.trim(),
      text: _text.text,
      categories: [
        for (final category in ExportCategory.values)
          if (_categories.contains(category)) category,
      ],
      days: _days,
    );
    final list = [...settings.customPrompts];
    final index = list.indexWhere((item) => item.id == saved.id);
    if (index >= 0) {
      list[index] = saved;
    } else {
      list.add(saved);
    }
    settings.customPrompts = list;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _title.text.trim().isNotEmpty && _text.text.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(_title.text.isEmpty ? tr('Neuer Prompt') : _title.text),
        leading: BarTextButton(tr('Abbrechen'), onPressed: () => Navigator.of(context).pop()),
        leadingWidth: 100,
        actions: [TextButton(onPressed: canSave ? _save : null, child: CompactText(tr('Sichern')))],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            header: tr('Titel'),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _title,
                  decoration: InputDecoration(hintText: tr('z. B. Laufanalyse vor dem Wettkampf')),
                ),
              ),
            ],
          ),
          FormSection(
            header: tr('Prompt'),
            footer: tr('Platzhalter: {zeitraum}, {tage}, {ziel}, {sportarten} – die App setzt sie ein.'),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(controller: _text, minLines: 6, maxLines: 16, decoration: appFieldDecoration(context)),
              ),
            ],
          ),
          FormSection(
            header: tr('Daten'),
            children: [
              for (final category in ExportCategory.values)
                SwitchListTile.adaptive(
                  title: Text(category.label),
                  value: _categories.contains(category),
                  onChanged: (on) => setState(() => on ? _categories.add(category) : _categories.remove(category)),
                ),
              ListTile(
                title: Text(tr('Zeitraum: {0} Tage', [_days])),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: tr('Weniger'),
                      icon: const Icon(Icons.remove),
                      onPressed: _days > 7 ? () => setState(() => _days = (_days - 7).clamp(7, 365)) : null,
                    ),
                    IconButton(
                      tooltip: tr('Mehr'),
                      icon: const Icon(Icons.add),
                      onPressed: _days < 365 ? () => setState(() => _days = (_days + 7).clamp(7, 365)) : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
