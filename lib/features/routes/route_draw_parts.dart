part of 'route_draw_screen.dart';

class _DrawOverlay extends StatelessWidget {
  const _DrawOverlay({
    required this.tools,
    required this.hint,
    required this.routingSource,
    required this.mapButtons,
    required this.editBar,
    required this.values,
  });

  final Widget tools;
  final Widget hint;
  final String? routingSource;
  final List<Widget> mapButtons;
  final Widget? editBar;
  final Widget values;

  static const _roomyHeight = 480.0;
  static const _smallestHintHeight = 28.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final bottom = LiquidSpacing.page + MediaQuery.paddingOf(context).bottom;
      final tight = constraints.maxHeight - bottom < _roomyHeight;
      final large = MediaQuery.textScalerOf(context).scale(1) > 1.15;
      return Padding(
        padding: EdgeInsets.fromLTRB(10, 10, 10, bottom),
        child: Column(
          children: [
            tools,
            const SizedBox(height: 8),
            Expanded(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (context, room) => room.maxHeight < _smallestHintHeight
                      ? const SizedBox.shrink()
                      : Align(
                          alignment: Alignment.topCenter,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: room.maxWidth,
                              child: MediaQuery.withClampedTextScaling(
                                maxScaleFactor: 1.3,
                                child: LiquidSwitcher(child: hint),
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: LiquidSpacing.page - 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 10,
                children: [
                  MapControls(
                    routingSource: routingSource,
                    buttonAxis: tight && large ? Axis.horizontal : Axis.vertical,
                    buttons: tight && editBar != null ? const [] : mapButtons,
                  ),
                  ?editBar,
                  values,
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _ToolSwitch extends StatelessWidget {
  const _ToolSwitch({required this.tool, required this.onChanged});

  final DrawTool tool;
  final ValueChanged<DrawTool> onChanged;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: LiquidSurface(
      radius: LiquidRadii.pill,
      strong: true,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: SegmentedButton<DrawTool>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(shape: const StadiumBorder(), side: BorderSide.none),
          segments: [
            ButtonSegment(
              value: DrawTool.points,
              icon: Icon(Icons.touch_app_outlined),
              label: SegmentLabel(tr('Punkte')),
            ),
            ButtonSegment(value: DrawTool.freehand, icon: Icon(Icons.gesture), label: SegmentLabel(tr('Zeichnen'))),
          ],
          selected: {tool},
          onSelectionChanged: (selection) => onChanged(selection.single),
        ),
      ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: LiquidSurface(
      strong: true,
      shadow: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: AppText.footnote(context).copyWith(fontWeight: FontWeight.w500),
        ),
      ),
    ),
  );
}

/// Schwebende Glasleiste: Live-Werte und Werkzeuge.
class _TelemetryBar extends StatelessWidget {
  const _TelemetryBar({
    required this.distance,
    required this.ascent,
    required this.showsAscent,
    required this.duration,
    required this.pendingMeters,
    required this.busy,
    required this.surroundings,
    required this.followPaths,
    required this.showsFollow,
    required this.onToggleFollow,
    required this.onUndo,
    required this.onClose,
    required this.onReset,
    required this.onSave,
  });

  final double distance;
  final double? ascent;
  final bool showsAscent;
  final Duration duration;
  final double? pendingMeters;
  final bool busy;
  final String surroundings;

  /// Neue Abschnitte auf Wegen (sonst Luftlinie).
  final bool followPaths;
  final bool showsFollow;
  final VoidCallback? onToggleFollow;
  final VoidCallback? onUndo;
  final VoidCallback? onClose;
  final VoidCallback? onReset;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) => LiquidCard(
    strong: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Semantics(
          liveRegion: true,
          label: !showsAscent
              ? tr('Distanz {0}, Dauer {1}', [RouteFormat.distance(distance), RouteFormat.duration(duration)])
              : tr(
                  'Distanz {0}, '
                  '{1}, '
                  'Dauer {2}',
                  [
                    RouteFormat.distance(distance),
                    ascent == null ? tr('Höhe unbekannt') : tr('Anstieg {0}', [RouteFormat.elevation(ascent!)]),
                    RouteFormat.duration(duration),
                  ],
                ),
          excludeSemantics: true,
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: _Value(
                  value: RouteFormat.distance(distance),
                  label: pendingMeters == null
                      ? tr('Distanz')
                      : tr('+ {0} Entwurf', [RouteFormat.distance(pendingMeters!)]),
                ),
              ),
              if (showsAscent)
                Expanded(
                  child: _Value(value: ascent == null ? '–' : tr('↑ {0} hm', [ascent!.round()]), label: tr('Anstieg')),
                ),
              Expanded(
                child: _Value(value: RouteFormat.duration(duration), label: tr('geschätzt')),
              ),
              if (busy) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
            ],
          ),
        ),
        Text(surroundings, style: LiquidText.label(context), maxLines: 1, overflow: TextOverflow.ellipsis),
        LayoutBuilder(
          builder: (context, constraints) {
            final room = constraints.maxWidth - (showsFollow ? _toolCount : _toolCount - 1) * kMinInteractiveDimension;
            final label = textWidth(
              context,
              tr('Sichern'),
              Theme.of(context).textTheme.labelLarge,
              scaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
            );
            final showsIcon = label + _iconSpace + 2 * _buttonPadding <= room;
            return Row(
              children: [
                IconButton(tooltip: tr('Rückgängig'), onPressed: onUndo, icon: const Icon(Icons.undo)),
                IconButton(tooltip: tr('Rundweg schließen'), onPressed: onClose, icon: const Icon(Icons.loop)),
                IconButton(
                  tooltip: tr('Zurücksetzen'),
                  onPressed: onReset,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
                if (showsFollow)
                  IconButton(
                    tooltip: followPaths
                        ? tr('Nächste Punkte als Luftlinie verbinden')
                        : tr('Nächste Punkte wieder auf Wegen'),
                    isSelected: !followPaths,
                    onPressed: onToggleFollow,
                    icon: const Icon(Icons.straight),
                  ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: onSave,
                      style: showsIcon
                          ? null
                          : FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: _compactPadding)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          if (showsIcon) const Icon(Icons.bookmark_add_outlined, size: 18),
                          Flexible(child: CompactText(tr('Sichern'))),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ),
  );

  static const _toolCount = 4;
  static const _iconSpace = 24.0;
  static const _buttonPadding = 24.0;
  static const _compactPadding = 12.0;
}

class _Value extends StatelessWidget {
  const _Value({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(value, maxLines: 1, style: LiquidText.kpi(context, size: 20)),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, maxLines: 1, style: LiquidText.label(context)),
      ),
    ],
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.icon, this.selected = false});

  final Color color;
  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: selected ? AppPalette.amber : AppPalette.onColor, width: selected ? 3 : 2),
      boxShadow: const [BoxShadow(color: AppPalette.mapShadowStrong, blurRadius: 6, offset: Offset(0, 2))],
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Icon(icon, size: 16, color: AppPalette.onColor),
    ),
  );
}

