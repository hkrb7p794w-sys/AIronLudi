import 'package:aironludi/app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Der Glanz auf gefüllten Knöpfen hat die Form des Knopfs, auch wenn der eine eigene hat.
void main() {
  for (final (name, style, shape) in [
    ('aus dem Theme', null, isA<StadiumBorder>()),
    ('eigene Form', FilledButton.styleFrom(shape: const RoundedRectangleBorder()), isA<RoundedRectangleBorder>()),
  ]) {
    testWidgets('Glanz folgt der Form: $name', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Center(
            child: FilledButton(style: style, onPressed: () {}, child: const Text('Los')),
          ),
        ),
      );
      final sheen = tester
          .widgetList<DecoratedBox>(find.descendant(of: find.byType(FilledButton), matching: find.byType(DecoratedBox)))
          .map((box) => box.decoration)
          .whereType<ShapeDecoration>()
          .single;
      expect(sheen.shape, shape);
    });
  }
}
