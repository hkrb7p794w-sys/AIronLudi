// Listet alle Texte in `tr('…')`, zu denen die englische Fassung fehlt: `dart tool/missing_texts.dart [Ordner …]`.
// Dazu Texte in Enums und Klassen, deren Feld erst beim Anzeigen übersetzt wird (`String get title => tr(_title)`).
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:coach_core/coach_core.dart' show englishCatalog;

/// Klasse bzw. Enum → Parameter (Stelle oder Name), deren Text `tr(_feld)` anzeigt.
final _fields = <String, Set<Object>>{};

/// Namen, Zeichen und Einheiten, die auf Englisch gleich lauten.
const _same = {
  'Hyrox', 'Apple Watch', 'Coros', 'Suunto', 'WHOOP', '2 : 1', '%', 'min', 'HIIT', 'VO2max', 'SpO2', 'PDF', //
  'VO2max 5 × 3 min',
  'Mallorca 312',
  'Platja de Muro',
  'Ironman',
  'Ironman 70.3',
  'Challenge',
  'Challenge Roth',
  'Roth',
  'Challenge Almere-Amsterdam', 'Tour de France',
};

void main(List<String> arguments) {
  final found = missingTexts(arguments.isEmpty ? ['lib', 'packages/coach_core/lib'] : arguments);
  for (final text in found) {
    stdout.writeln(text.replaceAll('\n', r'\n'));
  }
  stderr.writeln('${found.length} fehlen');
}

/// Deutsche Texte in [folders] ohne englische Fassung.
Set<String> missingTexts(List<String> folders) {
  final found = <String>{};
  final units = [
    for (final path in folders)
      for (final file in Directory(
        path,
      ).listSync(recursive: true).whereType<File>().map((file) => file.path).toList()..sort())
        if (file.endsWith('.dart') && !file.contains('l10n')) parseString(content: File(file).readAsStringSync()).unit,
  ];
  for (final unit in units) {
    unit.accept(_Fields());
  }
  for (final unit in units) {
    unit.accept(
      _Calls((text) {
        if (text.isNotEmpty && !englishCatalog.containsKey(text) && !_same.contains(text)) found.add(text);
      }),
    );
  }
  return found;
}

/// Sammelt je Klasse die Felder in `tr(_feld)` und die Parameter des Konstruktors, die sie füllen.
class _Fields extends RecursiveAstVisitor<void> {
  final _used = <String>{};
  final _parameters = <String, Set<Object>>{};

  void _collect(String name, void Function() visitChildren) {
    _used.clear();
    _parameters.clear();
    visitChildren();
    final wanted = {for (final field in _used) ...?_parameters[field]};
    if (wanted.isNotEmpty) (_fields[name] ??= {}).addAll(wanted);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) => _collect(_name(node), () => super.visitEnumDeclaration(node));

  @override
  void visitClassDeclaration(ClassDeclaration node) => _collect(_name(node), () => super.visitClassDeclaration(node));

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final first = node.argumentList.arguments.firstOrNull;
    if (node.methodName.name == 'tr' && first is SimpleIdentifier) _used.add(first.name);
    super.visitMethodInvocation(node);
  }

  @override
  void visitFormalParameterList(FormalParameterList node) {
    final positional = node.parameters.where((parameter) => parameter.isPositional).toList();
    for (final parameter in node.parameters) {
      final name = parameter.name?.lexeme;
      if (name == null) continue;
      (_parameters[name] ??= {}).add(parameter.isNamed ? name : positional.indexOf(parameter));
    }
    super.visitFormalParameterList(node);
  }
}

/// Name aus dem Kopf der Deklaration, unabhängig von der Fassung des Analyzers.
String _name(Declaration node) {
  final match = RegExp(r'\b(?:class|enum)\s+([\w$]+)').firstMatch(node.toSource());
  if (match == null) throw StateError('Name nicht erkannt: ${node.toSource().split('\n').first}');
  return match.group(1)!;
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
    if (node.target == null) _arguments(node.methodName.name, node.argumentList);
    super.visitMethodInvocation(node);
  }

  void _arguments(String? type, ArgumentList? list) {
    final wanted = _fields[type];
    if (wanted == null || list == null) return;
    var position = 0;
    for (final argument in list.arguments) {
      final source = argument.toSource();
      final label = RegExp(r'^(\w+): ').firstMatch(source)?.group(1);
      final key = label ?? position++;
      if (wanted.contains(key) || wanted.contains('_$key')) argument.accept(_Literals(onText));
    }
  }

  @override
  void visitEnumConstantDeclaration(EnumConstantDeclaration node) {
    _arguments(switch (node.thisOrAncestorOfType<EnumDeclaration>()) {
      final parent? => _name(parent),
      null => null,
    }, node.arguments?.argumentList);
    super.visitEnumConstantDeclaration(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _arguments(node.constructorName.type.toSource(), node.argumentList);
    super.visitInstanceCreationExpression(node);
  }
}

/// Feste Texte in einem Argument.
class _Literals extends RecursiveAstVisitor<void> {
  _Literals(this.onText);

  final void Function(String text) onText;

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => onText(node.value);

  @override
  void visitAdjacentStrings(AdjacentStrings node) {
    if (node.stringValue case final text?) onText(text);
  }
}
