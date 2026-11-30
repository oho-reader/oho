import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';

/// Owns the foreground timer. No checks are scheduled while suspended.
class FollowingCheckLifecycle extends ConsumerStatefulWidget {
  const FollowingCheckLifecycle({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<FollowingCheckLifecycle> createState() =>
      _FollowingCheckLifecycleState();
}

class _FollowingCheckLifecycleState
    extends ConsumerState<FollowingCheckLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resume();
  }

  void _resume() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _check());
    _check();
  }

  Future<void> _check() async {
    try {
      await ref.read(followingCheckProvider)?.checkAutomatically();
    } catch (error, stack) {
      if (mounted) {
        ref
            .read(appLogProvider)
            .error(
              'following',
              'Automatic check failed',
              error: error,
              stack: stack,
            );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
