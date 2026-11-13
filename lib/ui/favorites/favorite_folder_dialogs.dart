import 'package:oho/ui/favorites/favorites_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/domain/favorites.dart';

Future<int?> showFavoriteListEditor(
  BuildContext context,
  FavoritesRepository store, {
  FavoriteList? list,
}) => showDialog<int>(
  context: context,
  builder: (_) => FolderNameDialog<int>(
    initialName: list?.name,
    formatError: (error) =>
        error is ArgumentError ? error.message.toString() : '保存失败',
    onSave: (name) => saveFavoriteList(store, list, name),
  ),
);

/// Owns the edit/save lifecycle; callers retain their folder validation rules.
class FolderNameDialog<T> extends StatefulWidget {
  const FolderNameDialog({
    super.key,
    this.initialName,
    required this.onSave,
    this.validate,
    this.formatError,
  });

  final String? initialName;
  final Future<T> Function(String name) onSave;
  final String? Function(String name)? validate;
  final String Function(Object error)? formatError;

  @override
  State<FolderNameDialog<T>> createState() => _FolderNameDialogState<T>();
}

class _FolderNameDialogState<T> extends State<FolderNameDialog<T>> {
  late final _name = TextEditingController(text: widget.initialName);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final error = widget.validate?.call(name);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await widget.onSave(name);
      if (mounted) Navigator.pop(context, result);
    } catch (error) {
      if (mounted) {
        setState(() => _error = widget.formatError?.call(error) ?? '保存失败');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(widget.initialName == null ? '新建文件夹' : '重命名文件夹'),
      content: TextField(
        controller: _name,
        autofocus: true,
        enabled: !_saving,
        decoration: InputDecoration(labelText: '文件夹名称', errorText: _error),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存'),
        ),
      ],
    ),
  );
}
