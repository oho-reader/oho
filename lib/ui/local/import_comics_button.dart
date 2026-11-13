import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/ui/local/transfer_dialogs.dart';
import 'package:oho/ui/local/local_view_model.dart';

enum _ImportInput {
  singleArchive('单部漫画（压缩包）', multiple: false, folder: false),
  singleDirectory('单部漫画（目录）', multiple: false, folder: true),
  multipleArchive('多部漫画（总压缩包）', multiple: true, folder: false),
  multipleDirectory('多部漫画（目录）', multiple: true, folder: true);

  const _ImportInput(
    this.label, {
    required this.multiple,
    required this.folder,
  });
  final String label;
  final bool multiple;
  final bool folder;
}

class ImportComicsButton extends ConsumerStatefulWidget {
  const ImportComicsButton({super.key, this.compact = false});
  final bool compact;
  @override
  ConsumerState<ImportComicsButton> createState() => _ImportComicsButtonState();
}

class _ImportComicsButtonState extends ConsumerState<ImportComicsButton> {
  bool _selecting = false;

  Future<_ImportInput?> _choose() => showDialog<_ImportInput>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('导入漫画'),
      children: [
        for (final input in _ImportInput.values)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, input),
            child: Text(input.label),
          ),
      ],
    ),
  );

  Future<void> _import() async {
    if (_selecting || ref.read(localViewModelProvider) != null) return;
    setState(() => _selecting = true);
    ImportDirectorySelection? directory;
    final model = ref.read(localViewModelProvider.notifier);
    // Retain the session while the preview dialog is open, even if the entry
    // button's route disappears. The model owns and finally closes temp files.
    final subscription = ref.listenManual(localViewModelProvider, (_, _) {});
    try {
      final input = await _choose();
      if (input == null || !mounted) return;
      final multiple = input.multiple;
      List<PlannedComic> plans;
      if (input.folder) {
        directory = await ImportDirectorySelection.pick();
        if (directory == null || !mounted) return;
        plans = await runLocalOperation(
          context,
          () => model.prepare(directory: directory!.root, multiple: multiple),
        );
      } else {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ImportedComicsRepository.supportedExtensions,
        );
        if (file == null || !mounted) return;
        plans = await runLocalOperation(
          context,
          () => model.prepare(
            name: file.name,
            contents: file.readAsByteStream(),
            multiple: multiple,
          ),
        );
      }
      if (!mounted) return;
      final preview = await showDialog<_ImportChoice>(
        context: context,
        builder: (_) => _ImportPreview(plans),
      );
      if (preview == null || !mounted) return;
      final results = await runLocalOperation(
        context,
        () => model.importSelected(preview.comics, replace: preview.replace),
      );
      if (mounted) {
        await showTransferResults(context, [
          for (final result in results) '${result.title}：${result.message}',
        ]);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导入失败：$error')));
      }
    } finally {
      try {
        await model.finishImport();
      } finally {
        await directory?.close();
        subscription.close();
        if (mounted) setState(() => _selecting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = ref.watch(localViewModelProvider) != null;
    final enabled =
        ref.watch(importedComicsRepositoryProvider) != null &&
        !busy &&
        !_selecting;
    if (widget.compact) {
      return IconButton(
        tooltip: '导入漫画',
        onPressed: enabled ? _import : null,
        icon: const Icon(Icons.add),
      );
    }
    return FilledButton(
      onPressed: enabled ? _import : null,
      child: Text(busy ? '正在处理…' : '导入'),
    );
  }
}

class _ImportChoice {
  const _ImportChoice(this.comics, this.replace);
  final List<PlannedComic> comics;
  final bool replace;
}

class _ImportPreview extends ConsumerStatefulWidget {
  const _ImportPreview(this.comics);
  final List<PlannedComic> comics;
  @override
  ConsumerState<_ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends ConsumerState<_ImportPreview> {
  late final _selected = widget.comics.where((c) => c.error == null).toSet();
  bool _replace = false;
  @override
  Widget build(BuildContext context) {
    final conflicts = ref.watch(importConflictsProvider(widget.comics));
    final selectedConflicts = conflicts.where(_selected.contains).length;
    return AlertDialog(
      title: Text('导入预览：${widget.comics.length} 部漫画'),
      content: SizedBox(
        width: 560,
        height: 400,
        child: Column(
          children: [
            if (selectedConflicts > 0)
              CheckboxListTile(
                value: _replace,
                title: Text('替换已存在的 $selectedConflicts 部漫画'),
                onChanged: (value) => setState(() => _replace = value!),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: widget.comics.length,
                itemBuilder: (_, index) {
                  final comic = widget.comics[index];
                  return CheckboxListTile(
                    value: _selected.contains(comic),
                    title: Text(comic.title),
                    subtitle: Text(
                      comic.error ??
                          '${comic.chapters.length} 章，${comic.pageCount} 页${conflicts.contains(comic) ? ' · 已存在' : ''}${comic.warnings.isEmpty ? '' : '\n${comic.warnings.join('\n')}'}',
                    ),
                    onChanged: comic.error != null
                        ? null
                        : (value) => setState(() {
                            value!
                                ? _selected.add(comic)
                                : _selected.remove(comic);
                          }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  _ImportChoice(
                    widget.comics.where(_selected.contains).toList(),
                    _replace && selectedConflicts > 0,
                  ),
                ),
          child: Text('导入 ${_selected.length} 部'),
        ),
      ],
    );
  }
}
