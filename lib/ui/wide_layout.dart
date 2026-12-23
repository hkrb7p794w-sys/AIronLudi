import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Querformat auf Tablets (Wunsch vom 23.12.2026). Telefone bleiben im Hochformat (Info.plist bzw. Manifest).
///
/// Alle Seiten sind für die Breite eines Telefons gebaut; auf breiten Fenstern stehen sie als Spalte in der Mitte.
/// Seiten mit eigener Anordnung fürs Querformat bekommen mit [WideContent] die ganze Breite.
class WideLayout extends StatefulWidget {
  const WideLayout({super.key, required this.child});

  /// Breite der Spalte; schmalere Fenster füllt die Seite ganz.
  static const columnWidth = 840.0;

  /// Kürzere Seite, ab der ein Bildschirm als Tablet gilt (wie bei Android).
  static const tabletSide = 600.0;

  final Widget child;

  @override
  State<WideLayout> createState() => _WideLayoutState();
}

class _WideLayoutState extends State<WideLayout> {
  var _requests = 0;
  bool? _rotates;

  void _request(int delta) {
    _requests += delta;
    // Kommt während des Aufbaus: erst danach neu anordnen.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) setState(() {});
      })
      ..ensureVisualUpdate();
  }

  /// Android hält die App im Manifest hochkant; auf Tablets darf sie sich drehen (auch nach dem Aufklappen).
  void _allowRotation(Size size) {
    if (defaultTargetPlatform != TargetPlatform.android || size.isEmpty) return;
    final rotates = size.shortestSide >= WideLayout.tabletSide;
    if (rotates == (_rotates ?? false)) return;
    _rotates = rotates;
    SystemChrome.setPreferredOrientations(
      rotates ? DeviceOrientation.values : const [DeviceOrientation.portraitUp],
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final size = media.size;
    _allowRotation(size);
    final full = size.width <= WideLayout.columnWidth || (_requests > 0 && size.width > size.height);
    final width = full ? size.width : WideLayout.columnWidth;
    return Center(
      child: SizedBox(
        width: width,
        child: MediaQuery(
          data: media.copyWith(size: Size(width, size.height)),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Solange [enabled], bekommt die App im Querformat die ganze Breite statt der Spalte in der Mitte.
class WideContent extends StatefulWidget {
  const WideContent({super.key, this.enabled = true, required this.child});

  /// Ab dieser Breite lohnen sich zwei Spalten nebeneinander.
  static const minimumWidth = 900.0;

  /// Querformat mit Platz für zwei Spalten.
  static bool fits(BoxConstraints constraints) =>
      constraints.maxWidth >= minimumWidth && constraints.maxWidth > constraints.maxHeight;

  final bool enabled;
  final Widget child;

  @override
  State<WideContent> createState() => _WideContentState();
}

class _WideContentState extends State<WideContent> {
  _WideLayoutState? _layout;

  @override
  void initState() {
    super.initState();
    _layout = context.findAncestorStateOfType<_WideLayoutState>();
    if (widget.enabled) _layout?._request(1);
  }

  @override
  void didUpdateWidget(WideContent old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) _layout?._request(widget.enabled ? 1 : -1);
  }

  @override
  void dispose() {
    if (widget.enabled) _layout?._request(-1);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
