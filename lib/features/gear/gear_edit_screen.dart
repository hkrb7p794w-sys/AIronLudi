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

  static String _number(double? value) => value == null ? '' : GermanFormat.plain(Units.fromKilometers(value));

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

  static double? _kilometers(TextEditingController field) => switch (parseNumber(field.text)) {
    final value? => Units.toKilometers(value),
    null => null,
  };

  double? get _beforeValue => _before.text.trim().isEmpty ? 0 : _kilometers(_before);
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
      limitKilometers: _kilometers(_limit),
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
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(tr('Abbrechen'))),
            TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _replace(GearItem item) async {
    final yes = await _confirm(
      tr('„{0}“ gewechselt?', [item.name]),
      tr('Das bisherige wird abgelegt. Ab heute zählt ein neues mit 0 km und derselben Grenze.'),
      tr('Gewechselt'),
    );
    if (yes && mounted) _store((gear) => gear.replacing(item.id, day: CalendarDay.today()));
  }

  Future<void> _delete(GearItem item) async {
    final yes = await _confirm(
      tr('„{0}“ löschen?', [item.name]),
      item.kind == GearKind.bike
          ? tr('Auch seine Teile werden gelöscht. Deine Fahrten bleiben.')
          : tr('Deine Aktivitäten bleiben.'),
      tr('Löschen'),
    );
    if (yes && mounted) _store((gear) => gear.deleting(item.id));
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return Scaffold(
      appBar: AppBar(
        title: Text(item == null ? tr('{0} hinzufügen', [_kind.label]) : _kind.label),
        actions: [
          TextButton(
            key: const ValueKey('material:sichern'),
            onPressed: _valid ? _save : null,
            child: CompactText(tr('Sichern')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          FormSection(
            footer: tr(
              'Die App zählt alle Kilometer ab dem Datum. Was vorher schon gefahren oder gelaufen war, trägst du '
              'hier ein.',
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  key: const ValueKey('material:name'),
                  controller: _name,
                  decoration: InputDecoration(labelText: tr('Name')),
                  textCapitalization: TextCapitalization.sentences,
                ),
              ),
              ListTile(
                title: Text(tr('Im Einsatz seit')),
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
                  decoration: InputDecoration(
                    labelText: tr('Vorher schon gelaufen/gefahren'),
                    suffixText: Units.distanceUnit,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  key: const ValueKey('material:grenze'),
                  controller: _limit,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: tr('Wechseln nach'),
                    hintText: tr('ohne Hinweis'),
                    suffixText: Units.distanceUnit,
                  ),
                ),
              ),
            ],
          ),
          FormSection(
            children: [
              if (!_kind.isPart)
                SwitchListTile.adaptive(
                  title: Text(tr('Standard')),
                  subtitle: Text(
                    _kind == GearKind.shoes
                        ? tr('Zählt für alle Läufe, denen du keinen anderen Schuh gibst')
                        : tr('Zählt für alle Fahrten, denen du kein anderes Rad gibst'),
                  ),
                  value: _isDefault,
                  onChanged: (on) => setState(() => _isDefault = on),
                ),
              SwitchListTile.adaptive(
                title: Text(_kind == GearKind.shoes ? tr('Auch auf dem Laufband') : tr('Auch auf dem Trainer')),
                subtitle: Text(tr('Aus: Einheiten drinnen zählen nicht mit')),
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
                    title: Text(tr('Gewechselt')),
                    subtitle: Text(tr('Ablegen und mit einem neuen bei 0 km beginnen')),
                    onTap: () => _replace(item),
                  ),
                ListTile(
                  leading: Icon(_end == null ? Icons.inventory_2_outlined : Icons.unarchive_outlined),
                  title: Text(_end == null ? tr('Ablegen') : tr('Wieder verwenden')),
                  subtitle: _end == null ? Text(tr('Zählt ab morgen nicht mehr')) : null,
                  onTap: () {
                    _end = _end == null ? CalendarDay.today() : null;
                    _valid ? _save() : setState(() {});
                  },
                ),
                ListTile(
                  leading: Icon(Icons.delete_outline, color: AppColors.of(context).alert),
                  title: Text(tr('Löschen'), style: TextStyle(color: AppColors.of(context).alert)),
                  onTap: () => _delete(item),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
