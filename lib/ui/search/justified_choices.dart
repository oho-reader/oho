import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Wraps choices at their natural widths and fills every row except the last.
class JustifiedChoices extends MultiChildRenderObjectWidget {
  const JustifiedChoices({super.key, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderJustifiedChoices(Directionality.of(context));

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _RenderJustifiedChoices).textDirection = Directionality.of(
      context,
    );
  }
}

class _ChoiceParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderJustifiedChoices extends RenderBox
    with
        ContainerRenderObjectMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        >,
        RenderBoxContainerDefaultsMixin<
          RenderBox,
          ContainerBoxParentData<RenderBox>
        > {
  _RenderJustifiedChoices(this._textDirection);

  static const _spacing = 8.0;
  TextDirection _textDirection;

  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! ContainerBoxParentData<RenderBox>) {
      child.parentData = _ChoiceParentData();
    }
  }

  Size _layout(BoxConstraints constraints, {required bool dry}) {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    Size measure(RenderBox child, BoxConstraints constraints) {
      if (dry) return child.getDryLayout(constraints);
      child.layout(constraints, parentUsesSize: true);
      return child.size;
    }

    final rows = <List<({RenderBox child, Size size})>>[];
    var row = <({RenderBox child, Size size})>[];
    var rowWidth = 0.0;
    var naturalWidth = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final size = measure(child, childConstraints);
      final nextWidth = rowWidth + (row.isEmpty ? 0 : _spacing) + size.width;
      if (row.isNotEmpty && nextWidth > constraints.maxWidth) {
        rows.add(row);
        naturalWidth = math.max(naturalWidth, rowWidth);
        row = [];
        rowWidth = 0;
      }
      rowWidth += (row.isEmpty ? 0 : _spacing) + size.width;
      row.add((child: child, size: size));
    }
    if (row.isNotEmpty) {
      rows.add(row);
      naturalWidth = math.max(naturalWidth, rowWidth);
    }

    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : constraints.constrainWidth(naturalWidth);
    var y = 0.0;
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      final usedWidth = row.fold<double>(
        _spacing * (row.length - 1),
        (sum, item) => sum + item.size.width,
      );
      final extra = index == rows.length - 1
          ? 0.0
          : math.max(0.0, width - usedWidth) / row.length;
      var x = 0.0;
      var height = 0.0;
      for (final item in row) {
        final size = extra == 0
            ? item.size
            : measure(
                item.child,
                BoxConstraints.tightFor(width: item.size.width + extra),
              );
        if (!dry) {
          final data =
              item.child.parentData! as ContainerBoxParentData<RenderBox>;
          data.offset = Offset(
            _textDirection == TextDirection.ltr ? x : width - x - size.width,
            y,
          );
        }
        x += size.width + _spacing;
        height = math.max(height, size.height);
      }
      y += height;
    }
    return constraints.constrain(Size(width, y));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _layout(constraints, dry: true);

  @override
  void performLayout() => size = _layout(constraints, dry: false);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
