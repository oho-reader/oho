import 'package:oho/ui/favorites/providers.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/theme.dart';
import 'package:oho/data/repositories/source_favorites.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

/// A single desired folder and a separate removal action. No checkbox toggles.
class SingleMembershipEditor extends ConsumerStatefulWidget {
  const SingleMembershipEditor({
    super.key,
    required this.service,
    required this.items,
    required this.folders,
    this.onBusy,
    this.onLoadingChanged,
    this.onErrorChanged,
    this.onChanged,
    this.removalOnly = false,
    this.enabled = true,
  });
  final SourceFavoritesRepository service;
  final List<FavoriteItem> items;
  final List<NetworkFavoriteFolder> folders;
  final ValueChanged<bool>? onBusy;
  final ValueChanged<bool>? onLoadingChanged;
  final void Function(String? error, VoidCallback retry)? onErrorChanged;
  final VoidCallback? onChanged;
  final bool removalOnly;
  final bool enabled;
  @override
  ConsumerState<SingleMembershipEditor> createState() =>
      _SingleMembershipEditorState();
}

class _SingleMembershipEditorState
    extends ConsumerState<SingleMembershipEditor> {
  late final FavoriteWriteSession _controller;
  String? _target;
  bool _initialized = false;
  bool _writing = false;
  bool _loading = false;
  String? _error;
  int _writeVersion = 0;
  @override
  void initState() {
    super.initState();
    _controller = FavoriteWriteSession(
      widget.service,
      widget.items,
      canRemove: widget.folders.any((f) => f.capabilities.contains('remove')),
    )..addListener(_changed);
    scheduleMicrotask(() {
      if (mounted) unawaited(_controller.load());
    });
  }

  @override
  void didUpdateWidget(SingleMembershipEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.canRemove = widget.folders.any(
      (f) => f.capabilities.contains('remove'),
    );
  }

  void _changed() {
    if (!mounted) return;
    if (_writing != _controller.writing) {
      _writing = _controller.writing;
      widget.onBusy?.call(_writing);
    }
    if (_loading != _controller.loading) {
      _loading = _controller.loading;
      widget.onLoadingChanged?.call(_loading);
    }
    if (_error != _controller.error) {
      _error = _controller.error;
      widget.onErrorChanged?.call(_error, _controller.load);
    }
    if (_writeVersion != _controller.writeVersion) {
      _writeVersion = _controller.writeVersion;
      ref.invalidate(networkFavoriteFoldersProvider);
      ref.invalidate(networkFavoriteComicsProvider);
      if (_controller.results.values.any(
        (r) => r.status == FavoriteWriteStatus.success,
      )) {
        widget.onChanged?.call();
      }
    }
    if (!_initialized && !_controller.loading) {
      _initialized = true;
      if (widget.items.length == 1) {
        final state = _controller.states[widget.items.single.identity.id];
        final folder =
            state?.isFavorited == true && state?.folderIds?.length == 1
            ? state!.folderIds!.single
            : null;
        if (widget.folders.any(
          (f) => f.id == folder && f.capabilities.contains('add'),
        )) {
          _target = folder;
        }
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  String _stateText(String id) {
    final state = _controller.states[id];
    if (state?.isFavorited == null) return '收藏状态未知';
    if (state!.isFavorited == false) return '未收藏';
    if (state.folderIds == null) return '已收藏，所在收藏夹未知';
    final names = state.folderIds!.map(
      (id) => widget.folders.where((f) => f.id == id).firstOrNull?.name ?? id,
    );
    return names.isEmpty ? '已收藏，无已知文件夹归属' : '已收藏：${names.join('、')}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final folder = widget.folders
        .where((f) => f.id == _target && f.capabilities.contains('add'))
        .firstOrNull;
    final oneFavorited =
        widget.items.length == 1 &&
        controller.states[widget.items.single.identity.id]?.isFavorited == true;
    final enabled = widget.enabled && !controller.busy;
    if (controller.error != null && widget.onErrorChanged == null) {
      return PageError(message: controller.error!, onRetry: controller.load);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (controller.busy && widget.onLoadingChanged == null)
          const Center(child: CircularProgressIndicator()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            widget.items.length == 1
                ? '此来源每册只能属于一个收藏夹。'
                : '已选择 ${widget.items.length} 册。每册按提交前最新状态处理；状态未知的册不会写入。批量操作可能部分成功。',
          ),
        ),
        for (final item in widget.items)
          ListTile(
            title: Text(item.title),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.loading ? '正在读取状态…' : _stateText(item.identity.id),
                ),
                for (final entry in controller.results.entries.where(
                  (entry) => entry.key.$2 == item.identity.id,
                ))
                  Text(
                    '${entry.key.$1 == null ? '取消收藏' : '目标：${widget.folders.where((f) => f.id == entry.key.$1).firstOrNull?.name ?? entry.key.$1}'}：${entry.value.message}',
                    style: TextStyle(
                      color: entry.value.status == FavoriteWriteStatus.success
                          ? null
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: enabled ? controller.load : null,
          icon: const Icon(Icons.refresh),
          label: const Text('重新读取 / 核对远程状态'),
        ),
        if (!widget.removalOnly) ...[
          for (final target in widget.folders)
            ListTile(
              title: Text(target.name),
              subtitle: target.capabilities.contains('add')
                  ? null
                  : const Text('不可写入此文件夹'),
              leading: Icon(
                _target == target.id
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
              ),
              enabled: enabled && target.capabilities.contains('add'),
              onTap: enabled && target.capabilities.contains('add')
                  ? () => setState(() => _target = target.id)
                  : null,
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: FilledButton(
              onPressed:
                  enabled && folder != null && controller.canWrite(folder.id)
                  ? () => controller.submit(folder: folder)
                  : null,
              child: Text(
                widget.items.length > 1
                    ? '逐册收藏 / 移至此文件夹'
                    : oneFavorited
                    ? '移至此文件夹'
                    : '收藏到此文件夹',
              ),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: OutlinedButton(
            style: destructiveButtonStyle(context),
            onPressed: enabled && controller.canWrite(null)
                ? () => controller.submit()
                : null,
            child: const Text('取消网络收藏'),
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('确定成功的同目标操作不会重复提交。结果未知的操作不会重试；请核对远程状态，无法确认归属时请到网站核对。'),
        ),
      ],
    );
  }
}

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

class _SingleFavoriteRemovalPage extends StatefulWidget {
  const _SingleFavoriteRemovalPage({
    required this.service,
    required this.items,
    required this.folders,
  });
  final SourceFavoritesRepository service;
  final List<FavoriteItem> items;
  final List<NetworkFavoriteFolder> folders;
  @override
  State<_SingleFavoriteRemovalPage> createState() =>
      _SingleFavoriteRemovalPageState();
}

class _SingleFavoriteRemovalPageState
    extends State<_SingleFavoriteRemovalPage> {
  bool _busy = false;
  bool _loading = false;
  String? _error;
  VoidCallback? _retry;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('取消网络收藏')),
      body: LoadingOverlay(
        loading: _busy || _loading,
        error: _error,
        onRetry: _retry,
        child: SingleChildScrollView(
          child: SingleMembershipEditor(
            service: widget.service,
            items: widget.items,
            folders: widget.folders,
            removalOnly: true,
            onBusy: (busy) => setState(() => _busy = busy),
            onLoadingChanged: (loading) => setState(() => _loading = loading),
            onErrorChanged: (error, retry) => setState(() {
              _error = error;
              _retry = retry;
            }),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('完成'),
        ),
      ),
    ),
  );
}
