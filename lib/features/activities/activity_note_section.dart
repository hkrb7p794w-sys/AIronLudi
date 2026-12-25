import 'dart:async';

import 'package:coach_core/coach_core.dart' show tr;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';

/// Eigene Notiz zu einer Aktivität. Bleibt auf dem Gerät (und in der Sicherung) und wird nicht mitgeteilt.
class ActivityNoteSection extends ConsumerWidget {
  const ActivityNoteSection({super.key, required this.activityID});

  final int activityID;

  Future<void> _edit(BuildContext context, WidgetRef ref, String? note) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(note: note ?? ''),
    );
    if (text == null) return;
    ref.read(coachSettingsProvider).setActivityNote('$activityID', text);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.watch(coachSettingsProvider).activityNotes['$activityID'];
    return FormSection(
      children: [
        ListTile(
          key: const ValueKey('aktivitaet:notiz'),
          leading: const Icon(Icons.edit_note),
          title: Text(note ?? tr('Notiz hinzufügen')),
          subtitle: note == null ? null : Text(tr('Notiz · Antippen zum Ändern')),
          onTap: () => unawaited(_edit(context, ref, note)),
        ),
      ],
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.note});

  final String note;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _text = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('Notiz')),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: 3,
      maxLines: 8,
      maxLength: 1000,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(hintText: tr('Wie lief es? Wetter, Material, Beschwerden …')),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Abbrechen'))),
      if (widget.note.isNotEmpty)
        TextButton(onPressed: () => Navigator.of(context).pop(''), child: Text(tr('Löschen'))),
      TextButton(onPressed: () => Navigator.of(context).pop(_text.text), child: Text(tr('Sichern'))),
    ],
  );
}
