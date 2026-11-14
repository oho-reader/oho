import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/source.dart';

class FavoriteEditingViewModel extends ChangeNotifier {
  FavoriteEditingViewModel(this.store, this.items, this.sources, this.editing)
    : networkSource = _source(items, sources);
  final FavoritesRepository store;
  final List<FavoriteItem> items;
  final SourceRepository? sources;
  final bool editing;
  bool _disposed = false;
  static String? _source(List<FavoriteItem> items, SourceRepository? catalog) {
    final sources = items.map((item) => item.identity.source).toSet();
    return sources.length == 1 &&
            catalog?.registry.favoriteSources.any(
                  (source) => source.id == sources.single,
                ) ==
                true
        ? sources.single
        : null;
  }

  void _mutate(VoidCallback action) {
    action();
    if (!_disposed) notifyListeners();
  }

  final selected = <int>{};
  final savedLocal = <int>{};
  final _networkStates = <String, NetworkFavoriteState>{};
  // Only explicit edits are submitted, including for mixed batch membership.
  final _networkEdits = <String, bool>{};
  final String? networkSource;
  SourceFavoritesRepository? network;
  List<NetworkFavoriteFolder> folders = [];
  bool networkLoading = false;
  bool networkReady = false;
  String? networkError;
  bool initialized = false;
  bool saving = false;
  bool changed = false;
  String? error;

  // Unknown folder membership permits explicit additions, never inferred removals.
  bool get networkAddOnly => _networkStates.values.any(
    (state) => state.isFavorited != false && state.folderIds == null,
  );

  bool? networkSelection(String folderId) {
    if (_networkEdits.containsKey(folderId)) return _networkEdits[folderId];
    if (networkAddOnly) return false;
    final count = _networkStates.values
        .where((state) => state.folderIds?.contains(folderId) == true)
        .length;
    if (count == 0) return false;
    return count == _networkStates.length ? true : null;
  }

  bool canSelectNetwork(NetworkFavoriteFolder folder) {
    if (!networkReady || networkLoading || saving) return false;
    return _canApplyNetwork(
      _networkChange(folder, nextNetworkSelection(folder)),
    );
  }

  bool nextNetworkSelection(NetworkFavoriteFolder folder) =>
      networkSelection(folder.id) == null
      ? folder.capabilities.contains('add')
      : networkSelection(folder.id) != true;

  Map<String, bool> _networkChange(NetworkFavoriteFolder folder, bool value) =>
      {
        ..._networkEdits,
        if (network!.singleMembership && value)
          for (final other in folders) other.id: other.id == folder.id
        else
          folder.id: value,
      };

  Set<String> _desiredFolders(
    NetworkFavoriteState state,
    Map<String, bool> edits,
  ) {
    final desired = {...?state.folderIds};
    for (final edit in edits.entries) {
      if (edit.value) {
        desired.add(edit.key);
      } else {
        desired.remove(edit.key);
      }
    }
    return desired;
  }

  bool _canApplyNetwork(Map<String, bool> edits) {
    if (networkAddOnly) {
      return edits.entries.every(
        (edit) =>
            !edit.value ||
            folders
                .firstWhere((folder) => folder.id == edit.key)
                .capabilities
                .contains('add'),
      );
    }
    return _networkStates.values.every((state) {
      final desired = _desiredFolders(state, edits);
      return folders.every((folder) {
        final before = state.folderIds?.contains(folder.id) == true;
        final after = desired.contains(folder.id);
        return before == after ||
            folder.capabilities.contains(after ? 'add' : 'remove');
      });
    });
  }

  void selectNetwork(NetworkFavoriteFolder folder, bool value) {
    if (!networkReady || networkLoading || saving) return;
    final edits = _networkChange(folder, value);
    if (!_canApplyNetwork(edits)) return;
    _mutate(() {
      _networkEdits
        ..clear()
        ..addAll(edits);
    });
  }

  bool get hasNetworkEdits =>
      networkReady &&
      (networkAddOnly
          ? _networkEdits.values.any((value) => value)
          : _networkEdits.isNotEmpty);

