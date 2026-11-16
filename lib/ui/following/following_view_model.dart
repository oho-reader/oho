import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/following_check_coordinator.dart';
import 'package:oho/data/repositories/following_repository.dart';
import 'package:oho/domain/comic.dart';

final followingViewModelProvider = Provider.autoDispose<FollowingViewModel?>((
  ref,
) {
  final checks = ref.watch(followingCheckProvider);
  final following = ref.watch(followingRepositoryProvider);
  if (checks == null || following == null) return null;
  final model = FollowingViewModel(following, checks);
  ref.onDispose(model.dispose);
  return model;
}, dependencies: [followingCheckProvider, followingRepositoryProvider]);

class FollowingViewModel extends ChangeNotifier {
  FollowingViewModel(this._following, this.checks) {
    checks.addListener(_changed);
    unawaited(loadSettings());
  }
  final FollowingRepository _following;
  final FollowingCheckCoordinator checks;
  bool? automatic;
  bool saving = false;
  Object? settingsError;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> loadSettings() async {
    try {
      automatic = await checks.preferences.enabled;
      settingsError = null;
    } catch (error) {
      settingsError = error;
    }
    _changed();
  }

  Future<void> setAutomatic(bool value) async {
    if (saving) return;
    saving = true;
    _changed();
    try {
      await checks.preferences.setEnabled(value);
      automatic = value;
      settingsError = null;
    } finally {
      saving = false;
      _changed();
    }
    if (value) await checks.checkAutomatically();
  }

  Future<void> check(ComicSummary comic) async {
    await checks.check(comic);
    final error = checks.errors[comic.identity.key];
    if (error != null) throw error;
  }

  Future<void> remove(Iterable<ComicIdentity> comics) async {
    for (final comic in comics) {
      await _following.delete(comic);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    checks.removeListener(_changed);
    super.dispose();
  }
}
