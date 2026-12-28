import 'package:flutter/widgets.dart';

EdgeInsets coveredInsets(GlobalKey area, {required GlobalKey above, required GlobalKey below}) {
  final areaBox = area.currentContext?.findRenderObject() as RenderBox?;
  if (areaBox == null || !areaBox.hasSize) return EdgeInsets.zero;
  Rect? rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: areaBox) & box.size;
  }

  return EdgeInsets.only(
    top: rectOf(above)?.bottom ?? 0,
    bottom: switch (rectOf(below)) {
      final rect? => areaBox.size.height - rect.top,
      null => 0,
    },
  );
}
