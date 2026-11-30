import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/data/services/images/gallery.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

class ComicCoverPage extends StatefulWidget {
  const ComicCoverPage({super.key, required this.load, this.log});
  final AppLog? log;

  final Future<Uint8List?> Function() load;

  @override
  State<ComicCoverPage> createState() => _CoverImagePageState();
}

class _CoverImagePageState extends State<ComicCoverPage> {
  late Future<Uint8List?> _bytes;
  final _transform = TransformationController();
  Offset _doubleTapPosition = Offset.zero;
  bool _saving = false;

  Future<Uint8List?> _load() async {
    try {
      final bytes = await widget.load();
      if (bytes == null) throw StateError('Cover bytes unavailable');
      return bytes;
    } catch (error, stack) {
      widget.log?.error(
        'comic',
        'Load full-size cover failed',
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  @override
  void initState() {
    super.initState();
    _bytes = _load();
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _doubleTap() {
    if (_transform.value.getMaxScaleOnAxis() > 1.01) {
      _transform.value = Matrix4.identity();
      return;
    }
    const scale = 2.5;
    _transform.value = Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(0, 3, -_doubleTapPosition.dx * (scale - 1))
      ..setEntry(1, 3, -_doubleTapPosition.dy * (scale - 1));
  }

  Future<void> _save(Uint8List bytes) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await saveImageToGallery(bytes);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已保存到相册')));
      }
    } catch (error, stack) {
      widget.log?.error(
        'gallery',
        'Save cover to gallery failed',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) {
      final bytes = snapshot.hasError ? null : snapshot.data;
      return Scaffold(
        appBar: AppBar(
          actions: [
            IconButton(
              tooltip: _saving ? '保存中' : '下载',
              onPressed: bytes == null || _saving ? null : () => _save(bytes),
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_outlined),
            ),
          ],
        ),
        body: SafeArea(
          child: snapshot.connectionState == ConnectionState.waiting
              ? const Center(child: CircularProgressIndicator())
              : bytes == null
              ? PageError(
                  message: snapshot.hasError
                      ? '封面加载失败：${snapshot.error}'
                      : '封面加载失败',
                  onRetry: () => setState(() {
                    _bytes = _load();
                    _transform.value = Matrix4.identity();
                  }),
                )
              : GestureDetector(
                  onDoubleTapDown: (details) =>
                      _doubleTapPosition = details.localPosition,
                  onDoubleTap: _doubleTap,
                  child: InteractiveViewer(
                    transformationController: _transform,
                    minScale: 1,
                    maxScale: 4,
                    child: SizedBox.expand(
                      child: Image(
                        image: comicImageProvider(bytes),
                        fit: BoxFit.contain,
                        errorBuilder: (_, error, _) => PageError(
                          message: '封面无法显示：$error',
                          onRetry: () => setState(() => _bytes = _load()),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      );
    },
  );
}
