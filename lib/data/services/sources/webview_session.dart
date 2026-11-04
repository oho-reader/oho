import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
// ignore: implementation_imports
import 'package:webview_flutter_android/src/android_webkit.g.dart' as android;
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import 'package:oho/utils/http_cookies.dart';

// Work around 4.14.1's getCookies parser, which truncates values containing '='.
// Reuse the plugin's existing bridge, not a custom Android native channel.
// Keep this dependency pinned and this implementation detail confined here.

/// A fresh browser whose data never enters the application's source HTTP jars.
/// The navigation owner permits only one session and clears both ends of it.
class TemporaryWebViewSession {
  TemporaryWebViewSession()
    : controller = WebViewController.fromPlatformCreationParams(
        WebViewPlatform.instance is WebKitWebViewPlatform
            ? WebKitWebViewControllerCreationParams(
                javaScriptCanOpenWindowsAutomatically: false,
              )
            : const PlatformWebViewControllerCreationParams(),
        onPermissionRequest: (request) => request.deny(),
      );

  final WebViewController controller;
  final _cookies = WebViewCookieManager();
  static const _data = MethodChannel('oho/webview_data');

  Future<void> prepare() async {
    await _clear();
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setAllowFileAccess(false);
      await platform.setAllowContentAccess(false);
      await platform.setGeolocationEnabled(false);
      await platform.setOnShowFileSelector((_) async => const []);
      final webView = android.PigeonInstanceManager.instance
          .getInstanceWithWeakReference<android.WebView>(
            platform.webViewIdentifier,
          )!;
      await webView.settings.setJavaScriptCanOpenWindowsAutomatically(false);
      await webView.settings.setSupportMultipleWindows(false);
      await (_cookies.platform as AndroidWebViewCookieManager)
          .setAcceptThirdPartyCookies(platform, true);
    }
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  }

  Future<List<Map<String, Object?>>> cookiesFor(String url) async {
    if (controller.platform is AndroidWebViewController) {
      final header = await android.CookieManager.instance.getCookies(url);
      return [
        for (final cookie in parseCookieHeader(header))
          {'url': url, 'name': cookie.name, 'value': cookie.value},
      ];
    }
    return [
      for (final cookie in await _cookies.getCookies(domain: Uri.parse(url)))
        {
          'url': url,
          'name': cookie.name,
          'value': cookie.value,
          'domain': cookie.domain,
          'path': cookie.path,
        },
    ];
  }

  Future<Object?> evaluate(String script) async => normalizeJavaScriptResult(
    await controller.runJavaScriptReturningResult(script),
    encodedStrings: controller.platform is AndroidWebViewController,
  );

  // Android returns JSON-encoded strings; WebKit returns decoded strings.
  @visibleForTesting
  static Object? normalizeJavaScriptResult(
    Object value, {
    required bool encodedStrings,
  }) => encodedStrings && value is String ? jsonDecode(value) : value;

  Future<void>? _retiring;
  bool get isRetiring => _retiring != null;

  Future<void> retire() => _retiring ??= _retire();

  Future<void> _retire() async {
    await controller.setJavaScriptMode(JavaScriptMode.disabled);
    // Navigating to a script-free document cancels the old page's loading and
    // scripts. webview_flutter has no public stopLoading method.
    await controller.loadHtmlString('<!doctype html><html></html>');
  }

  Future<void> close() async {
    try {
      await retire();
    } finally {
      await _clear();
    }
  }

  Future<void> _clear() async {
    if (controller.platform is WebKitWebViewController) {
      // The public clearLocalStorage only removes localStorage, not IndexedDB,
      // sessionStorage, service-worker registrations or CacheStorage.
      await _data.invokeMethod<void>('clear');
    } else {
      await controller.clearCache();
      await controller.clearLocalStorage();
      await _cookies.clearCookies();
    }
  }
}
