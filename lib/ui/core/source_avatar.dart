import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/images/decoder.dart';

/// Resolves avatars with source cookies and headers, retaining a fixed slot.
class SourceAvatar extends ConsumerStatefulWidget {
  const SourceAvatar({super.key, required this.sourceId, this.url});
  final String sourceId;
  final String? url;
  @override
  ConsumerState<SourceAvatar> createState() => _SourceAvatarState();
}

class _SourceAvatarState extends ConsumerState<SourceAvatar> {
  Future<Uint8List>? _bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _bytes = widget.url == null || widget.url!.trim().isEmpty
        ? null
        : ref
              .read(comicRepositoryProvider)
              .sourceImage(widget.sourceId, widget.url!);
  }

  @override
  void didUpdateWidget(SourceAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceId != widget.sourceId || oldWidget.url != widget.url) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(Icons.person_outline, color: colors.onSurfaceVariant),
    );
    return SizedBox(
      width: 40,
      height: 40,
      child: ClipOval(
        child: FutureBuilder<Uint8List>(
          future: _bytes,
          builder: (_, snapshot) {
            if (snapshot.connectionState != ConnectionState.done ||
                !snapshot.hasData ||
                snapshot.hasError) {
              return placeholder;
            }
            return Image(
              image: comicImageProvider(snapshot.data!, cacheWidth: 120),
              fit: BoxFit.cover,
              frameBuilder: (_, child, frame, synchronous) =>
                  synchronous || frame != null ? child : placeholder,
              errorBuilder: (_, _, _) => placeholder,
            );
          },
        ),
      ),
    );
  }
}
