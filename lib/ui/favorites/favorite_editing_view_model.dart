import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/favorites.dart';

/// Edits one comic's network favorites, or any number of local favorites.
class FavoriteEditingViewModel extends ChangeNotifier {
  FavoriteEditingViewModel(
    this.store,
    this.items,
    this.sources,
    this.editing, {
    this.log,
  }) : networkSource = _source(items, sources);
  final AppLog? log;
  final FavoritesRepository store;
  final List<FavoriteItem> items;
  final SourceRepository? sources;
  final bool editing;
  bool _disposed = false;
  static String? _source(List<FavoriteItem> items, SourceRepository? catalog) {
    if (items.length != 1) return null;
    final source = items.single.identity.source;
    return catalog?.registry.favoriteSources.any(
              (entry) => entry.id == source,
            ) ==
            true
        ? source
        : null;
  }

  void _mutate(VoidCallback action) {
    action();
    if (!_disposed) notifyListeners();
  }

  final selected = <int>{};
  final savedLocal = <int>{};
  final _networkEdits = <String, bool>{};
  NetworkFavoriteState? _state;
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
  bool networkCancelSelected = false;

  bool get networkPresence => network?.stateMode == 'presence';
  bool get networkAlreadyFavorited =>
      networkPresence && _state?.isFavorited == true;
  bool get canCancelNetwork =>
      networkReady &&
      !saving &&
      folders.any((folder) => folder.capabilities.contains('remove'));
  bool get networkAddOnly =>
      network?.stateMode == 'none' ||
      (network?.singleMembership == false &&
          _state?.isFavorited != false &&
          _state?.folderIds == null);

  bool networkSelection(String folderId) =>
      _networkEdits[folderId] ??
      (!networkAddOnly &&
          !networkPresence &&
          _state?.folderIds?.contains(folderId) == true);

  Map<String, bool> _networkChange(NetworkFavoriteFolder folder, bool value) =>
      {
        ..._networkEdits,
        if (network!.singleMembership && value)
          for (final other in folders) other.id: other.id == folder.id
        else
          folder.id: value,
      };

  Set<String> _desiredFolders(Map<String, bool> edits) {
    final desired = <String>{
      if (!networkAddOnly && !networkPresence) ...?_state?.folderIds,
    };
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
    if (networkPresence || networkAddOnly) {
      return edits.entries.every(
        (edit) =>
            !edit.value ||
            folders
                .firstWhere((folder) => folder.id == edit.key)
                .capabilities
                .contains('add'),
      );
    }
    final desired = _desiredFolders(edits);
    return folders.every((folder) {
      final before = _state?.folderIds?.contains(folder.id) == true;
      final after = desired.contains(folder.id);
      return before == after ||
          (folder.capabilities.contains(after ? 'add' : 'remove') &&
              (after || network!.canRemoveMemberships));
    });
  }

  bool nextNetworkSelection(NetworkFavoriteFolder folder) =>
      networkSelection(folder.id) != true;
  bool canSelectNetwork(NetworkFavoriteFolder folder) =>
      networkReady &&
      !networkLoading &&
      !saving &&
      !networkAlreadyFavorited &&
      _canApplyNetwork(_networkChange(folder, nextNetworkSelection(folder)));

  void selectNetwork(NetworkFavoriteFolder folder, bool value) {
    if (!networkReady || networkLoading || saving || networkAlreadyFavorited) {
      return;
    }
    final edits = _networkChange(folder, value);
    if (!_canApplyNetwork(edits)) return;
    _mutate(
      () => _networkEdits
        ..clear()
        ..addAll(edits),
    );
  }

  void selectNetworkCancellation(bool value) {
    if (!networkAlreadyFavorited || !canCancelNetwork) return;
    _mutate(() => networkCancelSelected = value);
  }

  bool get hasNetworkEdits =>
      networkReady &&
      error == null &&
      (networkAlreadyFavorited
          ? networkCancelSelected
          : networkAddOnly || networkPresence
          ? _networkEdits.values.any((value) => value)
          : !setEquals({
              ...?_state?.folderIds,
            }, _desiredFolders(_networkEdits)));

