import 'dart:ui';

/// Ausgangspunkt für das Teilen-Menü: Auf dem iPad erscheint es als Sprechblase und braucht eine Stelle, sonst öffnet
/// es sich nicht. Ohne eigene Stelle die Mitte des Fensters.
Rect? shareOrigin() {
  final view = PlatformDispatcher.instance.implicitView;
  if (view == null || view.physicalSize.isEmpty) return null;
  return Rect.fromCenter(
    center: (view.physicalSize / view.devicePixelRatio).center(Offset.zero),
    width: 1,
    height: 1,
  );
}