/// Griff eines Wegpunkts (gewählt: größer, gelber Rand).
class _Handle extends StatelessWidget {
  const _Handle({required this.color, required this.selected});

  final Color color;
  final bool selected;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppPalette.onColor,
      shape: BoxShape.circle,
      border: Border.all(color: selected ? AppPalette.amber : color, width: selected ? 4 : 3),
      boxShadow: const [BoxShadow(color: AppPalette.mapShadowStrong, blurRadius: 4, offset: Offset(0, 1))],
    ),
  );
}

/// Werkzeuge für den gewählten Wegpunkt.
class _EditBar extends StatelessWidget {
  const _EditBar({
    required this.label,
    required this.moving,
    required this.direct,
    required this.onToggleDirect,
    required this.onMove,
    required this.onDelete,
    required this.onDone,
  });

  final String label;
  final bool moving;

  /// Abschnitt bis zu diesem Punkt als Luftlinie (`null` beim Start).
  final bool? direct;
  final VoidCallback? onToggleDirect;
  final VoidCallback? onMove;
  final VoidCallback? onDelete;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => LiquidSurface(
    radius: LiquidRadii.pill,
    strong: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 8, right: 4),
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          IconButton(
            tooltip: moving ? tr('Verschieben abbrechen') : tr('Punkt verschieben'),
            isSelected: moving,
            onPressed: onMove,
            icon: const Icon(Icons.open_with),
          ),
          if (direct != null)
            IconButton(
              tooltip: direct!
                  ? tr('Abschnitt bis hier wieder auf Wege legen')
                  : tr('Abschnitt bis hier als Luftlinie'),
              isSelected: direct,
              onPressed: onToggleDirect,
              icon: const Icon(Icons.straight),
            ),
          IconButton(tooltip: tr('Punkt löschen'), onPressed: onDelete, icon: const Icon(Icons.delete_outline)),
          IconButton(tooltip: tr('Fertig'), onPressed: onDone, icon: const Icon(Icons.check)),
        ],
      ),
    ),
  );
}
