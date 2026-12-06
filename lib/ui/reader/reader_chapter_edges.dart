import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/core/app_floating_action_button.dart';

/// Boundary gestures and controls, independent of chapter loading and progress.
class ReaderChapterEdges extends StatefulWidget {
  const ReaderChapterEdges({
    super.key,
    required this.child,
    required this.mode,
    required this.atStart,
    required this.atEnd,
    this.pageDirection = 0,
    required this.locked,
    required this.controlsVisible,
    required this.switching,
    this.onPrevious,
    this.onNext,
    this.hasPrevious,
    this.hasNext,
    this.previousTitle,
    this.nextTitle,
  });

  final Widget child;
  final ReadingMode mode;
  final bool atStart;
  final bool atEnd;
  final int pageDirection;
  final bool locked;
  final bool controlsVisible;
  final bool switching;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool? hasPrevious;
  final bool? hasNext;
  final String? previousTitle;
  final String? nextTitle;

  @override
  State<ReaderChapterEdges> createState() => _ReaderChapterEdgesState();
}

/// A closing chapter gap consumes drag distance before pages can scroll back.
class _ChapterPullPhysics extends ScrollPhysics {
  const _ChapterPullPhysics(this.consume, {super.parent});

  final double Function(double) consume;

  @override
  _ChapterPullPhysics applyTo(ScrollPhysics? ancestor) =>
      _ChapterPullPhysics(consume, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      super.applyPhysicsToUserOffset(position, consume(offset));
}

class _ReaderChapterEdgesState extends State<ReaderChapterEdges> {
  static const _threshold = 80.0;
  final _pointers = <int>{};
  int _direction = 0;
  int _selected = 0;
  int _eligible = 0;
  double _pull = 0;
  Offset _movement = Offset.zero;
  bool _blocked = false;

  bool _at(int direction) => direction < 0 ? widget.atStart : widget.atEnd;
  bool? _has(int direction) =>
      direction < 0 ? widget.hasPrevious : widget.hasNext;
  bool get _enabled => widget.onPrevious != null || widget.onNext != null;
  bool get _continuous => widget.mode == ReadingMode.continuous;
  int get _forwardSign => widget.mode == ReadingMode.rightToLeft ? 1 : -1;

  @override
  void didUpdateWidget(ReaderChapterEdges oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.mode != oldWidget.mode) {
      _direction = _selected = _eligible = 0;
      _pull = 0;
      _blocked = true;
    }
    if (widget.locked || widget.switching) {
      _eligible = 0;
      _pull = 0;
      _blocked = true;
    }
    if (widget.pageDirection != oldWidget.pageDirection) {
      _direction = widget.pageDirection;
    }
    _selected = _direction != 0 && _at(_direction) ? _direction : 0;
  }

