import 'package:coach_core/coach_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/providers.dart';
import '../../ui/components.dart';
import '../../ui/tokens.dart';

/// Schuh, Rad oder Teil anlegen und ändern.
class GearEditScreen extends ConsumerStatefulWidget {
  const GearEditScreen({super.key, required this.kind, this.item, this.bikeID});

  final GearKind kind;

  /// `null` = neu anlegen.
  final GearItem? item;
  final String? bikeID;

  @override
  ConsumerState<GearEditScreen> createState() => _GearEditScreenState();
}

class _GearEditScreenState extends ConsumerState<GearEditScreen> {
  GearKind get _kind => widget.kind;
  GearItem? get _item => widget.item;

  late final _name = TextEditingController(text: _item?.name ?? (_kind.isPart ? _kind.label : ''));
  late final _before = TextEditingController(text: _number(_item?.startKilometers ?? 0));
  late final _limit = TextEditingController(
    text: _number(_item == null ? _kind.limit?.toDouble() : _item!.limitKilometers),
  );
  late CalendarDay _start = _item?.start ?? CalendarDay.today();
  late CalendarDay? _end = _item?.end;
  late bool _isDefault =
      _item?.isDefault ??
      (!_kind.isPart && !ref.read(coachSettingsProvider).gear.items.any((item) => item.kind == _kind && item.isActive));
  late bool _indoor = _item?.indoor ?? _kind.indoor;

  static String _number(double? value) => value == null ? '' : GermanFormat.number(value);

  @override
  void initState() {
    super.initState();
    for (final controller in [_name, _before, _limit]) {
      controller.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final controller in [_name, _before, _limit]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? get _beforeValue => _before.text.trim().isEmpty ? 0 : parseNumber(_before.text);
  bool get _limitValid => _limit.text.trim().isEmpty || (parseNumber(_limit.text) ?? 0) > 0;
  bool get _valid => _name.text.trim().isNotEmpty && (_beforeValue ?? -1) >= 0 && _limitValid;

  void _store(GearLibrary Function(GearLibrary gear) change) {
    final settings = ref.read(coachSettingsProvider);
    settings.gear = change(settings.gear);
    Navigator.of(context).pop();
  }

  void _save() {
    final item = GearItem(
      id: _item?.id ?? newUuid(),
      kind: _kind,
      name: _name.text.trim(),
      start: _start,
      end: _end,
      startKilometers: _beforeValue ?? 0,
      limitKilometers: parseNumber(_limit.text),
      bikeID: widget.bikeID,
      isDefault: _isDefault,
      indoor: _indoor,
    );
    _store((gear) => gear.saving(item));
  }

  Future<void> _pickStart() async {
    final today = CalendarDay.today();
    final day = await showDatePicker(
      context: context,
      initialDate: DateTime(_start.year, _start.month, _start.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year, today.month, today.day),
    );
    if (day != null && mounted) setState(() => _start = CalendarDay.fromDate(day));
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Abbrechen')),
            TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _replace(GearItem item) async {
    final yes = await _confirm(
      '„${item.name}“ gewechselt?',
      'Das bisherige wird abgelegt. Ab heute zählt ein neues mit 0 km und derselben Grenze.',
      'Gewechselt',
    );
    if (yes && mounted) _store((gear) => gear.replacing(item.id, day: CalendarDay.today()));
  }

  Future<void> _delete(GearItem item) async {
    final yes = await _confirm(
      '„${item.name}“ löschen?',
      item.kind == GearKind.bike
          ? 'Auch seine Teile werden gelöscht. Deine Fahrten bleiben.'
          : 'Deine Aktivitäten bleiben.',
      'Löschen',
    );
    if (yes && mounted) _store((gear) => gear.deleting(item.id));
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return Scaffold(
      appBar: AppBar(
        title: Text(item == null ? '${_kind.label} hinzufügen' : _kind.label),
        actions: [
          TextButton(
            key: const ValueKey('material:sichern'),
            onPressed: _valid ? _save : null,
            child: const Text('Sichern'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer:
                'Die App zählt alle Kilometer ab dem Datum. Was vorher schon gefahren oder gelaufen war, trägst du '
                'hier ein.',
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  key: const ValueKey('material:name'),
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  textCapitalization: TextCapitalization.sentences,
                ),
              ),
              ListTile(
                title: const Text('Im Einsatz seit'),
                subtitle: Text(GermanFormat.date(_start)),
                trailing: const DisclosureChevron(),
                onTap: _pickStart,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  key: const ValueKey('material:vorher'),
                  controller: _before,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Vorher schon gelaufen/gefahren', suffixText: 'km'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  key: const ValueKey('material:grenze'),
                  controller: _limit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Wechseln nach',
                    hintText: 'ohne Hinweis',
                    suffixText: 'km',
                  ),
                ),
              ),
            ],
          ),
          FormSection(
            children: [
              if (!_kind.isPart)
                SwitchListTile.adaptive(
                  title: const Text('Standard'),
                  subtitle: Text(
                    _kind == GearKind.shoes
                        ? 'Zählt für alle Läufe, denen du keinen anderen Schuh gibst'
                        : 'Zählt für alle Fahrten, denen du kein anderes Rad gibst',
                  ),
                  value: _isDefault,
                  onChanged: (on) => setState(() => _isDefault = on),
                ),
              SwitchListTile.adaptive(
                title: Text(_kind == GearKind.shoes ? 'Auch auf dem Laufband' : 'Auch auf dem Trainer'),
                subtitle: const Text('Aus: Einheiten drinnen zählen nicht mit'),
                value: _indoor,
                onChanged: (on) => setState(() => _indoor = on),
              ),
            ],
          ),
          if (item != null)
            FormSection(
              children: [
                if (item.isActive && item.kind != GearKind.bike)
                  ListTile(
                    key: const ValueKey('material:gewechselt'),
                    leading: const Icon(Icons.autorenew),
                    title: const Text('Gewechselt'),
                    subtitle: const Text('Ablegen und mit einem neuen bei 0 km beginnen'),
                    onTap: () => _replace(item),
                  ),
                ListTile(
                  leading: Icon(_end == null ? Icons.inventory_2_outlined : Icons.unarchive_outlined),
                  title: Text(_end == null ? 'Ablegen' : 'Wieder verwenden'),
                  subtitle: _end == null ? const Text('Zählt ab morgen nicht mehr') : null,
                  onTap: () {
                    _end = _end == null ? CalendarDay.today() : null;
                    _valid ? _save() : setState(() {});
                  },
                ),
                ListTile(
                  leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                  title: Text('Löschen', style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: () => _delete(item),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
