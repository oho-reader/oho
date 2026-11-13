import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/reader/reader_page_image.dart';
import 'package:oho/ui/reader/chapter_image_cache.dart';
import 'package:oho/ui/reader/reader_zoom_view.dart';
import 'package:oho/ui/reader/reader_chapter_edges.dart';

/// Owns page positioning and gestures for all reading modes.
///
/// [pageIndex] is controlled by the caller. Scrolling reports changes through
/// [onPageChanged]; changing [pageIndex] externally seeks without feedback.
/// Mode changes keep the page but reset zoom and page-local positioning.
class ReaderViewport extends StatefulWidget {
  const ReaderViewport({
    super.key,
    required this.cache,
    required this.mode,
    required this.pageIndex,
    required this.onPageChanged,
    required this.onToggleControls,
    this.pageOffset = 0,
    this.onPositionChanged,
    this.controls,
    this.switchingChapter = false,
    this.hasPreviousChapter,
    this.hasNextChapter,
    this.previousChapterTitle,
    this.nextChapterTitle,
    this.onPreviousChapter,
    this.onNextChapter,
  });

  final ChapterImageCache cache;
  final ReadingMode mode;
  final int pageIndex;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onToggleControls;
  final double pageOffset;
  final ValueChanged<ReadingPosition>? onPositionChanged;
  final Widget? controls;
  final bool switchingChapter;
  final bool? hasPreviousChapter;
  final bool? hasNextChapter;
  final String? previousChapterTitle;
  final String? nextChapterTitle;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;

  @override
  State<ReaderViewport> createState() => _ReaderViewportState();
}

class _ReaderViewportState extends State<ReaderViewport> {
  late int _index;
  late PageController _pages;
  final _items = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  final _scrollOffset = ScrollOffsetController();
  double _pendingOffset = 0;
  bool _restoring = false;
  int _revision = 0;
  bool _locked = false;
  bool _atStart = false;
  bool _atEnd = false;
  int _pageDirection = 0;

