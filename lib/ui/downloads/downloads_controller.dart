import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/downloads/downloads.dart';

final downloadedChaptersProvider =
    StreamProvider.autoDispose<List<DownloadContent>>((ref) {
      final downloads = ref.watch(downloadsProvider);
      if (downloads == null) return Stream.value(const []);
      // Page progress changes queue state, not published offline content.
      return Stream<List<DownloadContent>>.multi((sink) {
        void changed() => sink.add(downloads.chapters);
        downloads.model.addListener(changed);
        changed();
        sink.onCancel = () => downloads.model.removeListener(changed);
      }).distinct(listEquals);
    });
