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

  @override
  State<ReaderChapterEdges> createState() => _ReaderChapterEdgesState();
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
      setState(() {
        _blocked = true;
        _eligible = 0;
        _pull = 0;
      });
      return;
    }
    _blocked = widget.locked || widget.switching || !_enabled;
    _eligible = _selected != 0 && _at(_selected) ? _selected : 0;
    _movement = Offset.zero;
    _pull = 0;
  }

  void _move(PointerMoveEvent event) {
    if (_blocked || _pointers.length != 1) return;
    _movement += event.delta;
    final continuous = widget.mode == ReadingMode.continuous;
    final primary = continuous ? _movement.dy : _movement.dx;
    final cross = continuous ? _movement.dx : _movement.dy;
    if (primary.abs() < 8 || primary.abs() < cross.abs()) return;
    final delta = continuous ? event.delta.dy : event.delta.dx;
    final forwardSign = widget.mode == ReadingMode.rightToLeft ? 1 : -1;
    setState(() {
      if (delta != 0) _direction = delta * forwardSign > 0 ? 1 : -1;
      _selected = _at(_direction) ? _direction : 0;
      if (continuous && _eligible != 0 && _at(_eligible)) {
        _pull = (_pull - delta * _eligible).clamp(0.0, double.infinity);
      } else {
        _pull = 0;
      }
    });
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
        _selected == direction &&
        _at(direction) &&
        _has(direction) == true &&
        _pull >= _threshold;
    if (!cancelled &&
        !_blocked &&
        _selected != 0 &&
        _has(_selected) == false &&
        _movement.distance > 24) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_selected < 0 ? '已是第一章' : '已是最后一章')),
      );
    }
    setState(() {
      _pull = 0;
      _eligible = 0;
    });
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
    final showPull =
        _pull > 0 &&
        _eligible != 0 &&
        _has(_eligible) == true &&
        !widget.controlsVisible;
    final label = _eligible < 0 ? '上一章' : '下一章';
    return Scaffold(
      backgroundColor: Colors.transparent,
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
      body: Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: (event) => _up(event, cancelled: true),
            child: widget.child,
          ),
          if (showPull)
            Positioned(
              top: _eligible < 0 ? 24 : null,
              bottom: _eligible > 0 ? 24 : null,
              left: 64,
              right: 64,
              child: IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xE6222222),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        _pull >= _threshold
                            ? '松开进入$label'
                            : '继续${_eligible < 0 ? '下' : '上'}拉进入$label',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
