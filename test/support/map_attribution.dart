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
  final source = tester.getRect(find.byWidget(text.widget));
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
