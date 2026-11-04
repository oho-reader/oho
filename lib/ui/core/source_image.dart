import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/core/comics/cover.dart';

/// Covers and comment avatars use the same source resolver, cookies and headers.
class SourceImage extends ConsumerStatefulWidget {
  const SourceImage({super.key, required this.sourceId, this.url});
  final String sourceId;
  final String? url;
  @override
  ConsumerState<SourceImage> createState() => _SourceImageState();
}

class _SourceImageState extends ConsumerState<SourceImage> {
  Future<Uint8List>? _bytes;
  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _bytes = widget.url == null
        ? null
        : ref.read(comicsProvider).sourceImage(widget.sourceId, widget.url!);
  }

  @override
  void didUpdateWidget(SourceImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sourceId != widget.sourceId || oldWidget.url != widget.url) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
