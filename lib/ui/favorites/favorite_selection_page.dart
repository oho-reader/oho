import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/favorites/favorites.dart';
import '../../services/source/catalog.dart';
import '../../services/favorites/network_favorites.dart';
import '../shared/favorite_dialogs.dart';
import '../shared/loading_overlay.dart';
import 'favorite_management.dart';
import 'single_network_favorites.dart';

Future<bool> openAddToFavorites(
  BuildContext context,
  Favorites store,
  List<FavoriteItem> items, {
  SourceService? sources,
}) => _openFavoriteSelection(context, store, items, sources: sources);

Future<bool> openEditFavoriteLists(
  BuildContext context,
  Favorites store,
  FavoriteItem item, {
  SourceService? sources,
}) => _openFavoriteSelection(
  context,
  store,
  [item],
  sources: sources,
  editing: true,
);

Future<bool> _openFavoriteSelection(
  BuildContext context,
  Favorites store,
  List<FavoriteItem> items, {
  SourceService? sources,
  bool editing = false,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FavoriteSelectionPage(
          store: store,
          items: items,
          sources: sources,
          editing: editing,
        ),
      ),
    ) ??
    false;

class FavoriteSelectionPage extends StatefulWidget {
  const FavoriteSelectionPage({
    super.key,
    required this.store,
    required this.items,
    this.sources,
    this.editing = false,
  });

  final Favorites store;
  final List<FavoriteItem> items;
  final SourceService? sources;
  final bool editing;

  @override
  State<FavoriteSelectionPage> createState() => _FavoriteSelectionPageState();
}

