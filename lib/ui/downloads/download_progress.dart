import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/download.dart';

class DownloadProgressIcon extends StatelessWidget {
  const DownloadProgressIcon({super.key, required this.progress});

  final DownloadProgress progress;

  @override
  Widget build(BuildContext context) => progress.downloading
      ? SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(
            value: progress.value,
            strokeWidth: 2,
            semanticsLabel: '下载进度',
          ),
        )
      : Icon(
          progress.failed
              ? Icons.error_outline
              : progress.paused
              ? Icons.pause_circle_outline
              : Icons.download_outlined,
          size: 18,
        );
}

class DownloadProgressBar extends StatelessWidget {
  const DownloadProgressBar({super.key, required this.progress, this.status});

  final DownloadProgress progress;
  final String? status;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${progress.completed} / ${progress.unknownTotal ? '?' : progress.total}'
        '${progress.unknownTotal ? ' · 正在获取下载信息' : ''}'
        ' · ${status ?? (progress.failed
                ? '下载失败'
                : !progress.runnable && progress.paused
                ? '已暂停'
                : progress.downloading
                ? '下载中'
                : '等待下载')}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 6),
      LinearProgressIndicator(
        // Unknown totals animate only while work is actually running.
        value: progress.value ?? (progress.downloading ? null : 0),
        semanticsLabel: '下载进度',
      ),
    ],
  );
}
