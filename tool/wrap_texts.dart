// Stellt deutsche Texte im Code auf `tr('…')` um (docs/decisions.md, „Zweisprachig: Deutsch und Englisch“).
//
//   dart tool/wrap_texts.dart lib/features/today            zeigt, was offen ist
//   dart tool/wrap_texts.dart --apply lib/features/today    stellt um; danach `dart fix --apply` und übersetzen
//
// Angefasst werden nur Texte, die nach Deutsch aussehen und nicht als Schlüssel, Vergleich oder Protokoll dienen. Wo der
// Code `const` verlangt (Enums, Felder, Vorgaben), bleibt der Text stehen und wird gemeldet.
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';

final _german = RegExp(
  r'[äöüßÄÖÜ„“…]|[A-Za-z]{2,} [A-Za-z]{2,}|^[A-ZÄÖÜ][a-zäöüß]{2,}|^[a-zäöü]{3,}$| [a-zäöü]{2,}|\d [A-Z][a-z]',
);
final _technical = RegExp(r'^[a-z][\w.:/-]*$|^(package|https?|assets):|^[A-Z][a-z]+[A-Z]\w*$|^[dMyHmsE .,:]+$');

/// Kurze Wörter zwischen eingesetzten Werten: „vor {0} h“, „am {0}“.
final _short = RegExp(
  r'(^| )(am|ab|bis|bei|in|im|um|von|vor|für|ca\.|je|pro|mit|ohne|seit|nach|und|oder|zu|auf|statt|über|unter|Uhr|Std\.|T\.|Wo\.)( |$|[.,:])',
);
const _skippedCalls = {
  'debugPrint',
  'print',
  'log',
  'record',
  'ValueKey',
  'Key',
  'RegExp',
  'fromEnvironment',
  'DateFormat',
  'startsWith',
  'endsWith',
  'contains',
  'indexOf',
  'split',
  'getString',
  'setString',
  'send',
  'parse',
  'StateError',
  'ArgumentError',
  'UnsupportedError',
  'assert',
};

