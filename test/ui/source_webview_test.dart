import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/sources/webview_session.dart';
import 'package:oho/ui/sources/source_webview_page.dart';
// Platform fakes exercise the page's browser-facing navigation policy.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

void main() {
  late _BrowserPlatform browser;
  final previousPlatform = WebViewPlatform.instance;

  setUp(() {
    browser = _BrowserPlatform();
    WebViewPlatform.instance = browser;
  });

  tearDown(() {
    if (previousPlatform != null) WebViewPlatform.instance = previousPlatform;
  });

  testWidgets('allows Turnstile internal frames without allowing app links', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SourceWebViewPage(
          sourceId: 'test',
          options: const {'url': 'https://example.com/login'},
          session: TemporaryWebViewSession(),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);

    for (final url in ['about:blank', 'about:srcdoc']) {
      expect(
        await browser.delegate.navigate(
          NavigationRequest(url: url, isMainFrame: false),
        ),
        NavigationDecision.navigate,
        reason: 'Turnstile must be able to initialize its $url iframe',
      );
      expect(
        await browser.delegate.navigate(
          NavigationRequest(url: url, isMainFrame: true),
        ),
        NavigationDecision.prevent,
        reason: 'Internal frames must not replace the login page',
      );
    }

    for (final isMainFrame in [true, false]) {
      for (final url in [
        'https://example.com/login',
        'https://challenges.cloudflare.com/turnstile/frame',
        'http://example.com/login',
      ]) {
        expect(
          await browser.delegate.navigate(
            NavigationRequest(url: url, isMainFrame: isMainFrame),
          ),
          NavigationDecision.navigate,
        );
      }
      for (final url in [
        'file:///private/data',
        'javascript:alert(1)',
        'data:text/html,test',
        'custom-app://open',
        'about:config',
        'https://user:password@example.com/',
      ]) {
        expect(
          await browser.delegate.navigate(
            NavigationRequest(url: url, isMainFrame: isMainFrame),
          ),
          NavigationDecision.prevent,
          reason: 'Do not relax navigation restrictions for $url',
        );
      }
    }
  });
}

class _BrowserPlatform extends WebViewPlatform {
  late _NavigationDelegate delegate;

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => delegate = _NavigationDelegate(params);

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _Controller(params);

  @override
  PlatformWebViewCookieManager createPlatformCookieManager(
    PlatformWebViewCookieManagerCreationParams params,
  ) => _CookieManager(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _BrowserWidget(params);
}

class _Controller extends PlatformWebViewController {
  _Controller(super.params) : super.implementation();

  @override
  Future<void> setOnPlatformPermissionRequest(
    void Function(PlatformWebViewPermissionRequest) onPermissionRequest,
  ) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
}

class _NavigationDelegate extends PlatformNavigationDelegate {
  _NavigationDelegate(super.params) : super.implementation();

  late NavigationRequestCallback navigate;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback callback,
  ) async {
    navigate = callback;
  }

  @override
  Future<void> setOnPageStarted(PageEventCallback callback) async {}

  @override
  Future<void> setOnPageFinished(PageEventCallback callback) async {}

  @override
  Future<void> setOnUrlChange(UrlChangeCallback callback) async {}

  @override
  Future<void> setOnProgress(ProgressCallback callback) async {}

  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback callback) async {}
}

class _CookieManager extends PlatformWebViewCookieManager {
  _CookieManager(super.params) : super.implementation();
}

class _BrowserWidget extends PlatformWebViewWidget {
  _BrowserWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
