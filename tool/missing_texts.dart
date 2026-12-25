// Listet alle Texte in `tr('…')`, zu denen die englische Fassung fehlt: `dart tool/missing_texts.dart [Ordner …]`.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:coach_core/coach_core.dart' show englishCatalog;

void main(List<String> arguments) {
  final found = <String>{};
  for (final path in arguments.isEmpty ? ['lib', 'packages/coach_core/lib'] : arguments) {
    final files = Directory(path).listSync(recursive: true).whereType<File>().map((file) => file.path);
    for (final file in files.where((name) => name.endsWith('.dart') && !name.contains('l10n')).toList()..sort()) {
      parseString(content: File(file).readAsStringSync()).unit.accept(
        _Calls((text) {
          if (!englishCatalog.containsKey(text) && found.add(text)) stdout.writeln(text.replaceAll('\n', r'\n'));
        }),
      );
    }
  }
  stderr.writeln('${found.length} fehlen');
}

class _Calls extends RecursiveAstVisitor<void> {
  _Calls(this.onText);

  final void Function(String text) onText;

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final first = node.argumentList.arguments.firstOrNull;
    if (node.methodName.name == 'tr' && first is StringLiteral) {
      if (first.stringValue case final text?) onText(text);
    }
    super.visitMethodInvocation(node);
  }
}
