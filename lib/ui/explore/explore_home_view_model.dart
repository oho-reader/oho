import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/explore_repository.dart';
import 'package:oho/domain/source.dart';

/// Keeps cached recommendations visible while refreshing and ignores late results.
class ExploreHomeViewModel extends ChangeNotifier {
  ExploreHomeViewModel(this._repository, this.entry)
    : _sections = _repository.cachedHome(entry);

  final ExploreRepository _repository;
  final SourceExplore entry;
  List<ExploreSection>? _sections;
  List<ExploreSection>? get sections => _sections;
  Object? _error;
  Object? get error => _error;
  bool _loading = false;
  bool get loading => _loading;
  bool _disposed = false;

  Future<void> refreshIfStale() async {
    if (_disposed) return;
    if (_sections == null || _repository.homeStale(entry)) await refresh();
  }

  Future<void> refresh() async {
    if (_disposed || _loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final sections = await _repository.getHome(entry);
      if (!_disposed) _sections = sections;
    } catch (error) {
      if (!_disposed) _error = error;
    } finally {
      _loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
