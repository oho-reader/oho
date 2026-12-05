import 'dart:typed_data';

import 'package:oho/ui/downloads/downloads_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/bottom_action_bar.dart';
import 'package:oho/ui/core/comics/chapter_group_selector.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/selection_controls.dart';

Future<void> openChapterDownloadPage(
  BuildContext context, {
  required ComicSummary comic,
  required ChapterDirectory directory,
  required DownloadRepository downloads,
  Uint8List? cover,
}) async {
  if (comic.readingMode == 'gallery') {
    await ChapterDownloadsViewModel.enqueueGallery(
      downloads,
      comic,
      cover: cover,
    );
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ChapterDownloadPage(
        comic: comic,
        directory: directory,
        downloads: downloads,
        cover: cover,
      ),
    ),
  );
}

class ChapterDownloadPage extends StatefulWidget {
  const ChapterDownloadPage({
    super.key,
    required this.comic,
    required this.directory,
    required this.downloads,
    this.cover,
  });

  final ComicSummary comic;
  final ChapterDirectory directory;
  final DownloadRepository downloads;
  final Uint8List? cover;

  @override
  State<ChapterDownloadPage> createState() => _ChapterDownloadPageState();
}

class _ChapterDownloadPageState extends State<ChapterDownloadPage> {
  late final _viewModel = ChapterDownloadsViewModel(
    widget.comic,
    widget.directory,
    widget.downloads,
    cover: widget.cover,
  );
  @override
  void initState() {
    super.initState();
    _viewModel.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _viewModel.removeListener(_changed);
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (await _viewModel.save() && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_viewModel.saving,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('选择下载章节'),
        actions: selectionControlButtons(
          compact: false,
          selectAllTooltip: widget.directory.hasGroups ? '全选当前分组' : '全选',
          clearTooltip: widget.directory.hasGroups ? '取消选择当前分组' : '全不选',
          invertTooltip: widget.directory.hasGroups ? '反选当前分组' : '反选',
          onSelectAll: _viewModel.saving || !widget.directory.complete
              ? null
              : () => setState(() {
                  _viewModel.selected.addAll(
                    _viewModel.visible
                        .where(_viewModel.available)
                        .map((c) => c.id),
                  );
                }),
          onClear: _viewModel.saving
              ? null
              : () => setState(() {
                  _viewModel.selected.removeAll(
                    _viewModel.visible.map((c) => c.id),
                  );
                }),
          onInvert: _viewModel.saving
              ? null
              : () => setState(() {
                  final inverted = _viewModel.visible
                      .where(
                        (c) =>
                            _viewModel.available(c) &&
                            !_viewModel.selected.contains(c.id),
                      )
                      .map((c) => c.id)
                      .toSet();
                  _viewModel.selected
                    ..removeAll(_viewModel.visible.map((c) => c.id))
                    ..addAll(inverted);
                }),
        ),
      ),
      body: LoadingOverlay(
        loading: _viewModel.loading || _viewModel.saving,
        error: _viewModel.error == null ? null : '操作失败：$_viewModel.error',
        onRetry: () =>
            widget.directory.complete ? _confirm() : _viewModel.load(),
        child: Column(
          children: [
            if (widget.directory.hasGroups)
              ChapterGroupSelector(
                groups: widget.directory.groups,
                selected: _viewModel.group,
                onSelected: _viewModel.saving || _viewModel.loading
                    ? null
                    : (id) => setState(() {
                        _viewModel.selectedGroup = id;
                        _viewModel.hasSelectedGroup = true;
                      }),
              ),
            if (!widget.directory.complete)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text('目录尚未加载完整'),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: _viewModel.visible.length,
                itemBuilder: (context, index) {
                  final chapter = _viewModel.visible[index];
                  final available = _viewModel.available(chapter);
                  return CheckboxListTile(
                    controlAffinity: ListTileControlAffinity.trailing,
                    title: Text(chapter.title),
                    subtitle: available
                        ? null
                        : Text(
                            widget.downloads.contains(
                                  widget.comic.identity,
                                  chapter.id,
                                )
                                ? '已下载'
                                : '已在下载队列',
                          ),
                    value:
                        available && _viewModel.selected.contains(chapter.id),
                    onChanged: !available || _viewModel.saving
                        ? null
                        : (value) => setState(() {
                            if (value == true) {
                              _viewModel.selected.add(chapter.id);
                            } else {
                              _viewModel.selected.remove(chapter.id);
                            }
                          }),
                  );
                },
              ),
            ),
            if (!widget.directory.complete)
              IconButton(
                tooltip: _viewModel.error == null ? '加载更多章节' : '重试',
                onPressed: _viewModel.loading || _viewModel.saving
                    ? null
                    : _viewModel.load,
                icon: Icon(
                  _viewModel.error == null ? Icons.expand_more : Icons.refresh,
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _viewModel.error != null
          ? null
          : BottomActionBar(
              onCancel: _viewModel.saving ? null : () => Navigator.pop(context),
              onConfirm:
                  _viewModel.saving || _viewModel.selectedChapters.isEmpty
                  ? null
                  : _confirm,
              confirmLabel: '下载（${_viewModel.selectedChapters.length}）',
            ),
    ),
  );
}
