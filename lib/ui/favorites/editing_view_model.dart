import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/favorites.dart';
import 'package:oho/data/repositories/source_favorites.dart';
import 'package:oho/data/repositories/sources/repository.dart';
import 'package:oho/domain/favorites.dart';

class FavoriteEditingViewModel extends ChangeNotifier {
  FavoriteEditingViewModel(this.store, this.items, this.sources, this.editing)
    : networkSource = _source(items, sources) {
    if (networkSource != null) unawaited(loadNetwork());
  }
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
  final selectedNetwork = <String>{};
  // Only acknowledgements from this session, never remote membership state.
  final savedNetwork = <String>{};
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

  Future<void> loadNetwork() async {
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
      if (_disposed) return;
      _mutate(() {
        network = service;
        folders = loadedFolders;
        networkReady = true;
        selectedNetwork.retainAll(
          folders.where((f) => f.capabilities.contains('add')).map((f) => f.id),
        );
      });
    } catch (error) {
      if (!_disposed) _mutate(() => networkError = '无法加载网络收藏：$error');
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
    final errors = <String>[];
    if (localIds != null) {
      try {
        if (editing) {
          if (!setEquals(localIds, savedLocal)) {
            await store.setLists(items.single, localIds);
            changed = true;
          }
        } else {
          final pending = localIds.difference(savedLocal);
          if (pending.isNotEmpty) {
            await store.add(items, pending);
            changed = true;
          }
        }
        if (editing) savedLocal.clear();
        savedLocal.addAll(localIds);
      } catch (error) {
        errors.add('本地收藏保存失败：$error');
      }
    }
    if (!networkReady && selectedNetwork.isNotEmpty) {
      errors.add('网络收藏尚未加载成功，请重试网络收藏。');
    } else if (networkReady && network?.singleMembership != true) {
      final ids = items.map((item) => item.identity.id).toList();
      for (final folder in folders) {
        if (!selectedNetwork.contains(folder.id) ||
            savedNetwork.contains(folder.id)) {
          continue;
        }
        try {
          await network!.add(folder, ids);
          savedNetwork.add(folder.id);
          changed = true;
        } catch (error) {
          errors.add('网络收藏“${folder.name}”添加失败：$error');
        }
      }
    }
    if (_disposed) return false;
    if (errors.isEmpty) {
      return true;
    } else {
      _mutate(() {
        saving = false;
        error = '${errors.join('\n')}\n已成功的操作不会回滚，重试不会重复提交已成功的操作。';
      });
    }
    return false;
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
    if (!networkReady || network!.singleMembership) return;
    selectedNetwork.addAll(
      folders
          .where(
            (f) =>
                !before.contains(f.id) &&
                f.name == name &&
                f.capabilities.contains('add'),
          )
          .map((f) => f.id),
    );
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
