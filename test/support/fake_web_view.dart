import 'package:flutter/widgets.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Attrappe der WebView: merkt sich Seite und Skripte; [say] spielt eine Meldung der Seite nach.
class FakeWebViewPlatform extends WebViewPlatform {
  final controllers = <FakeWebViewController>[];

  @override
  PlatformWebViewController createPlatformWebViewController(PlatformWebViewControllerCreationParams params) {
    final controller = FakeWebViewController(params);
    controllers.add(controller);
    return controller;
  }

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(PlatformWebViewWidgetCreationParams params) => _Widget(params);
}

class FakeWebViewController extends PlatformWebViewController {
  FakeWebViewController(super.params) : super.implementation();

  String? page;
  String? baseUrl;
  final scripts = <String>[];
  JavaScriptChannelParams? _channel;

  void say(String message) => _channel!.onMessageReceived(JavaScriptMessage(message: message));

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams javaScriptChannelParams) async =>
      _channel = javaScriptChannelParams;

  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    page = html;
    this.baseUrl = baseUrl;
  }

  @override
  Future<void> runJavaScript(String javaScript) async => scripts.add(javaScript);
}

class _Widget extends PlatformWebViewWidget {
  _Widget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
