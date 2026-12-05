import 'package:material_ui/material_ui.dart';

/// Computes a clamped zoom matrix anchored at [focalPoint] (or viewport center).
Matrix4 clampedZoomMatrix(
  TransformationController controller, {
  required double scale,
  required Size viewport,
  Offset? focalPoint,
  double minScale = 1,
  double maxScale = 4,
}) {
  final clamped = scale.clamp(minScale, maxScale);
  final point = focalPoint ?? Offset(viewport.width / 2, viewport.height / 2);
  final scene = controller.toScene(point);
  return Matrix4.identity()
    ..setEntry(0, 0, clamped)
    ..setEntry(1, 1, clamped)
    ..setEntry(
      0,
      3,
      (point.dx - scene.dx * clamped).clamp(-viewport.width * (clamped - 1), 0),
    )
    ..setEntry(
      1,
      3,
      (point.dy - scene.dy * clamped).clamp(
        -viewport.height * (clamped - 1),
        0,
      ),
    );
}

/// InteractiveViewer with clamped double-tap zoom toggling.
class ZoomableViewport extends StatefulWidget {
  const ZoomableViewport({
    super.key,
    required this.child,
    this.controller,
    this.minScale = 1,
    this.maxScale = 4,
    this.doubleTapScale = 2.5,
    this.panEnabled = true,
  });

  final Widget child;
  final TransformationController? controller;
  final double minScale;
  final double maxScale;
  final double doubleTapScale;
  final bool panEnabled;

  @override
  State<ZoomableViewport> createState() => _ZoomableViewportState();
}

class _ZoomableViewportState extends State<ZoomableViewport> {
  TransformationController? _owned;
  Offset _doubleTapPosition = Offset.zero;
  Size _viewport = Size.zero;

  TransformationController get _controller =>
      widget.controller ?? (_owned ??= TransformationController());

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    final zoomed = _controller.value.getMaxScaleOnAxis() > 1.01;
    _controller.value = clampedZoomMatrix(
      _controller,
      scale: zoomed ? widget.minScale : widget.doubleTapScale,
      viewport: _viewport,
      focalPoint: _doubleTapPosition,
      minScale: widget.minScale,
      maxScale: widget.maxScale,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      _viewport = constraints.biggest;
      return GestureDetector(
        onDoubleTapDown: (details) =>
            _doubleTapPosition = details.localPosition,
        onDoubleTap: _handleDoubleTap,
        child: InteractiveViewer(
          transformationController: _controller,
          panEnabled: widget.panEnabled,
          minScale: widget.minScale,
          maxScale: widget.maxScale,
          child: SizedBox.expand(child: widget.child),
        ),
      );
    },
  );
}
