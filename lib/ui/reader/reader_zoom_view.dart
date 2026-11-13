import 'package:material_ui/material_ui.dart';

/// Zooms the viewport without changing the underlying list's scroll position.
class ReaderZoomView extends StatefulWidget {
  const ReaderZoomView({
    super.key,
    required this.child,
    required this.onScrollLockChanged,
    required this.onTap,
  });

  final Widget child;
  final ValueChanged<bool> onScrollLockChanged;
  final void Function(double horizontalFraction) onTap;

  @override
  State<ReaderZoomView> createState() => _ZoomViewState();
}

class _ZoomViewState extends State<ReaderZoomView> {
  final _transform = TransformationController();
  Offset _doubleTapPosition = Offset.zero;
  bool _zoomed = false;
  bool _scrollLocked = false;
  final _pointers = <int>{};

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateZoom);
  }

  void _updateZoom() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (_zoomed == zoomed) return;
    setState(() => _zoomed = zoomed);
    _reportScrollLock();
  }

  void _reportScrollLock() {
    final locked = _zoomed || _pointers.length > 1;
    if (locked == _scrollLocked) return;
    _scrollLocked = locked;
    widget.onScrollLockChanged(locked);
  }

  void _pointerUp(PointerEvent event) {
    _pointers.remove(event.pointer);
    _reportScrollLock();
  }

  void _doubleTap() {
    if (_zoomed) {
      _transform.value = Matrix4.identity();
      return;
    }
    const scale = 2.5;
    final point = _doubleTapPosition;
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(0, 3, -point.dx * (scale - 1))
      ..setEntry(1, 3, -point.dy * (scale - 1));
  }

  @override
  void dispose() {
    _transform.removeListener(_updateZoom);
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) =>
              widget.onTap(details.localPosition.dx / constraints.maxWidth),
          onDoubleTapDown: (details) =>
              _doubleTapPosition = details.localPosition,
          onDoubleTap: _doubleTap,
          child: Listener(
            onPointerDown: (event) {
              _pointers.add(event.pointer);
              // Remove the list's one-finger drag recognizer before pinch
              // movement starts, so it cannot win the scale gesture arena.
              _reportScrollLock();
            },
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerUp,
            child: InteractiveViewer(
              transformationController: _transform,
              minScale: 1,
              maxScale: 4,
              panEnabled: _zoomed,
              child: SizedBox.expand(child: widget.child),
            ),
          ),
        );
      },
    );
  }
}
