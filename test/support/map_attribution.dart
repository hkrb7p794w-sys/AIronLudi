import 'package:aironludi/ui/liquid.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void expectReadableAttribution(WidgetTester tester) {
  final texts = find.textContaining('©').evaluate().toList();
  expect(texts, hasLength(1), reason: 'genau eine Quellenangabe');
  final text = texts.single;
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.byWidget(text.widget), matching: find.byType(RichText)),
  );
  expect(paragraph.didExceedMaxLines, isFalse, reason: 'abgeschnitten');
  final surface = tester.getRect(
    find.ancestor(of: find.byWidget(text.widget), matching: find.byType(LiquidSurface)).first,
  );
  final shape = LiquidRadii.cardAll.toRRect(surface).scaleRadii();
  final length = paragraph.text.toPlainText().length;
  for (final box in paragraph.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: length))) {
    final line = box.toRect().shift(paragraph.localToGlobal(Offset.zero));
    for (final corner in [line.topLeft, line.topRight, line.bottomLeft, line.bottomRight]) {
      expect(shape.contains(corner), isTrue, reason: '$corner liegt außerhalb der Fläche $surface');
    }
  }
  expect(paragraph.textScaler.scale(paragraph.text.style!.fontSize!), greaterThanOrEqualTo(12));
  final source = surface;
  final screen = Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  expect(screen.contains(source.topLeft) && screen.contains(source.bottomRight), isTrue, reason: '$source');
  final around = <Element>{};
  text.visitAncestorElements((element) {
    around.add(element);
    return true;
  });
  final covers = find.byWidgetPredicate(
    (widget) => widget is LiquidSurface || widget is LiquidCard || widget is IconButton,
  );
  for (final cover in covers.evaluate()) {
    if (around.contains(cover)) continue;
    final box = cover.renderObject! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    expect(rect.overlaps(source), isFalse, reason: '${cover.widget} $rect verdeckt $source');
  }
}

void expectInFreeArea(WidgetTester tester, Finder marker, {required Finder above, double ahead = 0}) {
  final rect = tester.getRect(marker);
  final top = tester.getRect(above).bottom;
  expect(rect.top - top, greaterThanOrEqualTo(ahead), reason: '$rect zu nah an der Leiste bis $top');
  for (final card in find.byType(LiquidCard).evaluate()) {
    final box = card.renderObject! as RenderBox;
    final covered = box.localToGlobal(Offset.zero) & box.size;
    expect(rect.overlaps(covered), isFalse, reason: '$rect liegt hinter $covered');
  }
}

void expectWholeLines(WidgetTester tester, Finder within) {
  final texts = find.descendant(of: within, matching: find.byType(RichText));
  for (final paragraph in tester.renderObjectList<RenderParagraph>(texts)) {
    expect(
      paragraph.size.width,
      greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5),
      reason: paragraph.text.toPlainText(),
    );
  }
}
