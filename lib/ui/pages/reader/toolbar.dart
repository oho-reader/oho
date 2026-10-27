import 'package:flutter/material.dart';

import '../../../preferences/reader_settings.dart';

class Toolbar extends StatelessWidget {
  const Toolbar({
    super.key,
    required this.title,
    required this.pageIndex,
    required this.pageCount,
    required this.mode,
    required this.onOpenSettings,
    required this.onSeek,
  });

  final String title;
  final int pageIndex;
  final int pageCount;
  final ReadingMode mode;
  final VoidCallback onOpenSettings;
  final ValueChanged<int> onSeek;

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
                  const BackButton(color: Colors.white),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                  IconButton(
                    tooltip: '阅读器设置',
                    onPressed: onOpenSettings,
                    icon: const Icon(
                      Icons.settings_outlined,
                      color: Colors.white,
                    ),
                  ),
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
            child: Row(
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
          ),
        ),
      ],
    );
  }
}
