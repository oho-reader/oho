import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/webview_session.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/sources/source_webview_page.dart';

/// Owns the one temporary browser session, including cleanup after route disposal.
/// Only this module touches WebView storage; source HTTP jars stay independent.
class SourceWebViewNavigation {
  SourceWebViewNavigation({this.log});
  final AppLog? log;
  final navigatorKey = GlobalKey<NavigatorState>();
  bool _active = false;

  Future<Object?> open(
    String sourceId,
    Map<String, Object?> args,
    Future<void> cancelled,
  ) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw const SourceException('unsupported', 'WebView 仅支持 Android 和 iOS');
    }
    final navigator = navigatorKey.currentState;
    if (navigator == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      throw const SourceException('verificationRequired', '请回到应用前台后重试登录或验证');
    }
    if (_active) {
      throw const SourceException('busy', '请先完成当前登录或验证');
    }
    _active = true;
    var stopped = false;
    MaterialPageRoute<Object?>? route;
    TemporaryWebViewSession? session;
    unawaited(
      cancelled.then((_) async {
        stopped = true;
        final current = route;
        try {
          await session?.retire();
        } catch (_) {
          // The navigator may already have disposed the native view.
        } finally {
          if (current != null && current.isActive) {
            current.navigator?.removeRoute(current);
          }
        }
      }),
    );
    try {
      session = TemporaryWebViewSession();
      await session.prepare();
      if (stopped || !navigator.mounted) {
        throw const SourceException('cancelled', '登录或验证已取消');
      }
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        throw const SourceException('verificationRequired', '请回到应用前台后重试登录或验证');
      }
      final browser = MaterialPageRoute<Object?>(
        fullscreenDialog: true,
        builder: (_) => SourceWebViewPage(
          log: log,
          sourceId: sourceId,
          options: args,
          session: session!,
        ),
      );
      route = browser;
      final result = await navigator.push(browser);
      try {
        if (!stopped) await session.retire();
      } finally {
        await browser.completed;
      }
      if (result == null || stopped) {
        throw const SourceException('cancelled', '登录或验证已取消');
      }
      return result;
    } finally {
      // A late host cancellation must never remove a subsequent route.
      route = null;
      try {
        await session?.close();
      } finally {
        session = null;
        _active = false;
      }
    }
  }
}
