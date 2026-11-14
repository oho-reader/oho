import 'package:material_ui/material_ui.dart';

/// Zooms the viewport; temporary zoom can also pan through a continuous list.
class ReaderZoomView extends StatefulWidget {
  const ReaderZoomView({
    super.key,
    required this.child,
    required this.onScrollLockChanged,
    required this.onTap,
    required this.onToggleControls,
    this.doubleTapZoom = true,
    this.longPressZoom = false,
    this.onTemporaryZoomChanged,
    this.onTemporaryScroll,
  });

  final Widget child;
  final ValueChanged<bool> onScrollLockChanged;
  final ValueChanged<Offset> onTap;
  final VoidCallback onToggleControls;
  final bool doubleTapZoom;
  final bool longPressZoom;
  final ValueChanged<bool>? onTemporaryZoomChanged;
  final ValueChanged<double>? onTemporaryScroll;

  @override
  State<ReaderZoomView> createState() => _ZoomViewState();
}

class _ZoomViewState extends State<ReaderZoomView> {
  static const _scale = 2.5;
  final _transform = TransformationController();
  Offset _doubleTapPosition = Offset.zero;
  Offset _lastLongPressOffset = Offset.zero;
  Size _size = Size.zero;
  bool _zoomed = false;
  bool _scrollLocked = false;
  bool _temporary = false;
  bool _wasTemporary = false;
  Matrix4? _beforeTemporary;
  final _pointers = <int>{};

  @override
  void initState() {
    super.initState();
    _transform.addListener(_updateZoom);
  }

  @override
  void didUpdateWidget(ReaderZoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.longPressZoom && _temporary) _endTemporary();
  }

  void _updateZoom() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (_zoomed == zoomed) return;
    setState(() => _zoomed = zoomed);
    _reportScrollLock();
  }

  void _reportScrollLock() {
    final locked = _temporary || _zoomed || _pointers.length > 1;
    if (locked == _scrollLocked) return;
    _scrollLocked = locked;
    widget.onScrollLockChanged(locked);
  }

  void _pointerUp(PointerEvent event) {
    _pointers.remove(event.pointer);
    if (_temporary) _endTemporary();
    _reportScrollLock();
  }

  Matrix4 _at(Offset point) => Matrix4.identity()
    ..setEntry(0, 0, _scale)
    ..setEntry(1, 1, _scale)
    ..setEntry(0, 3, -point.dx * (_scale - 1))
    ..setEntry(1, 3, -point.dy * (_scale - 1));

  void _doubleTap() {
    if (_wasTemporary || _pointers.length > 1) return;
    if (!widget.doubleTapZoom) {
      widget.onToggleControls();
      widget.onToggleControls();
      return;
    }
    _transform.value = _zoomed ? Matrix4.identity() : _at(_doubleTapPosition);
  }

  void _startTemporary(LongPressStartDetails details) {
    if (_zoomed || _pointers.length != 1) return;
    _beforeTemporary = _transform.value.clone();
    _temporary = _wasTemporary = true;
    _lastLongPressOffset = Offset.zero;
    widget.onTemporaryZoomChanged?.call(true);
    _transform.value = _at(details.localPosition);
    _reportScrollLock();
  }

  void _moveTemporary(LongPressMoveUpdateDetails details) {
    if (!_temporary) return;
    final delta = details.localOffsetFromOrigin - _lastLongPressOffset;
    _lastLongPressOffset = details.localOffsetFromOrigin;
    final matrix = _transform.value.clone();
    final x = matrix.entry(0, 3) + delta.dx;
    final y = matrix.entry(1, 3) + delta.dy;
    final clampedY = y.clamp(-_size.height * (_scale - 1), 0.0);
    matrix.setEntry(0, 3, x.clamp(-_size.width * (_scale - 1), 0.0));
    matrix.setEntry(1, 3, clampedY);
    _transform.value = matrix;
    // Continue beyond the currently painted viewport only in continuous mode.
    final overflow = y - clampedY;
    if (overflow != 0) widget.onTemporaryScroll?.call(-overflow / _scale);
  }

  void _endTemporary() {
    if (!_temporary) return;
    _temporary = false;
    _transform.value = _beforeTemporary!;
    _beforeTemporary = null;
    widget.onTemporaryZoomChanged?.call(false);
    _reportScrollLock();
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
        _size = constraints.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            if (_wasTemporary || _pointers.length > 1) return;
            widget.onTap(
              Offset(
                details.localPosition.dx / _size.width,
                details.localPosition.dy / _size.height,
              ),
            );
          },
          onDoubleTapDown: (details) =>
              _doubleTapPosition = details.localPosition,
          onDoubleTap: _doubleTap,
          onLongPressStart: widget.longPressZoom ? _startTemporary : null,
          onLongPressMoveUpdate: widget.longPressZoom ? _moveTemporary : null,
          onLongPressEnd: widget.longPressZoom ? (_) => _endTemporary() : null,
          onLongPressCancel: widget.longPressZoom ? _endTemporary : null,
          child: Listener(
            onPointerDown: (event) {
              if (_pointers.isEmpty && _wasTemporary) {
                setState(() => _wasTemporary = false);
              }
              _pointers.add(event.pointer);
              if (_pointers.length > 1) _endTemporary();
              // Lock the list before pinch movement can win its drag arena.
              _reportScrollLock();
            },
            onPointerUp: _pointerUp,
            onPointerCancel: _pointerUp,
            child: InteractiveViewer(
              transformationController: _transform,
              minScale: 1,
              maxScale: 4,
              panEnabled: _zoomed && !_temporary,
              scaleEnabled: !_temporary && !_wasTemporary,
              child: SizedBox.expand(child: widget.child),
            ),
          ),
        );
      },
    );
  }
}
