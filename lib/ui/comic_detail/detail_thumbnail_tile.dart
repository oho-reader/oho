import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../services/comics/thumbnails.dart';
import '../../services/reader/images.dart';

class DetailThumbnailTile extends StatefulWidget {
  const DetailThumbnailTile({
    super.key,
    required this.thumbnails,
    required this.item,
    required this.onOpen,
  });
  final DetailThumbnails thumbnails;
  final ComicThumbnailTarget item;
  final void Function(ComicThumbnailTarget) onOpen;
  @override
  State<DetailThumbnailTile> createState() => _DetailThumbnailTileState();
}

class _DetailThumbnailTileState extends State<DetailThumbnailTile> {
  late Future<Uint8List> _bytes = widget.thumbnails.bytes(widget.item);
  Uint8List? _encoded;
  ImageProvider? _image;

  void _retry() {
    _image?.evict();
    _image = null;
    _encoded = null;
    widget.thumbnails.invalidate(widget.item);
    setState(() => _bytes = widget.thumbnails.bytes(widget.item));
  }

  @override
  void dispose() {
    _image?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(4),
    child: AspectRatio(
      aspectRatio: 0.7,
      child: FutureBuilder<Uint8List>(
        future: _bytes,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return TextButton(onPressed: _retry, child: const Text('重试'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!identical(_encoded, snapshot.data)) {
            _encoded = snapshot.data;
            _image = ResizeImage.resizeIfNeeded(
              240,
              null,
              comicImageProvider(_encoded!),
            );
          }
          return InkWell(
            onTap: () => widget.onOpen(widget.item),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image(
                  image: _image!,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      TextButton(onPressed: _retry, child: const Text('重试')),
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Text('${widget.item.pageIndex + 1}'),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