  Future<void> loadNetwork() async {
    if (networkSource == null || networkLoading || saving || _disposed) return;
    _mutate(() {
      networkLoading = true;
      networkReady = false;
      networkError = null;
    });
    try {
      final service =
          network ??
          await SourceFavoritesRepository.load(sources!, networkSource!);
      final loadedFolders = await service.folders();
      final ids = items.map((item) => item.identity.id).toSet().toList();
      final states = <String, NetworkFavoriteState>{};
      for (var start = 0; start < ids.length; start += 200) {
        for (final state in await service.states(
          ids.skip(start).take(200).toList(),
        )) {
          states[state.comicId] = state;
        }
      }
      if (_disposed) return;
      // Unknown membership permits explicit targets only. The source rechecks
      // state before a single-membership write; never infer removals here.
      if (ids.any((id) {
        final state = states[id];
        if (state == null) return true;
        if (state.isFavorited == null) {
          return service.singleMembership ||
              state.folderIds?.isNotEmpty == true;
        }
        if (state.isFavorited == false) {
          return state.folderIds?.isNotEmpty == true;
        }
        final folderIds = state.folderIds;
        if (folderIds == null) return false;
        return folderIds.isEmpty ||
            folderIds.any(
              (id) => !loadedFolders.any((folder) => folder.id == id),
            );
      })) {
        throw StateError('源返回的收藏状态不完整或与收藏文件夹不一致');
      }
      _mutate(() {
        network = service;
        folders = loadedFolders;
        _networkStates
          ..clear()
          ..addAll(states);
        _networkEdits.removeWhere(
          (id, _) => !folders.any((folder) => folder.id == id),
        );
        networkReady = true;
      });
    } catch (failure) {
      if (!_disposed) {
        _mutate(() => networkError = '无法加载网络收藏：$failure');
      }
    } finally {
      if (!_disposed) _mutate(() => networkLoading = false);
    }
  }

  Future<bool> save(Set<int>? localIds) async {
    if (saving) return false;
    _mutate(() {
      saving = true;
      error = null;
    });
    var localFailed = false;
    var networkFailed = false;
    var networkUncertain = false;
    if (localIds != null) {
      try {
        if (editing) {
          if (!setEquals(localIds, savedLocal)) {
            await store.setLists(items.single, localIds);
            changed = true;
          }
        } else if (localIds.isNotEmpty) {
          await store.add(items, localIds);
          changed = true;
        }
      } catch (_) {
        localFailed = true;
      }
    }
    if (hasNetworkEdits) {
      final service = network!;
      if (service.singleMembership) {
        for (final state in _networkStates.values) {
          // With unknown membership, only an explicitly selected target may
          // be submitted. Clearing that selection must not cancel a favorite.
          if (networkAddOnly && !_networkEdits.values.any((value) => value)) {
            continue;
          }
          final desired = _desiredFolders(state, _networkEdits);
          final before = {...?state.folderIds};
          if (setEquals(before, desired)) continue;
          // Even an unsuccessful write may have reached the server. Let
          // callers refresh after returning, without retrying this request.
          changed = true;
          try {
            await service.set(
              state.comicId,
              folder: desired.isEmpty
                  ? null
                  : folders.firstWhere((f) => f.id == desired.single),
            );
          } catch (_) {
            networkFailed = true;
          }
        }
      } else {
        for (final edit in _networkEdits.entries) {
          if (networkAddOnly && !edit.value) continue;
          final folder = folders.firstWhere((f) => f.id == edit.key);
          final ids = _networkStates.values
              .where(
                (state) => networkAddOnly
                    ? state.folderIds?.contains(edit.key) != true
                    : (state.folderIds?.contains(edit.key) == true) !=
                          edit.value,
              )
              .map((state) => state.comicId)
              .toList();
          if (ids.isEmpty) continue;
          changed = true;
          try {
            if (edit.value) {
              await service.add(folder, ids);
            } else {
              await service.remove(folder, ids);
            }
          } catch (failure) {
            networkFailed = true;
            networkUncertain |=
                failure is SourceException &&
                {
                  'outcomeUnknown',
                  'timeout',
                  'networkError',
                  'runtimeClosed',
                  'cancelled',
                }.contains(failure.code);
          }
        }
      }
    }
    if (_disposed) return false;
    _mutate(() {
      error = networkUncertain
          ? '${localFailed ? '本地收藏保存失败；' : ''}网络收藏结果未知，请到网站核对；未自动重试'
          : localFailed && networkFailed
          ? '收藏保存失败'
          : localFailed
          ? '本地收藏保存失败'
          : networkFailed
          ? '网络收藏保存失败'
          : null;
    });
    // The view always closes after a submission, including partial failures.
    return true;
  }

  void initialize(FavoritesSnapshot snapshot) {
    if (initialized) return;
    initialized = true;
    if (!editing) return;
    final identity = items.single.identity;
    selected.addAll(
      snapshot.memberships
          .where((m) => m.source == identity.source && m.comicId == identity.id)
          .map((m) => m.listId),
    );
    savedLocal.addAll(selected);
  }

  void selectNewNetworkFolder(Set<String> before, String name) {
    if (!networkReady) return;
    final folder = folders
        .where((f) => !before.contains(f.id) && f.name == name)
        .firstOrNull;
    if (folder != null) selectNetwork(folder, true);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
