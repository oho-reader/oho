import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../preferences/reader/preferences.dart';
import '../../reader/reader_page.dart';
import '../archive/zip_chapter.dart';

class LocalComicsPage extends StatefulWidget {
  const LocalComicsPage({super.key, required this.preferences});

  final ReaderPreferences preferences;

  @override
  State<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends State<LocalComicsPage> {
  bool _opening = false;
  String? _error;

  Future<void> _openChapter() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip', 'cbz'],
      );
      if (file == null || !mounted) return;
      final length = await file.length();
      if (length != null && length > ZipChapter.maxArchiveBytes) {
        throw const FormatException('测试入口暂不支持超过 256 MB 的压缩包');
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final chapter = await ZipChapter.open(file.name, bytes);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ReaderPage(
            chapter: chapter,
            preferences: widget.preferences,
            preloadAll: true,
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException ? error.message : '打开失败：$error';
        });
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('本地漫画')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.menu_book_outlined, size: 64),
              const SizedBox(height: 20),
              const Text('阅读器测试', style: TextStyle(fontSize: 22)),
              const SizedBox(height: 12),
              const Text(
                '选择 ZIP / CBZ 即可阅读，一个压缩包视为一章。\n仅临时打开，不保存文件或进度。阅读器设置全局保存。',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (_opening)
                const Column(
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在打开…'),
                  ],
                )
              else
                FilledButton.icon(
                  onPressed: _openChapter,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('选择 ZIP / CBZ'),
                ),
              if (_error != null) ...[
                const SizedBox(height: 20),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
