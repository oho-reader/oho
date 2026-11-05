import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/files.dart';
import 'package:oho/ui/local/view_model.dart';

enum _ImportType {
  archive('压缩包', null),
  images('图片目录，单章节', LocalDirectoryImport.images),
  archives('压缩包目录，多章节', LocalDirectoryImport.archives),
  chapterFolders('章节文件夹目录，多章节', LocalDirectoryImport.chapterFolders);

  const _ImportType(this.label, this.directoryType);
  final String label;
  final LocalDirectoryImport? directoryType;
}

/// Shared entry for importing from the home card and the local library.
class ImportComicsButton extends ConsumerStatefulWidget {
  const ImportComicsButton({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<ImportComicsButton> createState() => _ImportComicsButtonState();
}

class _ImportComicsButtonState extends ConsumerState<ImportComicsButton> {
  bool _selecting = false;

  Future<void> _import() async {
    if (_selecting || ref.read(localViewModelProvider) != null) return;
    setState(() => _selecting = true);
    try {
      final type = await showDialog<_ImportType>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('导入漫画'),
          children: [
            for (final type in _ImportType.values)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, type),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(type.label),
                ),
              ),
          ],
        ),
      );
      if (type == null || !mounted) return;
      final directoryType = type.directoryType;
      if (directoryType == null) {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ImportedComicsRepository.supportedExtensions,
        );
        if (file == null || !mounted) return;
        await ref
            .read(localViewModelProvider.notifier)
            .importArchive(file.name, file.readAsByteStream());
      } else {
        final selection = await ImportDirectorySelection.pick();
        if (selection == null) return;
        try {
          if (!mounted) return;
          await ref
              .read(localViewModelProvider.notifier)
              .importDirectory(selection.root, directoryType);
        } finally {
          await selection.close();
        }
      }
    } catch (error) {
      if (mounted) {
        final detail = error is FormatException ? error.message : '$error';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入失败：$detail')));
      }
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(localViewModelProvider) != null;
    final enabled =
        ref.watch(localCatalogProvider) != null && !busy && !_selecting;
    if (widget.compact) {
      return IconButton(
        tooltip: '导入漫画',
        onPressed: enabled ? _import : null,
        icon: const Icon(Icons.add),
      );
    }
    return FilledButton(
      onPressed: enabled ? _import : null,
      child: Text(busy ? '正在导入…' : '导入'),
    );
  }
}