class _Edit {
  _Edit(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

class _Finder extends RecursiveAstVisitor<void> {
  _Finder(this.source, this.report);

  final String source;
  final void Function(AstNode node, String reason, String text) report;
  final edits = <_Edit>[];
  final texts = <String>[];

  @override
  void visitSimpleStringLiteral(SimpleStringLiteral node) => _literal(node, () {});

  @override
  void visitAdjacentStrings(AdjacentStrings node) => _literal(node, () => super.visitAdjacentStrings(node));

  @override
  void visitStringInterpolation(StringInterpolation node) => _literal(node, () => super.visitStringInterpolation(node));

  void _literal(StringLiteral node, void Function() inner) {
    if (node.parent is AdjacentStrings) return inner();
    final pieces = node is AdjacentStrings ? node.strings : [node];
    final code = <String>[];
    final args = <String>[];
    final plain = StringBuffer();
    for (final piece in pieces) {
      if (piece is SimpleStringLiteral) {
        final text = source.substring(piece.contentsOffset, piece.contentsEnd);
        if (piece.isRaw || piece.isMultiline) return inner();
        code.add(source.substring(piece.offset, piece.end));
        plain.write(text);
      } else if (piece is StringInterpolation) {
        if (piece.isRaw || piece.isMultiline) return inner();
        final buffer = StringBuffer();
        for (final element in piece.elements) {
          if (element is InterpolationExpression) {
            buffer.write('{${args.length}}');
            args.add(source.substring(element.expression.offset, element.expression.end));
          } else {
            buffer.write(source.substring(element.offset, element.end));
          }
        }
        code.add(buffer.toString());
        plain.write(buffer.toString().substring(1, buffer.length - 1));
      }
    }
    final text = plain.toString();
    // Eingesetztes zählt nicht mit: „noch {0} Tage“ ist Text, „{0}/{1}“ und „{0} km“ nicht.
    final words = text.replaceAll(RegExp(r'\{\d+\}'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // Einzelne kleingeschriebene Wörter sind meist Kennungen; angezeigte („mehr“, „gestern“) von Hand umstellen.
    if (RegExp(r'^[a-zäöüß]{3,}$').hasMatch(words) && _skipped(node) == null) report(node, 'Wort', text);
    if (args.isEmpty && words.length < 2 || text.trimLeft().startsWith('<')) return inner();
    final hasWord = args.isNotEmpty && RegExp(r'(^| )[A-ZÄÖÜa-zäöüß]{4,}( |$|[.,:!?…])').hasMatch(words);
    final hasShort = args.isNotEmpty && _short.hasMatch(words);
    if (!(hasWord || hasShort || _german.hasMatch(words)) || (args.isEmpty && _technical.hasMatch(words))) {
      return inner();
    }
    // Kennungen wie „week:{0}:{1}“ und toString-Texte wie „Tile({0})“.
    if (RegExp(r'^\w+(:|\()\{0\}').hasMatch(text)) return inner();
    final skip = _skipped(node);
    if (skip == '') return inner();
    if (skip != null) {
      report(node, skip, text);
      return inner();
    }
    edits.add(_Edit(node.offset, node.end, 'tr(${code.join('\n')}${args.isEmpty ? '' : ', [${args.join(', ')}]'})'));
    texts.add(text.replaceAll(r"\'", "'").replaceAll(r'\n', '\n').replaceAll(r'\$', r'$'));
    for (AstNode? parent = node.parent; parent != null; parent = parent.parent) {
      final Token? keyword = switch (parent) {
        InstanceCreationExpression(:final keyword?) when keyword.lexeme == 'const' => keyword,
        TypedLiteral(:final constKeyword?) => constKeyword,
        RecordLiteral(:final constKeyword?) => constKeyword,
        _ => null,
      };
      if (keyword != null && !edits.any((edit) => edit.start == keyword.offset)) {
        edits.add(_Edit(keyword.offset, keyword.end + 1, ''));
      }
    }
  }

  /// `null` = umstellen, leer = kein angezeigter Text, sonst der Grund, warum es von Hand sein muss.
  String? _skipped(AstNode node) {
    AstNode child = node;
    for (AstNode? parent = node.parent; parent != null; child = parent, parent = parent.parent) {
      switch (parent) {
        case Directive() || Annotation() || IndexExpression() || AssertStatement() || ThrowExpression():
          return parent is ThrowExpression ? null : '';
        case ConstantPattern() || SwitchCase():
          return 'Muster';
        case BinaryExpression(:final operator) when operator.lexeme == '==' || operator.lexeme == '!=':
          return 'Vergleich';
        case MapLiteralEntry(:final key) when identical(key, child):
          return '';
        // Nur der Schlüssel ist fertig; eingesetzte Werte können selbst Text enthalten.
        case ArgumentList(:final arguments, parent: MethodInvocation(:final methodName))
            when methodName.name == 'tr' && identical(arguments.first, child):
          return '';
        case MethodInvocation(:final methodName) when _skippedCalls.contains(methodName.name):
          return '';
        case InstanceCreationExpression(:final constructorName)
            when _skippedCalls.contains(constructorName.type.name.lexeme):
          return '';
        case EnumConstantDeclaration():
          return 'Enum';
        case FormalParameter():
          return 'Vorgabe';
        case VariableDeclarationList(:final keyword?) when keyword.lexeme == 'const':
          return 'const';
        case VariableDeclarationList() when parent.parent is TopLevelVariableDeclaration:
          return 'global';
        case FieldDeclaration():
          return 'Feld';
        case ConstructorInitializer():
          return 'Konstruktor';
      }
    }
    return null;
  }
}

/// Ergänzt den Import von `tr`; die Reihenfolge ordnet `dart fix --apply`.
String _withImport(String path, String source) {
  if (RegExp('^part of', multiLine: true).hasMatch(source)) return source;
  final shown = RegExp(r"import 'package:coach_core/coach_core\.dart'\s+show\s+").firstMatch(source);
  if (shown != null) {
    final end = source.indexOf(';', shown.start);
    return RegExp(r'\btr\b').hasMatch(source.substring(shown.end, end))
        ? source
        : source.replaceRange(end, end, ', tr');
  }
  if (source.contains("import 'package:coach_core/coach_core.dart'") || source.contains('l10n/l10n.dart')) {
    return source;
  }
  final first = source.indexOf(RegExp("^import '", multiLine: true));
  final core = path.split('coach_core/lib/src/');
  final import = core.length == 2
      ? "import '${'../' * '/'.allMatches(core.last).length}l10n/l10n.dart';\n"
      : "import 'package:coach_core/coach_core.dart' show tr;\n";
  return first < 0 ? '$import\n$source' : source.replaceRange(first, first, import);
}

void main(List<String> arguments) {
  final apply = arguments.contains('--apply');
  var open = 0;
  for (final path in arguments.where((value) => !value.startsWith('--'))) {
    final files = FileSystemEntity.isDirectorySync(path)
        ? Directory(path).listSync(recursive: true).whereType<File>().where((file) => file.path.endsWith('.dart'))
        : [File(path)];
    for (final file in files.toList()..sort((a, b) => a.path.compareTo(b.path))) {
      if (file.path.endsWith('.g.dart') || file.path.contains('l10n')) continue;
      // Texte in eingesetzten Ausdrücken kommen erst im nächsten Durchgang dran.
      for (var pass = 0; pass < 4; pass++) {
        final source = file.readAsStringSync();
        final unit = parseString(content: source).unit;
        final finder = _Finder(source, (node, reason, text) {
          if (pass > 0) return;
          stdout.writeln('HAND\t$reason\t${file.path}:${unit.lineInfo.getLocation(node.offset).lineNumber}\t$text');
        });
        unit.accept(finder);
        open += finder.texts.length;
        for (final text in finder.texts) {
          stdout.writeln('TEXT\t${file.path}\t${text.replaceAll('\n', r'\n')}');
        }
        if (!apply || finder.edits.isEmpty) break;
        final edits = finder.edits..sort((a, b) => b.start.compareTo(a.start));
        var result = source;
        for (final edit in edits) {
          result = result.replaceRange(edit.start, edit.end, edit.text);
        }
        file.writeAsStringSync(_withImport(file.path, result));
      }
    }
  }
  stderr.writeln('$open Texte');
}
