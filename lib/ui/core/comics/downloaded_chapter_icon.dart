import 'package:material_ui/material_ui.dart';

class DownloadedChapterIcon extends StatelessWidget {
  const DownloadedChapterIcon({super.key});

  @override
  Widget build(BuildContext context) => const Tooltip(
    message: '已下载，可离线阅读',
    child: Icon(
      Icons.offline_pin_outlined,
      size: 18,
      semanticLabel: '已下载，可离线阅读',
    ),
  );
}
