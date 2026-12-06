import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/app_theme.dart';

/// Long-press delay before a reorder drag starts (shorter than kLongPressTimeout).
const Duration reorderDragStartDelay = Duration(milliseconds: 220);

/// Highlights the entire item when one of its drag regions is pressed.
/// Interactive controls stay outside those regions and keep their own feedback.
class ReorderablePressFeedback extends StatefulWidget {
  const ReorderablePressFeedback({super.key, required this.child});

  final Widget child;

  @override
  State<ReorderablePressFeedback> createState() =>
      _ReorderablePressFeedbackState();
}

class _ReorderablePressFeedbackState extends State<ReorderablePressFeedback> {
  final _pointers = <int>{};

  void press(int pointer) {
    if (_pointers.contains(pointer)) return;
    setState(() => _pointers.add(pointer));
  }

  void release(int pointer) {
    if (!_pointers.contains(pointer)) return;
    setState(() => _pointers.remove(pointer));
  }

  @override
  Widget build(BuildContext context) => _PressScope(
    feedback: this,
    child: Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (_pointers.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(color: reorderPressColor(context)),
            ),
          ),
      ],
    ),
  );
}

class _PressScope extends InheritedWidget {
  const _PressScope({required this.feedback, required super.child});

  final _ReorderablePressFeedbackState feedback;

  @override
  bool updateShouldNotify(_PressScope oldWidget) => false;
}

/// Adds immediate press feedback without claiming taps or scroll gestures.
class ReorderablePressRegion extends StatefulWidget {
  const ReorderablePressRegion({
    super.key,
    required this.index,
    required this.child,
    this.enabled = true,
  });

  final int index;
  final Widget child;
  final bool enabled;

  @override
  State<ReorderablePressRegion> createState() => _ReorderablePressRegionState();
}

class _ReorderablePressRegionState extends State<ReorderablePressRegion> {
  final _starts = <int, Offset>{};

  _ReorderablePressFeedbackState get _feedback =>
      context.getInheritedWidgetOfExactType<_PressScope>()!.feedback;

  void _release(int pointer) {
    if (_starts.remove(pointer) != null) _feedback.release(pointer);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      if (!widget.enabled || event.buttons != kPrimaryButton) return;
      _starts[event.pointer] = event.position;
      _feedback.press(event.pointer);
    },
    onPointerMove: (event) {
      final start = _starts[event.pointer];
      if (start != null && (event.position - start).distance > kTouchSlop) {
        _release(event.pointer);
      }
    },
    onPointerUp: (event) => _release(event.pointer),
    onPointerCancel: (event) => _release(event.pointer),
    child: _ShortDelayReorderableDragStartListener(
      index: widget.index,
      enabled: widget.enabled,
      delay: reorderDragStartDelay,
      child: widget.child,
    ),
  );
}

class _ShortDelayReorderableDragStartListener
    extends ReorderableDragStartListener {
  const _ShortDelayReorderableDragStartListener({
    required super.child,
    required super.index,
    required this.delay,
    super.enabled,
  });

  final Duration delay;

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(delay: delay, debugOwner: this);
}

/// List-level callback: only a recognized reorder produces tactile feedback.
void reorderStarted(int index) => HapticFeedback.selectionClick();

class ReorderDragHandle extends StatelessWidget {
  const ReorderDragHandle({super.key, this.padding});

  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    const handle = Tooltip(
      message: '拖动排序',
      triggerMode: TooltipTriggerMode.manual,
      child: Icon(Icons.drag_handle),
    );
    return padding == null ? handle : Padding(padding: padding!, child: handle);
  }
}

class ReorderableActionTile extends StatelessWidget {
  const ReorderableActionTile({
    super.key,
    required this.index,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.handlePadding,
  });

  final int index;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? handlePadding;

  @override
  Widget build(BuildContext context) {
    Widget content = Row(
      children: [
        Expanded(
          child: ReorderablePressRegion(
            index: index,
            child: ListTile(
              leading: ReorderDragHandle(padding: handlePadding),
              title: title,
              subtitle: subtitle,
            ),
          ),
        ),
        if (trailing != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: trailing!,
          ),
      ],
    );
    if (onTap != null) {
      content = InkWell(
        onTap: onTap,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        child: content,
      );
    }
    return ReorderablePressFeedback(child: content);
  }
}