  Future<void> loadNetwork() async {
    if (networkSource == null || networkLoading || saving || _disposed) return;
    _mutate(() {
      networkLoading = true;
      networkReady = false;
      networkError = null;
      _networkEdits.clear();
      networkCancelSelected = false;
      _state = null;
    });
    try {
      final service =
          network ??
          await SourceFavoritesRepository.load(sources!, networkSource!);
      final loadedFolders = await service.folders();
      final state = (await service.states([items.single.identity.id])).single;
      if (_disposed) return;
      final assignments = state.folderIds;
      final contradictory =
          (state.isFavorited != true && assignments?.isNotEmpty == true) ||
          (state.isFavorited == true &&
              assignments != null &&
              assignments.isEmpty) ||
          (assignments?.any(
                (id) => !loadedFolders.any((folder) => folder.id == id),
              ) ==
              true);
      if (contradictory ||
          (service.canReadStates && state.isFavorited == null) ||
          (service.stateMode == 'membership' &&
              service.singleMembership &&
              state.isFavorited == true &&
              assignments == null)) {
        throw StateError('源返回的收藏状态不完整或与收藏文件夹不一致');
      }
      _mutate(() {
        network = service;
        folders = loadedFolders;
        _state = state;
        networkReady = true;
      });
    } catch (failure, stack) {
      log?.error(
        'favorites',
        'Load network favorites failed',
        error: failure,
        stack: stack,
        sourceId: networkSource,
      );
      if (!_disposed) _mutate(() => networkError = '无法加载网络收藏：$failure');
    } finally {
      if (!_disposed) _mutate(() => networkLoading = false);
    }
  }

  /// A failed submission is discarded. Refresh is a new read, never a replay.
  Future<void> refresh() async {
    if (saving) return;
    _mutate(() {
      error = null;
      selected.clear();
      savedLocal.clear();
      initialized = false;
      _networkEdits.clear();
      networkCancelSelected = false;
    });
    if (networkSource != null && (network != null || networkError != null)) {
      await loadNetwork();
    }
  }

  Future<bool> save(Set<int>? localIds) async {
    if (saving || error != null) return false;
    _mutate(() => saving = true);
    try {
      if (localIds != null) {
        if (editing) {
          if (!setEquals(localIds, savedLocal)) {
            await store.setLists(items.single, localIds);
            changed = true;
          }
        } else if (localIds.isNotEmpty) {
          await store.add(items, localIds);
          changed = true;
        }
      }
      if (hasNetworkEdits) {
        final service = network!;
        final id = items.single.identity.id;
        changed = true;
        if (networkAlreadyFavorited) {
          await service.set(id);
        } else if (service.singleMembership) {
          final desired = _desiredFolders(_networkEdits);
          await service.set(
            id,
            folder: desired.isEmpty
                ? null
                : folders.firstWhere((folder) => folder.id == desired.single),
          );
        } else {
          for (final edit in _networkEdits.entries) {
            final before = _state?.folderIds?.contains(edit.key) == true;
            if (networkAddOnly ? !edit.value : before == edit.value) continue;
            final folder = folders.firstWhere(
              (folder) => folder.id == edit.key,
            );
            if (edit.value) {
              await service.add(folder, [id]);
            } else {
              await service.remove(folder, [id]);
            }
          }
        }
      }
      return !_disposed;
    } catch (failure, stack) {
      log?.error(
        'favorites',
        'Save favorite membership failed',
        error: failure,
        stack: stack,
        sourceId: networkSource,
      );
      if (!_disposed) {
        _mutate(() {
          error = '收藏操作失败或结果未确认，请刷新后重试';
          _networkEdits.clear();
          networkCancelSelected = false;
          networkReady = false;
          selected.clear();
        });
      }
      return false;
    } finally {
      if (!_disposed) _mutate(() => saving = false);
    }
  }

  void initialize(FavoritesSnapshot snapshot) {
    if (initialized || error != null) return;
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
