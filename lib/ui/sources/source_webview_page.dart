import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:oho/data/services/sources/webview_session.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';

class SourceWebViewPage extends StatefulWidget {
  const SourceWebViewPage({
    super.key,
    required this.sourceId,
    required this.options,
    required this.session,
    this.log,
  });
  final AppLog? log;
  final String sourceId;
  final Map<String, Object?> options;
  final TemporaryWebViewSession session;

  @override
  State<SourceWebViewPage> createState() => SourceWebViewPageState();
}

class SourceWebViewPageState extends State<SourceWebViewPage>
    with WidgetsBindingObserver {
  WebViewController get _controller => widget.session.controller;
  bool _initialized = false;
  int _navigation = 0;
  Timer? _poll;
  final _urls = <String>{};
  late String _url = widget.options['url']! as String;
  String? get _script => widget.options['completionScript'] as String?;
  double _progress = 0;
  bool _checking = false;
  bool _finishing = false;
  bool _foreground = true;
  bool _pageReady = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _remember(_url);
    unawaited(_initialize());
    if (_script != null) {
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    }
  }

  Future<void> _initialize() async {
    try {
      await _controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            // Turnstile needs internal frames. WebKit sends their navigations
            // through this delegate too; keep the main page HTTP(S)-only.
            final internalFrame =
                !request.isMainFrame &&
                const {'about:blank', 'about:srcdoc'}.contains(request.url);
            return _httpUrl(request.url) ||
                    internalFrame ||
                    (widget.session.isRetiring && request.url == 'about:blank')
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageStarted: (url) {
            _navigation++;
            _pageReady = false;
            if (mounted) setState(() => _progress = 0);
            _location(url);
          },
          onPageFinished: (url) {
            _pageReady = _httpUrl(url);
            _location(url);
            _check();
          },
          onUrlChange: (change) => _location(change.url),
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress / 100);
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              widget.log?.record(
                LogLevel.warning,
                'webview',
                'page_load_failed',
                title: 'Load verification page failed',
                sourceId: widget.sourceId,
                fields: {'code': error.errorCode},
              );
              setState(() => _error = '网页加载失败，请检查网络后刷新');
            }
          },
        ),
      );
      if (!mounted) return;
      setState(() => _initialized = true);
      await _controller.loadRequest(
        Uri.parse(widget.options['url']! as String),
      );
    } catch (_, stack) {
      widget.log?.failure(
        'webview',
        'Initialize verification browser failed',
        const SourceException(
          'hostError',
          'Native WebView initialization failed',
        ),
        stack,
        sourceId: widget.sourceId,
      );
      if (mounted) setState(() => _error = '无法打开认证网页，请刷新重试');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  bool _httpUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null &&
        {'http', 'https'}.contains(uri.scheme) &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  void _remember(String url) {
    if (!_httpUrl(url)) return;
    if (_urls.length < 128) _urls.add(url);
    final uri = Uri.parse(url);
    if (_urls.length < 128) _urls.add('${uri.origin}/');
  }

  void _location(String? url) {
    if (!mounted || url == null || !_httpUrl(url)) return;
    _remember(url);
    setState(() => _url = url);
  }

  Future<void> _check({bool manual = false}) async {
    if (!mounted || !_foreground || _checking || _finishing || !_pageReady) {
      return;
    }
    if (_script == null && !manual) return;
    setState(() => _checking = true);
    final navigation = _navigation;
    try {
      Map<String, Object?>? result;
      if (_script != null) {
        // No native bridge is exposed to source code running in the page.
        final raw = await widget.session.evaluate('''
(() => {
  try {
    const value = (() => { ${_script!}\n })();
    if (value != null && (typeof value !== 'object' || Array.isArray(value) || typeof value.then === 'function')) {
      return JSON.stringify({error: true});
    }
    return JSON.stringify({value: value == null ? null : value});
  } catch (_) { return JSON.stringify({error: true}); }
})()
''');
        if (!mounted || !_foreground || navigation != _navigation) return;
        if (raw is! String || utf8.encode(raw).length > 256 * 1024) {
          throw const SourceException('invalidData', '完成脚本返回的数据无效或过大');
        }
        final envelope = sourceObject(jsonDecode(raw), 'completion result');
        if (envelope['error'] == true) {
          throw const SourceException('invalidData', '完成脚本执行失败，请检查漫画源');
        }
        if (envelope['value'] == null) {
          if (manual) setState(() => _error = '尚未完成登录或验证');
          return;
        }
        result = sourceObject(envelope['value'], 'completion result');
      }
      await _finish(result, navigation);
    } catch (_, stack) {
      if (!mounted || navigation != _navigation) return;
      // Neither display nor log raw page/script data: it can contain credentials.
      widget.log?.failure(
        'webview',
        'Read verification result failed',
        const SourceException(
          'invalidData',
          'Verification result could not be read',
        ),
        stack,
        sourceId: widget.sourceId,
      );
      if (mounted) setState(() => _error = '无法读取认证结果，请刷新重试或检查漫画源');
      _poll?.cancel();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _finish(Map<String, Object?>? result, int navigation) async {
    final controller = _controller;
    final url = await controller.currentUrl() ?? _url;
    if (!_httpUrl(url)) {
      throw const SourceException('invalidData', '当前页面不是 HTTP(S) 页面');
    }
    _remember(url);
    final cookies = <Map<String, Object?>>[];
    for (final target in {..._urls, url}) {
      cookies.addAll(await widget.session.cookiesFor(target));
    }
    final userAgent = await widget.session.evaluate('navigator.userAgent');
    final value = <String, Object?>{
      'url': url,
      'result': result,
      'cookies': cookies,
      'userAgent': userAgent is String ? userAgent : null,
    };
    if (utf8.encode(jsonEncode(value)).length > 256 * 1024) {
      throw const SourceException('limitExceeded', '认证结果过大');
    }
    if (!mounted || !_foreground || navigation != _navigation) return;
    setState(() => _finishing = true);
    _poll?.cancel();
    await widget.session.retire();
    if (mounted) Navigator.of(context).pop(value);
  }

  Future<void> _back() async {
    final controller = _controller;
    if (await controller.canGoBack()) {
      await controller.goBack();
    }
  }

  Future<void> _reload() async {
    setState(() => _error = null);
    if (_script != null && !(_poll?.isActive ?? false)) {
      _poll = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    }
    if (_initialized) {
      await _controller.reload();
    } else {
      await _initialize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final uri = Uri.parse(_url);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.options['title'] as String? ?? '登录 / 验证',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${widget.sourceId} · ${uri.authority}',
              style: Theme.of(context).textTheme.labelSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '返回上一页',
            onPressed: _back,
            icon: const Icon(Icons.arrow_back),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
          TextButton(
            onPressed: _checking || _finishing || !_pageReady
                ? null
                : () => _check(manual: true),
            child: const Text('完成'),
          ),
        ],
      ),
      body: LoadingOverlay(
        loading: _error == null && (!_initialized || _progress < 1),
        error: _error,
        onRetry: _reload,
        child: Column(
          children: [
            Expanded(
              child: _initialized
                  ? WebViewWidget(controller: _controller)
                  : const SizedBox.expand(),
            ),
          ],
        ),
      ),
    );
  }
}
