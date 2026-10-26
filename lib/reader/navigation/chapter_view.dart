import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../../preferences/reader/settings.dart';
import '../loading/chapter_cache.dart';
import '../viewport/page_image.dart';
import '../viewport/zoom_view.dart';

/// Owns page positioning and gestures for all reading modes.
///
/// [pageIndex] is controlled by the caller. Scrolling reports changes through
/// [onPageChanged]; changing [pageIndex] externally seeks without feedback.
/// Mode changes keep the page but reset zoom and page-local positioning.
class ChapterView extends StatefulWidget {
  const ChapterView({
    super.key,
    required this.cache,
    required this.mode,
    required this.pageIndex,
    required this.onPageChanged,
    required this.onToggleControls,
  });

  final ChapterCache cache;
  final ReadingMode mode;
  final int pageIndex;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onToggleControls;

  @override
  State<ChapterView> createState() => _ChapterViewState();
}

class _ChapterViewState extends State<ChapterView> {
  late int _index;
  late PageController _pages;
  final _items = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  int _revision = 0;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _index = widget.pageIndex;
    _pages = PageController(initialPage: _index);
    _positions.itemPositions.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(ChapterView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cache != oldWidget.cache || widget.mode != oldWidget.mode) {
      _index = widget.pageIndex;
      _reset();
    } else if (widget.pageIndex != _index) {
      _index = widget.pageIndex;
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
  }

  void _reportPage(int index) {
    if (index == _index) return;
    _index = index;
    widget.onPageChanged(index);
  }

  void _onScroll() {
    if (!mounted || widget.mode != ReadingMode.continuous) return;
    final visible = _positions.itemPositions.value.where(
      (item) => item.itemTrailingEdge > 0.001 && item.itemLeadingEdge < 1,
    );
    if (visible.isEmpty) return;
    final top = visible.reduce(
      (a, b) => a.itemLeadingEdge < b.itemLeadingEdge ? a : b,
    );
    _reportPage(top.index);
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
        Widget image(BuildContext context, int index) => PageImage(
          key: ValueKey(index),
          cache: widget.cache,
          index: index,
          continuous: continuous,
          placeholderHeight: constraints.maxHeight * 0.7,
        );
        return ZoomView(
          key: ValueKey(_revision),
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
                  itemPositionsListener: _positions,
                  padding: EdgeInsets.zero,
                  addAutomaticKeepAlives: false,
                  physics: _locked
                      ? const NeverScrollableScrollPhysics()
                      : const ClampingScrollPhysics(),
                )
              : Directionality(
                  textDirection: TextDirection.ltr,
                  child: PageView.builder(
                    controller: _pages,
                    reverse: widget.mode == ReadingMode.rightToLeft,
                    physics: _locked
                        ? const NeverScrollableScrollPhysics()
                        : const PageScrollPhysics(),
                    itemCount: widget.cache.pageCount,
                    itemBuilder: image,
                    onPageChanged: _reportPage,
                  ),
                ),
        );
      },
    );
  }
}
