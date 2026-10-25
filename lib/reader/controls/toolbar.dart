import 'package:flutter/material.dart';

import '../navigation/mode.dart';

class Toolbar extends StatelessWidget {
  const Toolbar({
    super.key,
    required this.title,
    required this.pageIndex,
    required this.pageCount,
    required this.mode,
    required this.onModeChanged,
    required this.onSeek,
    this.preloadPages,
    this.onPreloadChanged,
  });

  final String title;
  final int pageIndex;
  final int pageCount;
  final ReadingMode mode;
  final ValueChanged<ReadingMode> onModeChanged;
  final ValueChanged<int> onSeek;
  final int? preloadPages;
  final ValueChanged<int>? onPreloadChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Material(
          color: const Color(0xE6222222),
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  BackButton(color: Colors.white),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                  if (preloadPages != null)
                    PopupMenuButton<int>(
                      tooltip: '预加载页数',
                      initialValue: preloadPages,
                      icon: const Icon(
                        Icons.download_outlined,
                        color: Colors.white,
                      ),
                      onSelected: onPreloadChanged,
                      itemBuilder: (context) => [
                        for (final count in [0, 1, 3, 5, 10])
                          PopupMenuItem(
                            value: count,
                            child: Text('预加载 $count 页'),
                          ),
                      ],
                    )
                  else
                    const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        ),
        Material(
          color: const Color(0xE6222222),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: mode == ReadingMode.rightToLeft
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        child: Slider(
                          value: pageIndex.toDouble(),
                          max: pageCount > 1 ? (pageCount - 1).toDouble() : 1,
                          divisions: pageCount > 1 ? pageCount - 1 : null,
                          label: '${pageIndex + 1}',
                          semanticFormatterCallback: (value) =>
                              '第 ${value.round() + 1} 页',
                          onChanged: pageCount > 1
                              ? (value) => onSeek(value.round())
                              : null,
                        ),
                      ),
                    ),
                    Text(
                      '${pageIndex + 1} / $pageCount',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ReadingMode>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      foregroundColor: Colors.white,
                      selectedForegroundColor: Colors.black,
                      selectedBackgroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      for (final value in ReadingMode.values)
                        ButtonSegment(value: value, label: Text(value.label)),
                    ],
                    selected: {mode},
                    onSelectionChanged: (selection) =>
                        onModeChanged(selection.single),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
