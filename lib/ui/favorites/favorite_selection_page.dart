import 'package:oho/ui/favorites/favorite_editing_view_model.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/favorites/favorite_management.dart';
import 'package:oho/ui/favorites/favorite_folder_dialogs.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

Future<bool> openAddToFavorites(
  BuildContext context,
  FavoritesRepository store,
  List<FavoriteItem> items, {
  AppLog? log,
}) => _openFavoriteSelection(
  context,
  store,
  items,
  log: log,
); // Batch entry is local-only.

Future<bool> openEditFavoriteLists(
  BuildContext context,
  FavoritesRepository store,
  FavoriteItem item, {
  AppLog? log,
  SourceRepository? sources,
}) => _openFavoriteSelection(
  context,
  store,
  [item],
  log: log,
  sources: sources,
  editing: true,
);

Future<bool> _openFavoriteSelection(
  BuildContext context,
  FavoritesRepository store,
  List<FavoriteItem> items, {
  AppLog? log,
  SourceRepository? sources,
  bool editing = false,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FavoriteSelectionPage(
          store: store,
          log: log,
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
    this.log,
    this.sources,
    this.editing = false,
  });

  final AppLog? log;
  final FavoritesRepository store;
  final List<FavoriteItem> items;
  final SourceRepository? sources;
  final bool editing;

  @override
  State<FavoriteSelectionPage> createState() => _FavoriteSelectionPageState();
}

class _FavoriteSelectionPageState extends State<FavoriteSelectionPage> {
  bool _networkSelected = false;
  late var _stream = widget.store.watch();
  int _localGeneration = 0;
  late final _viewModel = FavoriteEditingViewModel(
    widget.store,
    widget.items,
    widget.sources,
    widget.editing,
    log: widget.log,
  );
  @override
  void initState() {
    super.initState();
    _viewModel.addListener(_modelChanged);
  }

  void _modelChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _viewModel.removeListener(_modelChanged);
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _save(Set<int>? ids) async {
    if (!await _viewModel.save(ids) || !mounted) return;
    Navigator.pop(context, _viewModel.changed);
  }

  Future<void> _create() async {
    final id = await showFavoriteListEditor(context, widget.store);
    if (id != null && mounted) setState(() => _viewModel.selected.add(id));
  }

  Future<void> _createNetwork() async {
    final before = _viewModel.folders.map((f) => f.id).toSet();
    final name = await editNetworkFolderName(context, _viewModel.network!);
    if (name == null || !mounted) return;
    await _viewModel.loadNetwork();
    if (!mounted) return;
    _viewModel.selectNewNetworkFolder(before, name);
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
    if (_viewModel.network?.canCreate == true)
      _sectionHeader(
        '网络收藏',
        '新建文件夹',
        _viewModel.saving ||
                !_viewModel.networkReady ||
                _viewModel.networkLoading
            ? null
            : _createNetwork,
      )
    else
      ListTile(
        title: Text('网络收藏', style: Theme.of(context).textTheme.titleMedium),
      ),
    if (_viewModel.networkLoading)
      const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      )
    else if (_viewModel.networkError != null)
      PageError(
        message: _viewModel.networkError!,
        retryLabel: '刷新',
        onRetry: _viewModel.saving ? null : _viewModel.loadNetwork,
      ),
    if (_viewModel.networkReady &&
        !_viewModel.networkLoading &&
        _viewModel.networkAlreadyFavorited)
      CheckboxListTile(
        title: const Text('已收藏'),
        subtitle: const Text('取消勾选以取消网络收藏'),
        value: !_viewModel.networkCancelSelected,
        onChanged: _viewModel.canCancelNetwork
            ? (value) => _viewModel.selectNetworkCancellation(value != true)
            : null,
      ),
    if (_viewModel.networkReady &&
        !_viewModel.networkLoading &&
        !_viewModel.networkAlreadyFavorited)
      for (final folder in _viewModel.folders)
        CheckboxListTile(
          controlAffinity: ListTileControlAffinity.trailing,
          title: Text(folder.name),
          value: _viewModel.networkSelection(folder.id),
          onChanged: _viewModel.canSelectNetwork(folder)
              ? (_) => _viewModel.selectNetwork(
                  folder,
                  _viewModel.nextNetworkSelection(folder),
                )
              : null,
        ),
  ];

  @override
  Widget build(BuildContext context) => StreamBuilder<FavoritesSnapshot>(
    key: ValueKey(_localGeneration),
    stream: _stream,
    builder: (context, snapshot) {
      if (snapshot.hasData) _viewModel.initialize(snapshot.data!);
      final lists = snapshot.data?.lists ?? <FavoriteList>[];
      final selected = _viewModel.selected.intersection(
        lists.map((list) => list.id).toSet(),
      );
      final localReady = snapshot.hasData && !snapshot.hasError;
      final canSave =
          !_viewModel.saving &&
          ((localReady && (widget.editing || selected.isNotEmpty)) ||
              _viewModel.hasNetworkEdits);
      final pageError = _viewModel.error ?? snapshot.error;
      return PopScope(
        canPop: !_viewModel.saving,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.editing ? '编辑收藏列表' : '添加到收藏')),
          body: LoadingOverlay(
            loading:
                _viewModel.saving || (!snapshot.hasData && !snapshot.hasError),
            error: pageError,
            retryLabel: '刷新',
            onRetry: pageError != null
                ? () async {
                    setState(() {
                      _localGeneration++;
                      _stream = widget.store.watch();
                    });
                    await _viewModel.refresh();
                  }
                : null,
            child: Column(
              children: [
                if (_viewModel.networkSource != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('本地')),
                        ButtonSegment(value: true, label: Text('网络')),
                      ],
                      selected: {_networkSelected},
                      onSelectionChanged: _viewModel.saving
                          ? null
                          : (values) async {
                              setState(() => _networkSelected = values.single);
                              if (_networkSelected &&
                                  !_viewModel.networkReady &&
                                  _viewModel.networkError == null) {
                                await _viewModel.loadNetwork();
                              }
                            },
                    ),
                  ),
                Expanded(
                  child: ListView(
                    children: [
                      if (_networkSelected)
                        ..._networkSection()
                      else ...[
                        _sectionHeader(
                          '本地收藏',
                          '新建列表',
                          _viewModel.saving ? null : _create,
                        ),
                        if (snapshot.hasData)
                          for (final list in lists)
                            CheckboxListTile(
                              controlAffinity: ListTileControlAffinity.trailing,
                              title: Text(list.name),
                              value: selected.contains(list.id),
                              onChanged: _viewModel.saving
                                  ? null
                                  : (value) => setState(() {
                                      if (value == true) {
                                        _viewModel.selected.add(list.id);
                                      } else {
                                        _viewModel.selected.remove(list.id);
                                      }
                                    }),
                            ),
                      ],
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
                            onPressed: _viewModel.saving
                                ? null
                                : () => Navigator.pop(context, false),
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
                            child: const Text('保存'),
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

Future<bool> Function(Set<String>)? favoriteAddAction(
  BuildContext context,
  WidgetRef ref,
  List<ComicListEntry> entries,
) {
  final target = ref.watch(favoritesRepositoryProvider);
  if (target == null) return null;
  final log = ref.read(appLogProvider);
  return (ids) => openAddToFavorites(context, target, [
    for (final entry in entries)
      if (entry.selectionIds.any(ids.contains) && entry.identity != null)
        FavoriteItem(entry.identity!, entry.title, summary: entry.summary),
  ], log: log);
}
