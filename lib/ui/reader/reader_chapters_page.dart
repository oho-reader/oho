import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/core/comics/downloaded_chapter_icon.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/ui/core/comics/chapter_group_selector.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';

Future<String?> openReaderChapters(
  BuildContext context,
  ChapterDirectory directory,
  String current, {
  required ComicIdentity comic,
}) => Navigator.of(context).push<String>(
  MaterialPageRoute(
    builder: (_) => ReaderChaptersPage(
      comic: comic,
      directory: directory,
      current: current,
    ),
  ),
);

class ReaderChaptersPage extends ConsumerStatefulWidget {
  const ReaderChaptersPage({
    super.key,
    required this.comic,
    required this.directory,
    required this.current,
  });
  final ComicIdentity comic;
  final ChapterDirectory directory;
  final String current;
  @override
  ConsumerState<ReaderChaptersPage> createState() => _ChapterPageState();
}

class _ChapterPageState extends ConsumerState<ReaderChaptersPage> {
  bool _loading = false;
  final _descendingGroups = <String?>{};
  String? _selectedGroup;
  bool _groupInitialized = false;
  Object? _error;

  String? get _group => _groupInitialized
      ? _selectedGroup
      : widget.directory.groups.keys.firstOrNull;
  bool get _descending => _descendingGroups.contains(_group);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool all = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final log = ref.read(appLogProvider);
    try {
      if (all) {
        await widget.directory.loadAll();
      } else {
        do {
          await widget.directory.loadNext();
        } while (mounted &&
            !widget.directory.complete &&
            !widget.directory.items.any((c) => c.id == widget.current));
        if (mounted && widget.directory.hasGroups) {
          await widget.directory.loadAll();
        }
      }
    } catch (error, stack) {
      log.error(
        'reader',
        'Load reader chapter directory failed',
        error: error,
        stack: stack,
        sourceId: widget.comic.source,
      );
      if (mounted) _error = error;
    } finally {
      if (mounted) {
        if (!_groupInitialized) {
          final current = widget.directory.items
              .where((c) => c.id == widget.current)
              .firstOrNull;
          if (current != null || widget.directory.complete) {
            _selectedGroup =
                current?.groupId ?? widget.directory.groups.keys.firstOrNull;
            // A current ungrouped chapter belongs to the default tab.
            if (current != null) _selectedGroup = current.groupId;
            _groupInitialized = true;
          }
        }
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.directory.groupItems(_group);
    final ordered = _descending ? items.reversed.toList() : items;
    final downloadedChapterIds = ref.watch(
      downloadedChapterIdsProvider(widget.comic.key),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('章节'),
        actions: [
          TextButton(
            onPressed: _loading
                ? null
                : () async {
                    if (!_descending && !widget.directory.complete) {
                      await _load(all: true);
                    }
                    if (mounted && _error == null) {
                      setState(() {
                        if (_descending) {
                          _descendingGroups.remove(_group);
                        } else {
                          _descendingGroups.add(_group);
                        }
                      });
                    }
                  },
            child: Text(_descending ? '倒序' : '正序'),
          ),
        ],
      ),
      body: SafeArea(
        child: LoadingOverlay(
          loading: _loading,
          error: _error == null ? null : '加载失败：$_error',
          onRetry: _load,
          child: Column(
            children: [
              if (widget.directory.hasGroups)
                ChapterGroupSelector(
                  groups: widget.directory.groups,
                  selected: _group,
                  onSelected: _loading
                      ? null
                      : (id) => setState(() {
                          _selectedGroup = id;
                          _groupInitialized = true;
                        }),
                ),
              Expanded(
                child: ordered.isEmpty || (_loading && !_groupInitialized)
                    ? const SizedBox.shrink()
                    : _ChapterList(
                        key: ValueKey((_group, _descending, _groupInitialized)),
                        chapters: ordered,
                        current: widget.current,
                        downloadedChapterIds: downloadedChapterIds,
                      ),
              ),
              if (!widget.directory.complete)
                TextButton(
                  onPressed: _loading ? null : _load,
                  child: Text(_error == null ? '加载更多' : '重试'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChapterList extends StatefulWidget {
  const _ChapterList({
    super.key,
    required this.chapters,
    required this.current,
    required this.downloadedChapterIds,
  });

  final Set<String> downloadedChapterIds;
  final List<ChapterInfo> chapters;
  final String current;

  @override
  State<_ChapterList> createState() => _ChapterListState();
}

class _ChapterListState extends State<_ChapterList> {
  bool _ready = false;
  bool _positionScheduled = false;
  bool _fromStart = false;

  void _preparePosition(BuildContext context) {
    if (_positionScheduled) return;
    _positionScheduled = true;
    final position = Scrollable.of(context).position;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A directory that fits on screen must start at the top. The indexed
      // viewport otherwise preserves its anchor and leaves space above it.
      if (!_fromStart &&
          widget.current != widget.chapters.first.id &&
          position.minScrollExtent == position.maxScrollExtent) {
        setState(() {
          _fromStart = true;
          _positionScheduled = false;
        });
        return;
      }
      // The indexed list can initially place the target past its scroll bounds.
      // Clamp before revealing it instead of showing the ballistic correction.
      if (position.outOfRange) {
        position.jumpTo(
          position.pixels.clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      }
      setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = widget.chapters.indexWhere(
      (c) => c.id == widget.current,
    );
    final colors = Theme.of(context).colorScheme;
    return Opacity(
      opacity: _ready ? 1 : 0,
      child: ScrollablePositionedList.builder(
        key: ValueKey(_fromStart),
        initialScrollIndex: _fromStart || currentIndex < 0 ? 0 : currentIndex,
        initialAlignment: !_fromStart && currentIndex > 0 ? 0.5 : 0,
        itemCount: widget.chapters.length,
        itemBuilder: (_, index) => Builder(
          builder: (context) {
            _preparePosition(context);
            final chapter = widget.chapters[index];
            return ListTile(
              title: Text(chapter.title),
              trailing: widget.downloadedChapterIds.contains(chapter.id)
                  ? const DownloadedChapterIcon()
                  : null,
              selected: chapter.id == widget.current,
              selectedColor: colors.primary,
              selectedTileColor: colors.primaryContainer,
              onTap: () => Navigator.pop(context, chapter.id),
            );
          },
        ),
      ),
    );
  }
}
