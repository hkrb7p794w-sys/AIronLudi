// Übersetzt Texte, die in `const`-Werten stehen (Enums, feste Listen), beim Lesen statt beim Anlegen:
// aus `final String title;` wird `final String _title;` mit `String get title => tr(_title);`.
//
//   dart tool/wrap_fields.dart <Datei> <Klasse.feld> …
//
// Nur für Felder, die ausschließlich angezeigt werden. Was gespeichert oder verglichen wird, bleibt deutsch.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

void main(List<String> arguments) {
  final file = File(arguments.first);
  for (final name in arguments.skip(1)) {
    final [type, field] = name.split('.');
    final source = file.readAsStringSync();
    final edits = <(int, int, String)>[];
    parseString(content: source).unit.accept(_Fields(type, field, edits));
    if (!edits.any((edit) => edit.$3.contains('tr('))) {
      stderr.writeln('$name nicht gefunden');
      exitCode = 1;
      continue;
    }
    var result = source;
    for (final (start, end, text) in edits..sort((a, b) => b.$1.compareTo(a.$1))) {
      result = result.replaceRange(start, end, text);
    }
    file.writeAsStringSync(result);
  }
}

class _Fields extends RecursiveAstVisitor<void> {
  _Fields(this.type, this.field, this.edits);

  final String type;
  final String field;
  final List<(int, int, String)> edits;

  bool _inside(AstNode node) {
    final holder = node.thisOrAncestorMatching((parent) => parent is EnumDeclaration || parent is ClassDeclaration);
    return holder != null && RegExp('^(?:(?!\\{).)*\\b$type\\b', dotAll: true).hasMatch(holder.toSource());
  }

  @override
  void visitFieldFormalParameter(FieldFormalParameter node) {
    if (node.name.lexeme == field && _inside(node)) edits.add((node.name.offset, node.name.end, '_$field'));
    super.visitFieldFormalParameter(node);
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    final variable = node.fields.variables.first;
    if (variable.name.lexeme == field && _inside(node)) {
      final optional = node.fields.type?.toSource() == 'String?';
      edits
        ..add((variable.name.offset, variable.name.end, '_$field'))
        ..add((
          node.end,
          node.end,
          optional
              ? '\n  String? get $field => switch (_$field) {\n    final text? => tr(text),\n    null => null,\n  };'
              : '\n  String get $field => tr(_$field);',
        ));
    }
    super.visitFieldDeclaration(node);
  }
}
