import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/favorites/favorite_providers.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

Future<void> openSingleFavoriteRemoval(
  BuildContext context,
  SourceFavoritesRepository service,
  List<FavoriteItem> items,
  List<NetworkFavoriteFolder> folders,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _SingleFavoriteRemovalPage(
      service: service,
      items: items,
      folders: folders,
    ),
  ),
);

class _SingleFavoriteRemovalPage extends ConsumerStatefulWidget {
  const _SingleFavoriteRemovalPage({
    required this.service,
    required this.items,
    required this.folders,
  });
  final SourceFavoritesRepository service;
  final List<FavoriteItem> items;
  final List<NetworkFavoriteFolder> folders;
  @override
  ConsumerState<_SingleFavoriteRemovalPage> createState() =>
      _SingleFavoriteRemovalPageState();
}

class _SingleFavoriteRemovalPageState
    extends ConsumerState<_SingleFavoriteRemovalPage> {
  late final _session = FavoriteWriteSession(
    widget.service,
    widget.items,
    canRemove: widget.folders.any((f) => f.capabilities.contains('remove')),
  );
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    unawaited(_load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    await _session.load();
    if (!mounted) return;
    _session.canRemove = _session.states.values
        .where((state) => state.isFavorited == true)
        .every(
          (state) =>
              state.folderIds?.isNotEmpty == true &&
              state.folderIds!.every(
                (id) => widget.folders.any(
                  (folder) =>
                      folder.id == id && folder.capabilities.contains('remove'),
                ),
              ),
        );
    setState(() => _loaded = true);
  }

  Future<void> _remove() async {
    final messenger = ScaffoldMessenger.of(context);
    await _session.submit();
    if (!mounted) return;
    ref.invalidate(networkFavoriteFoldersProvider);
    ref.invalidate(networkFavoriteComicsProvider);
    final failed = _session.results.values.any(
      (result) => result.status != FavoriteWriteStatus.success,
    );
    Navigator.pop(context);
    if (failed) {
      messenger.showSnackBar(const SnackBar(content: Text('网络收藏移除失败')));
    }
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unknown = widget.items.any(
      (item) => _session.states[item.identity.id]?.isFavorited == null,
    );
    return PopScope(
      canPop: !_session.writing,
      child: Scaffold(
        appBar: AppBar(title: const Text('取消网络收藏')),
        body: !_loaded || _session.busy
            ? const Center(child: CircularProgressIndicator())
            : _session.error != null || unknown
            ? PageError(
                message: _session.error ?? '无法加载网络收藏：源未返回明确的收藏状态',
                onRetry: _load,
              )
            : ListView(
                children: [
                  for (final item in widget.items)
                    ListTile(title: Text(item.title)),
                ],
              ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _session.writing
                        ? null
                        : () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: FilledButton(
                    style: destructiveButtonStyle(context, filled: true),
                    onPressed: _loaded && !unknown && _session.canWrite(null)
                        ? _remove
                        : null,
                    child: const Text('移除'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
