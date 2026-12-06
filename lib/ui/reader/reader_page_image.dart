import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/reader/chapter_image_cache.dart';

/// Displays a retained image synchronously. Requests and decoded image ownership
/// live in ChapterImageCache, so removing this widget never discards loaded content.
class ReaderPageImage extends StatefulWidget {
  const ReaderPageImage({
    super.key,
    required this.cache,
    required this.index,
    required this.continuous,
    required this.placeholderHeight,
    this.onDisplayed,
  });

  final ChapterImageCache cache;
  final int index;
  final bool continuous;
  final double placeholderHeight;
  final VoidCallback? onDisplayed;

  @override
  State<ReaderPageImage> createState() => _ReaderPageImageState();
}

class _ReaderPageImageState extends State<ReaderPageImage> {
  ui.Image? _reportedImage;

  @override
  void didUpdateWidget(ReaderPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cache != widget.cache || oldWidget.index != widget.index) {
      _reportedImage = null;
    }
  }

  Widget _placeholder(Widget child) => SizedBox(
    height: widget.continuous ? widget.placeholderHeight : double.infinity,
    width: double.infinity,
    child: Center(child: child),
  );

  Widget _error(Object error) => _placeholder(
    Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.broken_image_outlined,
            color: Colors.white70,
            size: 40,
          ),
          const SizedBox(height: 12),
          Text(
            '第 ${widget.index + 1} 页加载失败',
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 8),
          Text(
            '$error',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: () => widget.cache.retry(widget.index),
            child: const Text('重试'),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    widget.cache.load(widget.index);
    final slot = widget.cache[widget.index];
    return ListenableBuilder(
      listenable: slot,
      builder: (context, child) {
        final image = slot.image;
        if (image == null) {
          _reportedImage = null;
          return slot.error != null
              ? _error(slot.error!)
              : _placeholder(const CircularProgressIndicator());
        }
        if (widget.onDisplayed != null && !identical(_reportedImage, image)) {
          _reportedImage = image;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onDisplayed!();
          });
        }
        final pixels = RawImage(image: image, fit: BoxFit.contain);
        return Semantics(
          label: '第 ${widget.index + 1} 页',
          image: true,
          child: widget.continuous
              ? AspectRatio(
                  aspectRatio: image.width / image.height,
                  child: pixels,
                )
              : SizedBox.expand(child: pixels),
        );
      },
    );
  }
}
