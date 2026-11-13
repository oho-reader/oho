import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/app_lock_repository.dart';

/// Covers the entire navigator, including dialogs, without dropping its state.
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.lock, required this.child});

  final AppLockRepository lock;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late AppLifecycleState _lifecycle;
  bool _authenticateOnResume = true;

  bool get _backgrounded =>
      _lifecycle == AppLifecycleState.hidden ||
      _lifecycle == AppLifecycleState.paused ||
      _lifecycle == AppLifecycleState.detached;

  @override
  void initState() {
    super.initState();
    _lifecycle =
        WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    widget.lock.setBackgrounded(_backgrounded);
    widget.lock.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    _onForeground();
  }

  @override
  void didUpdateWidget(AppLockGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lock != widget.lock) {
      oldWidget.lock.removeListener(_changed);
      widget.lock.setBackgrounded(_backgrounded);
      widget.lock.addListener(_changed);
      _onForeground();
    }
  }

  void _changed() {
    if (widget.lock.locked) FocusManager.instance.primaryFocus?.unfocus();
    setState(() {});
  }

  void _onForeground() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _lifecycle != AppLifecycleState.resumed) return;
      unawaited(
        widget.lock.privacy.reveal().catchError((
          Object error,
          StackTrace stack,
        ) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'app privacy',
            ),
          );
        }),
      );
      if (_authenticateOnResume) {
        _authenticateOnResume = false;
        unawaited(widget.lock.unlock());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() => _lifecycle = state);
    if (_backgrounded) {
      _authenticateOnResume = true;
      widget.lock.setBackgrounded(true);
    }
    if (state == AppLifecycleState.resumed) {
      widget.lock.setBackgrounded(false);
      // A system dialog or notification shade is not a new lock session.
      _onForeground();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.lock.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = widget.lock;
    final obscured = lock.enabled && _lifecycle != AppLifecycleState.resumed;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: lock.locked || obscured,
          child: TickerMode(
            enabled: !lock.locked && !obscured,
            child: Offstage(offstage: lock.locked, child: widget.child),
          ),
        ),
        if (lock.locked)
          BlockSemantics(
            child: Scaffold(
              body: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lock_outline, size: 48),
                        const SizedBox(height: 16),
                        Text(
                          'Oho 已锁定',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (lock.errorMessage case final message?) ...[
                          const SizedBox(height: 16),
                          Text(message, textAlign: TextAlign.center),
                        ],
                        const SizedBox(height: 24),
                        if (lock.busy)
                          const CircularProgressIndicator()
                        else
                          FilledButton.icon(
                            onPressed: lock.unlock,
                            icon: const Icon(Icons.fingerprint),
                            label: const Text('重新验证'),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (obscured)
          BlockSemantics(
            child: ColoredBox(color: Theme.of(context).colorScheme.surface),
          ),
      ],
    );
  }
}