  void _down(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length > 1) {
      _blocked = true;
    } else {
      _blocked = widget.locked || widget.switching || !_enabled;
      _movement = Offset.zero;
    }
    if (_eligible != 0 || _pull != 0) {
      setState(() {
        _eligible = 0;
        _pull = 0;
      });
    }
  }

  void _move(PointerMoveEvent event) {
    if (_blocked || _pointers.length != 1) return;
    _movement += event.delta;
    final primary = _continuous ? _movement.dy : _movement.dx;
    final cross = _continuous ? _movement.dx : _movement.dy;
    if (primary.abs() < 8 || primary.abs() < cross.abs()) return;
    final delta = _continuous ? event.delta.dy : event.delta.dx;
    final nextDirection = delta != 0
        ? (delta * _forwardSign > 0 ? 1 : -1)
        : _direction;
    final nextSelected = _at(nextDirection) ? nextDirection : 0;
    if (nextDirection == _direction && nextSelected == _selected) return;
    _direction = nextDirection;
    if (nextSelected == _selected) return;
    setState(() {
      _selected = nextSelected;
    });
  }

  double _consumePull(double delta) {
    if (_pull == 0) return delta;
    final remaining = _pull - delta * _eligible;
    final unconsumed = remaining < 0 ? -remaining * _eligible : 0.0;
    setState(() {
      _pull = remaining.clamp(0.0, double.infinity);
      if (_pull == 0) _eligible = 0;
    });
    return unconsumed;
  }

  bool _overscroll(OverscrollNotification notification) {
    if (_blocked ||
        _pointers.length != 1 ||
        _eligible != 0 ||
        notification.depth != 0 ||
        notification.dragDetails == null ||
        notification.metrics.axis !=
            (_continuous ? Axis.vertical : Axis.horizontal)) {
      return false;
    }
    final direction = notification.overscroll < 0 ? -1 : 1;
    if (!_at(direction)) return false;
    // Start only from actual overscroll, never from ordinary page movement.
    setState(() {
      _eligible = direction;
      _pull = notification.overscroll.abs();
    });
    return false;
  }

  void _up(PointerEvent event, {bool cancelled = false}) {
    _pointers.remove(event.pointer);
    final direction = _eligible;
    final switchChapter =
        !cancelled &&
        !_blocked &&
        !widget.locked &&
        !widget.switching &&
        direction != 0 &&
        _at(direction) &&
        _has(direction) == true &&
        _pull >= _threshold;
    if (_pull != 0 || _eligible != 0) {
      setState(() {
        _pull = 0;
        _eligible = 0;
      });
    }
    if (switchChapter) {
      (direction < 0 ? widget.onPrevious : widget.onNext)?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final showButton =
        _enabled &&
        _selected != 0 &&
        _has(_selected) == true &&
        !widget.controlsVisible &&
        !widget.locked;
    final label = _eligible < 0 ? '上一章' : '下一章';
    final title = _eligible < 0 ? widget.previousTitle : widget.nextTitle;
    final message = _has(_eligible) == false
        ? (_eligible < 0 ? '已是第一章' : '已是最后一章')
        : _has(_eligible) == null
        ? '正在查找$label'
        : _pull >= _threshold
        ? '松开进入$label'
        : '继续拉动进入$label';
    return Scaffold(
      backgroundColor: Colors.black,
      floatingActionButton: showButton
          ? AppFloatingActionButton(
              heroTag: 'reader-chapter',
              tooltip: _selected < 0 ? '上一章' : '下一章',
              icon: _selected < 0 ? Icons.skip_previous : Icons.skip_next,
              onPressed: widget.switching
                  ? null
                  : (_selected < 0 ? widget.onPrevious : widget.onNext),
            )
          : null,
      body: Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: (event) => _up(event, cancelled: true),
        child: NotificationListener<OverscrollNotification>(
          onNotification: _overscroll,
          child: ClipRect(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final extent = _continuous
                    ? constraints.maxHeight
                    : constraints.maxWidth;
                final offset =
                    _pull.clamp(0.0, extent / 2) * _eligible * _forwardSign;
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: offset),
                  duration: Duration(milliseconds: _pull > 0 ? 0 : 180),
                  curve: Curves.easeOut,
                  builder: (context, displacement, child) => Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_pull > 0 && displacement != 0)
                        Positioned(
                          top: _continuous && displacement < 0 ? null : 0,
                          bottom: _continuous && displacement > 0 ? null : 0,
                          left: !_continuous && displacement < 0 ? null : 0,
                          right: !_continuous && displacement > 0 ? null : 0,
                          height: _continuous ? displacement.abs() : null,
                          width: _continuous ? null : displacement.abs(),
                          child: IgnorePointer(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(
                                  width: _continuous
                                      ? constraints.maxWidth - 32
                                      : (displacement.abs() - 16).clamp(
                                          1.0,
                                          constraints.maxWidth,
                                        ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        message,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                        ),
                                      ),
                                      if (_has(_eligible) == true &&
                                          title != null) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Transform.translate(
                        offset: _continuous
                            ? Offset(0, displacement)
                            : Offset(displacement, 0),
                        child: child,
                      ),
                    ],
                  ),
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context).copyWith(
                      overscroll: false,
                      physics: _ChapterPullPhysics(
                        _consumePull,
                        parent: ScrollConfiguration.of(context)
                            .getScrollPhysics(context),
                      ),
                    ),
                    child: widget.child,
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