  @override
  void initState() {
    super.initState();
    _index = widget.pageIndex;
    _pages = PageController(initialPage: _index);
    _pendingOffset = widget.mode == ReadingMode.continuous
        ? widget.pageOffset
        : 0;
    _positions.itemPositions.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ReaderViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cache != oldWidget.cache || widget.mode != oldWidget.mode) {
      _index = widget.pageIndex;
      _pendingOffset = widget.mode == ReadingMode.continuous
          ? widget.pageOffset
          : 0;
      _reset();
    } else if (widget.pageIndex != _index) {
      _index = widget.pageIndex;
      _pendingOffset = 0;
      if (_locked) {
        _reset();
      } else {
        final revision = _revision;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && revision == _revision) _jump();
        });
      }
    }
  }

  void _reset() {
    final oldPages = _pages;
    _pages = PageController(initialPage: _index);
    _locked = false;
    _atStart = _atEnd = false;
    _pageDirection = 0;
    _restoring = false;
    _revision++;
    // The previous PageView detaches at the end of the current frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => oldPages.dispose());
  }

  void _jump() {
    if (widget.mode == ReadingMode.continuous) {
      if (_items.isAttached) _items.jumpTo(index: _index);
    } else if (_pages.hasClients) {
      _pages.jumpToPage(_index);
    }
    _reportPosition();
  }

  void _reportPage(int index) {
    if (index == _index) return;
    _pageDirection = index > _index ? 1 : -1;
    _index = index;
    widget.onPageChanged(index);
    if (widget.mode != ReadingMode.continuous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportPosition();
      });
    }
  }

  void _reportPosition() {
    if (_pendingOffset > 0 ||
        _restoring ||
        widget.cache[_index].image == null) {
      return;
    }
    var offset = 0.0;
    var completed = _index == widget.cache.pageCount - 1;
    if (widget.mode == ReadingMode.continuous) {
      final current = _positions.itemPositions.value.where(
        (item) => item.index == _index,
      );
      if (current.isEmpty) return;
      final item = current.first;
      final extent = item.itemTrailingEdge - item.itemLeadingEdge;
      if (extent <= 0) return;
      offset = (-item.itemLeadingEdge / extent).clamp(0.0, 1.0);
      completed = _positions.itemPositions.value.any(
        (visible) =>
            visible.index == widget.cache.pageCount - 1 &&
            visible.itemLeadingEdge < 1 &&
            visible.itemTrailingEdge > 0 &&
            visible.itemTrailingEdge <= 1.001 &&
            widget.cache[visible.index].image != null,
      );
    }
    widget.onPositionChanged?.call(
      ReadingPosition(
        pageIndex: _index,
        pageOffset: offset,
        completed: completed,
      ),
    );
  }

  void _onDisplayed(int index, double width) {
    if (!mounted) return;
    if (index != _index) {
      if (widget.mode == ReadingMode.continuous) _onScroll();
      return;
    }
    if (_pendingOffset <= 0) {
      _reportPosition();
      return;
    }
    if (_restoring || !_items.isAttached) return;
    final image = widget.cache[index].image;
    if (image == null) return;
    _restoring = true;
    final revision = _revision;
    final pixels = _pendingOffset * width * image.height / image.width;
    _scrollOffset
        .animateScroll(
          offset: pixels,
          duration: const Duration(milliseconds: 1),
        )
        .then((_) {
          if (!mounted || revision != _revision) return;
          _pendingOffset = 0;
          _restoring = false;
          _onScroll();
        });
  }

  void _onScroll() {
    if (!mounted ||
        widget.mode != ReadingMode.continuous ||
        _pendingOffset > 0 ||
        _restoring) {
      return;
    }
    final visible = _positions.itemPositions.value.where(
      (item) => item.itemTrailingEdge > 0.001 && item.itemLeadingEdge < 1,
    );
    if (visible.isEmpty) return;
    final top = visible.reduce(
      (a, b) => a.itemLeadingEdge < b.itemLeadingEdge ? a : b,
    );
    final atStart = visible.any(
      (item) => item.index == 0 && item.itemLeadingEdge >= -0.001,
    );
    final atEnd = visible.any(
      (item) =>
          item.index == widget.cache.pageCount - 1 &&
          item.itemTrailingEdge <= 1.001,
    );
    if (_atStart != atStart || _atEnd != atEnd) {
      setState(() {
        _atStart = atStart;
        _atEnd = atEnd;
      });
    }
    _reportPage(top.index);
    _reportPosition();
  }

  void _onTap(double fraction) {
    if (fraction >= 0.3 && fraction <= 0.7) {
      widget.onToggleControls();
      return;
    }
    if (widget.mode == ReadingMode.continuous || _locked) return;
    final rightSide = fraction > 0.7;
    final next = widget.mode == ReadingMode.rightToLeft
        ? !rightSide
        : rightSide;
    final target = (_index + (next ? 1 : -1)).clamp(
      0,
      widget.cache.pageCount - 1,
    );
    if (target == _index) return;
    _reportPage(target);
    _jump();
  }

  @override
  void dispose() {
    _positions.itemPositions.removeListener(_onScroll);
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final continuous = widget.mode == ReadingMode.continuous;
        Widget image(BuildContext context, int index) => ReaderPageImage(
          key: ValueKey(index),
          cache: widget.cache,
          index: index,
          continuous: continuous,
          placeholderHeight: constraints.maxHeight * 0.7,
          onDisplayed: () => _onDisplayed(index, constraints.maxWidth),
        );
        return ReaderChapterEdges(
          key: ValueKey(_revision),
          mode: widget.mode,
          atStart: continuous ? _atStart : _index == 0,
          atEnd: continuous ? _atEnd : _index == widget.cache.pageCount - 1,
          pageDirection: continuous ? 0 : _pageDirection,
          locked: _locked || _restoring || _pendingOffset > 0,
          controlsVisible: widget.controls != null,
          switching: widget.switchingChapter,
          hasPrevious: widget.hasPreviousChapter,
          hasNext: widget.hasNextChapter,
          previousTitle: widget.previousChapterTitle,
          nextTitle: widget.nextChapterTitle,
          onPrevious: widget.onPreviousChapter,
          onNext: widget.onNextChapter,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ReaderZoomView(
                onScrollLockChanged: (locked) {
                  if (_locked != locked) setState(() => _locked = locked);
                },
                onTap: _onTap,
                child: continuous
                    ? ScrollablePositionedList.builder(
                        itemCount: widget.cache.pageCount,
                        itemBuilder: image,
                        initialScrollIndex: _index,
                        itemScrollController: _items,
                        scrollOffsetController: _scrollOffset,
                        itemPositionsListener: _positions,
                        padding: EdgeInsets.zero,
                        addAutomaticKeepAlives: false,
                        physics: _locked
                            ? const NeverScrollableScrollPhysics()
                            : const AlwaysScrollableScrollPhysics(
                                parent: ClampingScrollPhysics(),
                              ),
                      )
                    : Directionality(
                        textDirection: TextDirection.ltr,
                        child: PageView.builder(
                          controller: _pages,
                          reverse: widget.mode == ReadingMode.rightToLeft,
                          physics: _locked
                              ? const NeverScrollableScrollPhysics()
                              : const PageScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(
                                    parent: ClampingScrollPhysics(),
                                  ),
                                ),
                          itemCount: widget.cache.pageCount,
                          itemBuilder: image,
                          onPageChanged: _reportPage,
                        ),
                      ),
              ),
              if (widget.controls != null) widget.controls!,
            ],
          ),
        );
      },
    );
  }
}