class _FavoriteSelectionPageState extends State<FavoriteSelectionPage> {
  late var _stream = widget.store.watch();
  final _selected = <int>{};
  final _savedLocal = <int>{};
  final _selectedNetwork = <String>{};
  // Only acknowledgements from this session, never remote membership state.
  final _savedNetwork = <String>{};
  late final String? _networkSource;
  NetworkFavorites? _network;
  List<NetworkFavoriteFolder> _folders = [];
  bool _networkLoading = false;
  bool _networkStatesLoading = false;
  bool _networkReady = false;
  String? _networkError;
  String? _networkStateError;
  VoidCallback? _retryNetworkState;
  bool _initialized = false;
  bool _saving = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final sources = widget.items.map((item) => item.identity.source).toSet();
    _networkSource =
        sources.length == 1 &&
            widget.sources?.model.favoriteSources.any(
                  (source) => source.id == sources.single,
                ) ==
                true
        ? sources.single
        : null;
    if (_networkSource != null) _loadNetwork();
  }

  Future<void> _loadNetwork() async {
    setState(() {
      _networkLoading = true;
      _networkReady = false;
      _networkError = null;
    });
    try {
      final service =
          _network ??
          NetworkFavorites(await widget.sources!.load(_networkSource!));
      final folders = await service.folders();
      if (!mounted) return;
      setState(() {
        _network = service;
        _folders = folders;
        _networkReady = true;
        _selectedNetwork.retainAll(
          folders.where((f) => f.capabilities.contains('add')).map((f) => f.id),
        );
      });
    } catch (error) {
      if (mounted) setState(() => _networkError = '无法加载网络收藏：$error');
    } finally {
      if (mounted) setState(() => _networkLoading = false);
    }
  }

  Future<void> _create() async {
    final id = await showFavoriteListEditor(context, widget.store);
    if (id != null && mounted) setState(() => _selected.add(id));
  }

  Future<void> _createNetwork() async {
    final before = _folders.map((f) => f.id).toSet();
    final name = await editNetworkFolderName(context, _network!);
    if (name == null || !mounted) return;
    await _loadNetwork();
    if (!mounted || !_networkReady) return;
    if (_network!.singleMembership) return;
    setState(() {
      _selectedNetwork.addAll(
        _folders
            .where(
              (f) =>
                  !before.contains(f.id) &&
                  f.name == name &&
                  f.capabilities.contains('add'),
            )
            .map((f) => f.id),
      );
    });
  }

  Future<void> _save(Set<int>? localIds) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final errors = <String>[];
    if (localIds != null) {
      try {
        if (widget.editing) {
          if (!setEquals(localIds, _savedLocal)) {
            await widget.store.setLists(widget.items.single, localIds);
            _changed = true;
          }
        } else {
          final pending = localIds.difference(_savedLocal);
          if (pending.isNotEmpty) {
            await widget.store.add(widget.items, pending);
            _changed = true;
          }
        }
        if (widget.editing) _savedLocal.clear();
        _savedLocal.addAll(localIds);
      } catch (error) {
        errors.add('本地收藏保存失败：$error');
      }
    }
    if (!_networkReady && _selectedNetwork.isNotEmpty) {
      errors.add('网络收藏尚未加载成功，请重试网络收藏。');
    } else if (_networkReady && _network?.singleMembership != true) {
      final ids = widget.items.map((item) => item.identity.id).toList();
      for (final folder in _folders) {
        if (!_selectedNetwork.contains(folder.id) ||
            _savedNetwork.contains(folder.id)) {
          continue;
        }
        try {
          await _network!.add(folder, ids);
          _savedNetwork.add(folder.id);
          _changed = true;
        } catch (error) {
          errors.add('网络收藏“${folder.name}”添加失败：$error');
        }
      }
    }
    if (!mounted) return;
    if (errors.isEmpty) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = '${errors.join('\n')}\n已成功的操作不会回滚，重试不会重复提交已成功的操作。';
      });
    }
  }

  Widget _sectionHeader(String title, String tooltip, VoidCallback? onCreate) =>
      ListTile(
        title: Text(title, style: Theme.of(context).textTheme.titleMedium),
        trailing: IconButton(
          tooltip: tooltip,
          onPressed: onCreate,
          icon: const Icon(Icons.add),
        ),
      );

  List<Widget> _networkSection() => [
    const Divider(),
    if (_network?.canCreate == true)
      _sectionHeader(
        '网络收藏',
        '新建文件夹',
        _saving || !_networkReady || _networkLoading ? null : _createNetwork,
      )
    else
      ListTile(
        title: Text('网络收藏', style: Theme.of(context).textTheme.titleMedium),
      ),
    if (_networkReady && _folders.isEmpty)
      const Padding(padding: EdgeInsets.all(16), child: Text('暂无网络收藏文件夹')),
    if (_network?.singleMembership == true)
      SingleNetworkFavorites(
        service: _network!,
        items: widget.items,
        folders: _folders,
        enabled: !_saving && _networkReady && !_networkLoading,
        onBusy: (busy) {
          if (mounted) setState(() => _saving = busy);
        },
        onLoadingChanged: (loading) {
          if (mounted) setState(() => _networkStatesLoading = loading);
        },
        onErrorChanged: (error, retry) {
          if (mounted) {
            setState(() {
              _networkStateError = error;
              _retryNetworkState = retry;
            });
          }
        },
        onChanged: () {
          if (mounted) setState(() => _changed = true);
        },
      ),
    if (_network?.singleMembership != true)
      for (final folder in _folders)
        CheckboxListTile(
          controlAffinity: ListTileControlAffinity.trailing,
          title: Text(folder.name),
          value: _selectedNetwork.contains(folder.id),
          onChanged:
              _saving ||
                  _networkLoading ||
                  !_networkReady ||
                  !folder.capabilities.contains('add') ||
                  _savedNetwork.contains(folder.id)
              ? null
              : (value) => setState(() {
                  if (value == true) {
                    _selectedNetwork.add(folder.id);
                  } else {
                    _selectedNetwork.remove(folder.id);
                  }
                }),
        ),
  ];

  @override
  Widget build(BuildContext context) => StreamBuilder<FavoritesSnapshot>(
    stream: _stream,
    builder: (context, snapshot) {
      if (!_initialized && snapshot.hasData) {
        _initialized = true;
        if (widget.editing) {
          final identity = widget.items.single.identity;
          _selected.addAll(
            snapshot.data!.memberships
                .where(
                  (m) =>
                      m.source == identity.source && m.comicId == identity.id,
                )
                .map((m) => m.listId),
          );
          _savedLocal.addAll(_selected);
        }
      }
      final lists = snapshot.data?.lists ?? <FavoriteList>[];
      final selected = _selected.intersection(
        lists.map((list) => list.id).toSet(),
      );
      final localReady = snapshot.hasData && !snapshot.hasError;
      final canSave =
          !_saving &&
          ((localReady && (widget.editing || selected.isNotEmpty)) ||
              (_networkReady &&
                  _network?.singleMembership != true &&
                  _selectedNetwork.isNotEmpty) ||
              _changed);
      final pageError =
          _error ?? snapshot.error ?? _networkError ?? _networkStateError;
      return PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.editing ? '编辑收藏列表' : '添加到收藏')),
          body: LoadingOverlay(
            loading:
                _saving ||
                _networkLoading ||
                _networkStatesLoading ||
                (!snapshot.hasData && !snapshot.hasError),
            error: pageError,
            onRetry: _error != null
                ? () => setState(() => _error = null)
                : snapshot.hasError
                ? () => setState(() => _stream = widget.store.watch())
                : _networkError != null
                ? _loadNetwork
                : _retryNetworkState,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      _sectionHeader('本地收藏', '新建列表', _saving ? null : _create),
                      if (!snapshot.hasData)
                        const SizedBox.shrink()
                      else if (lists.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('暂无收藏列表'),
                        )
                      else
                        for (final list in lists)
                          CheckboxListTile(
                            controlAffinity: ListTileControlAffinity.trailing,
                            title: Text(list.name),
                            value: selected.contains(list.id),
                            onChanged: _saving
                                ? null
                                : (value) => setState(() {
                                    if (value == true) {
                                      _selected.add(list.id);
                                    } else {
                                      _selected.remove(list.id);
                                    }
                                  }),
                          ),
                      if (_networkSource != null) ..._networkSection(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: pageError != null
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _saving
                                ? null
                                : () => Navigator.pop(context, _changed),
                            child: const Text('取消'),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: FilledButton(
                            onPressed: canSave
                                ? () => _save(
                                    localReady &&
                                            (widget.editing ||
                                                selected.isNotEmpty)
                                        ? selected
                                        : null,
                                  )
                                : null,
                            child: Text(
                              _network?.singleMembership == true && _changed
                                  ? '完成'
                                  : widget.editing
                                  ? '保存'
                                  : '添加',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
