import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/images/comic_thumbnails.dart';
import 'package:oho/data/services/images/decoder.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/thumbnail_feedback.dart';

class DetailThumbnailTile extends StatefulWidget {
  const DetailThumbnailTile({
    super.key,
    required this.thumbnails,
    required this.item,
    required this.onOpen,
  });
  final ComicThumbnails thumbnails;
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(4),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 0.7,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: FutureBuilder<Uint8List>(
              future: _bytes,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return ThumbnailFeedback(
                    error: snapshot.error,
                    onRetry: _retry,
                  );
                }
                if (!snapshot.hasData) {
                  return const SizedBox.expand();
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
                  child: Image(
                    image: _image!,
                    fit: BoxFit.contain,
                    errorBuilder: (_, error, _) =>
                        ThumbnailFeedback(error: error, onRetry: _retry),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${widget.item.pageIndex + 1}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}
